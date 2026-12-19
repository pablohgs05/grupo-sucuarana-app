import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'report_model.dart';

abstract interface class ReportRepository {
  Future<List<Report>> load();

  Future<void> save(List<Report> reports);

  Future<void> upsert(Report report);

  /// Removes one report permanently from this device.
  Future<void> delete(String id);
}

class ReportStore implements ReportRepository {
  ReportStore({DatabaseFactory? factory, this._databasePath})
    : _databaseFactory = factory ?? databaseFactory;

  static const _databaseName = 'grupo_sucuarana.db';
  static const _databaseVersion = 1;
  static const _reportSchemaVersion = 4;
  static const _table = 'reports';

  // Kept only to migrate installations created before SQLite became
  // the local source of truth. The legacy payload is preserved, except that
  // a report deleted in the app is also removed from it.
  static const _legacyKey = 'structured_reports';
  static const _legacyMigrationDoneKey =
      'structured_reports_sqlite_migrated_v1';

  final DatabaseFactory _databaseFactory;
  final String? _databasePath;
  Future<Database>? _databaseFuture;

  @override
  Future<List<Report>> load() async {
    final db = await _open();
    final rows = await db.query(_table, orderBy: 'updated_at DESC');

    return rows
        .map(
          (row) => Report.fromJson(
            Map<String, dynamic>.from(
              jsonDecode(row['payload_json']! as String) as Map,
            ),
          ),
        )
        .toList();
  }

  @override
  Future<void> save(List<Report> reports) async {
    final db = await _open();
    final incomingIds = reports.map((report) => report.id).toSet();

    await db.transaction((transaction) async {
      for (final report in reports) {
        await _upsertInTransaction(transaction, report);
      }

      final storedRows = await transaction.query(_table, columns: const ['id']);
      for (final row in storedRows) {
        final id = row['id']! as String;
        if (!incomingIds.contains(id)) {
          await transaction.delete(_table, where: 'id = ?', whereArgs: [id]);
        }
      }
    });
  }

  @override
  Future<void> upsert(Report report) async {
    final db = await _open();
    await db.transaction(
      (transaction) => _upsertInTransaction(transaction, report),
    );
  }

  @override
  Future<void> delete(String id) async {
    final db = await _open();
    await db.delete(_table, where: 'id = ?', whereArgs: [id]);
    // Push the deleted page out of the write-ahead log right away.
    try {
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
    } catch (_) {}
    await _removeFromLegacyPreferences(id);
  }

  /// Installs that predate SQLite still hold a copy of every old report in
  /// SharedPreferences. A deleted report must not survive there.
  Future<void> _removeFromLegacyPreferences(String id) async {
    final preferences = await SharedPreferences.getInstance();
    final legacyValues = preferences.getStringList(_legacyKey);
    if (legacyValues == null || legacyValues.isEmpty) return;
    final kept = legacyValues.where((value) {
      try {
        final json = jsonDecode(value);
        return !(json is Map && json['id'] == id);
      } catch (_) {
        return true;
      }
    }).toList();
    if (kept.length != legacyValues.length) {
      await preferences.setStringList(_legacyKey, kept);
    }
  }

  Future<void> close() async {
    final databaseFuture = _databaseFuture;
    _databaseFuture = null;
    if (databaseFuture == null) return;

    final database = await databaseFuture;
    await database.close();
  }

  Future<Database> _open() {
    return _databaseFuture ??= _openDatabase();
  }

  Future<Database> _openDatabase() async {
    final path =
        _databasePath ??
        p.join(await _databaseFactory.getDatabasesPath(), _databaseName);

    final database = await _databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _databaseVersion,
        // Deleted reports are overwritten on disk instead of lingering in
        // free pages of the database file.
        onConfigure: (db) async {
          await db.rawQuery('PRAGMA secure_delete = ON');
        },
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE $_table (
              id TEXT PRIMARY KEY NOT NULL,
              schema_version INTEGER NOT NULL,
              payload_json TEXT NOT NULL,
              status TEXT NOT NULL,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
            ''');
          await db.execute(
            'CREATE INDEX idx_reports_updated_at ON $_table(updated_at)',
          );
        },
      ),
    );

    try {
      await _migrateLegacySharedPreferences(database);
      return database;
    } catch (_) {
      await database.close();
      rethrow;
    }
  }

  Future<void> _migrateLegacySharedPreferences(Database database) async {
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getBool(_legacyMigrationDoneKey) == true) return;

    final legacyValues =
        preferences.getStringList(_legacyKey) ?? const <String>[];

    // Parse every item before writing anything. If a legacy payload is invalid,
    // the migration fails without partially migrating or deleting the source.
    final reports = legacyValues
        .map(
          (value) => Report.fromJson(
            Map<String, dynamic>.from(jsonDecode(value) as Map),
          ),
        )
        .toList();

    await database.transaction((transaction) async {
      for (final report in reports) {
        await transaction.insert(
          _table,
          _insertValues(report),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });

    // Mark the migration as complete, but keep the old data untouched. This
    // prevents stale legacy rows from being reintroduced on later startups.
    await preferences.setBool(_legacyMigrationDoneKey, true);
  }

  Future<void> _upsertInTransaction(
    Transaction transaction,
    Report report,
  ) async {
    final existing = await transaction.query(
      _table,
      columns: const ['id'],
      where: 'id = ?',
      whereArgs: [report.id],
      limit: 1,
    );

    if (existing.isEmpty) {
      await transaction.insert(_table, _insertValues(report));
      return;
    }

    await transaction.update(
      _table,
      _updateValues(report),
      where: 'id = ?',
      whereArgs: [report.id],
    );
  }

  Map<String, Object?> _insertValues(Report report) {
    return {
      'id': report.id,
      'schema_version': _reportSchemaVersion,
      'payload_json': jsonEncode(report.toJson()),
      // This column remains the transport/sync status for database v1.
      // Report lifecycle is persisted independently inside payload_json.
      'status': report.syncStatus.name,
      'created_at': report.createdAt.toUtc().toIso8601String(),
      'updated_at': report.updatedAt.toUtc().toIso8601String(),
    };
  }

  Map<String, Object?> _updateValues(Report report) {
    return {
      'schema_version': _reportSchemaVersion,
      'payload_json': jsonEncode(report.toJson()),
      'status': report.syncStatus.name,
      'updated_at': report.updatedAt.toUtc().toIso8601String(),
    };
  }
}
