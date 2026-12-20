import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'report_model.dart';
import 'security/local_vault.dart';

abstract interface class ReportRepository {
  Future<List<Report>> load();

  Future<void> save(List<Report> reports);

  Future<void> upsert(Report report);

  /// Removes one report permanently from this device.
  Future<void> delete(String id);
}

class ReportStore implements ReportRepository {
  ReportStore({
    DatabaseFactory? factory,
    this._databasePath,
    LocalVault? vault,
  }) : _databaseFactory = factory ?? databaseFactory,
       _vault = vault ?? LocalVault.device;

  static const _databaseName = 'grupo_sucuarana.db';
  static const _databaseVersion = 1;
  static const _reportSchemaVersion = 4;
  static const _table = 'reports';

  // Kept only to migrate installations created before SQLite became
  // the local source of truth. After the rows are encrypted the legacy list
  // is removed (it held plain reports). Before that, except that
  // a report deleted in the app is also removed from it.
  static const _legacyKey = 'structured_reports';
  static const _legacyMigrationDoneKey =
      'structured_reports_sqlite_migrated_v1';

  final DatabaseFactory _databaseFactory;
  final String? _databasePath;

  /// Report contents (victims, places, narratives) are stored encrypted in
  /// `payload_json`. Id, status and dates stay readable for ordering.
  final LocalVault _vault;

  /// Reports that could not be read in the last [load] (damaged data).
  int lastLoadDamagedCount = 0;

  /// Ids of those reports; [save] never deletes them.
  final Set<String> _unreadableIds = <String>{};
  Future<Database>? _databaseFuture;

  @override
  Future<List<Report>> load() async {
    final db = await _open();
    final rows = await db.query(_table, orderBy: 'updated_at DESC');

    final jsons = await _vault.decryptTexts([
      for (final row in rows) row['payload_json']! as String,
    ]);
    final reports = <Report>[];
    var damaged = 0;
    _unreadableIds.clear();
    for (var i = 0; i < jsons.length; i++) {
      final json = jsons[i];
      try {
        if (json == null) throw const FormatException('undecryptable');
        reports.add(
          Report.fromJson(Map<String, dynamic>.from(jsonDecode(json) as Map)),
        );
      } catch (_) {
        // One damaged row must not hide every other report. It stays in the
        // database untouched, so nothing is lost if it can be repaired.
        damaged++;
        _unreadableIds.add(rows[i]['id']! as String);
      }
    }
    lastLoadDamagedCount = damaged;
    return reports;
  }

  @override
  Future<void> save(List<Report> reports) async {
    final db = await _open();
    final incomingIds = reports.map((report) => report.id).toSet();
    final payloads = <String, String>{
      for (final report in reports) report.id: await _encryptedPayload(report),
    };

    await db.transaction((transaction) async {
      for (final report in reports) {
        await _upsertInTransaction(transaction, report, payloads[report.id]!);
      }

      final storedRows = await transaction.query(_table, columns: const ['id']);
      for (final row in storedRows) {
        final id = row['id']! as String;
        if (!incomingIds.contains(id) && !_unreadableIds.contains(id)) {
          await transaction.delete(_table, where: 'id = ?', whereArgs: [id]);
        }
      }
    });
  }

  @override
  Future<void> upsert(Report report) async {
    final db = await _open();
    final payload = await _encryptedPayload(report);
    await db.transaction(
      (transaction) => _upsertInTransaction(transaction, report, payload),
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
    return _databaseFuture ??= _openDatabase().catchError((Object error) {
      // Let "try again" really try again (e.g. after a Keystore hiccup).
      _databaseFuture = null;
      throw error;
    });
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
      await _encryptPlainRows(database);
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

    final payloads = [
      for (final report in reports) await _encryptedPayload(report),
    ];
    await database.transaction((transaction) async {
      for (var i = 0; i < reports.length; i++) {
        await transaction.insert(
          _table,
          _insertValues(reports[i], payloads[i]),
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });

    // Mark the migration as complete. This prevents stale legacy rows from
    // being reintroduced on later startups.
    await preferences.setBool(_legacyMigrationDoneKey, true);
  }

  /// Encrypts rows written before encryption existed, then removes the
  /// plain copies: the old SharedPreferences list, the write-ahead log and
  /// the free pages of the database file.
  Future<void> _encryptPlainRows(Database database) async {
    final rows = await database.query(
      _table,
      columns: const ['id', 'payload_json'],
      where: "payload_json NOT LIKE 'gsv1:%'",
    );
    final preferences = await SharedPreferences.getInstance();
    final legacy = preferences.getStringList(_legacyKey);
    if (rows.isEmpty && (legacy == null || legacy.isEmpty)) return;

    final encrypted = <String, (String, String)>{
      for (final row in rows)
        row['id']! as String: (
          row['payload_json']! as String,
          await _vault.encryptText(row['payload_json']! as String),
        ),
    };
    await database.transaction((transaction) async {
      for (final entry in encrypted.entries) {
        // Only if the row was not rewritten meanwhile.
        await transaction.update(
          _table,
          {'payload_json': entry.value.$2},
          where: 'id = ? AND payload_json = ?',
          whereArgs: [entry.key, entry.value.$1],
        );
      }
    });
    try {
      await database.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');
      await database.execute('VACUUM');
    } catch (_) {}

    // Every legacy report is in SQLite now (migrated above), encrypted.
    if (preferences.getBool(_legacyMigrationDoneKey) == true &&
        legacy != null) {
      await preferences.remove(_legacyKey);
    }
  }

  Future<String> _encryptedPayload(Report report) =>
      _vault.encryptText(jsonEncode(report.toJson()));

  Future<void> _upsertInTransaction(
    Transaction transaction,
    Report report,
    String payload,
  ) async {
    final existing = await transaction.query(
      _table,
      columns: const ['id'],
      where: 'id = ?',
      whereArgs: [report.id],
      limit: 1,
    );

    if (existing.isEmpty) {
      await transaction.insert(_table, _insertValues(report, payload));
      return;
    }

    await transaction.update(
      _table,
      _updateValues(report, payload),
      where: 'id = ?',
      whereArgs: [report.id],
    );
  }

  Map<String, Object?> _insertValues(Report report, String payload) {
    return {
      'id': report.id,
      'schema_version': _reportSchemaVersion,
      'payload_json': payload,
      // This column remains the transport/sync status for database v1.
      // Report lifecycle is persisted independently inside payload_json.
      'status': report.syncStatus.name,
      'created_at': report.createdAt.toUtc().toIso8601String(),
      'updated_at': report.updatedAt.toUtc().toIso8601String(),
    };
  }

  Map<String, Object?> _updateValues(Report report, String payload) {
    return {
      'schema_version': _reportSchemaVersion,
      'payload_json': payload,
      'status': report.syncStatus.name,
      'updated_at': report.updatedAt.toUtc().toIso8601String(),
    };
  }
}
