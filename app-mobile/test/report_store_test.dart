import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/security/local_vault.dart';
import 'package:grupo_sucuarana_app/operational_report.dart';
import 'package:grupo_sucuarana_app/report_attachment.dart';
import 'package:grupo_sucuarana_app/report_model.dart';
import 'package:grupo_sucuarana_app/report_store.dart';
import 'package:grupo_sucuarana_app/search_triage.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _vault = LocalVault.withKey(List<int>.filled(32, 7));

void main() {
  sqfliteFfiInit();

  late Directory tempDirectory;
  late String databasePath;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDirectory = await Directory.systemTemp.createTemp(
      'grupo_sucuarana_store_test_',
    );
    databasePath = p.join(tempDirectory.path, 'reports.db');
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('delete removes only the chosen report', () async {
    final store = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    final first = _fakeReport();
    final second = Report.fromJson({...first.toJson(), 'id': 'outro-ficticio'});
    await store.save([first, second]);

    await store.delete(first.id);
    final loaded = await store.load();
    await store.close();

    expect(loaded.map((report) => report.id), <String>['outro-ficticio']);
  });

  test(
    'delete also removes the report from the legacy preferences copy',
    () async {
      final first = _fakeReport();
      final second = _fakeReport(id: 'outro-ficticio');
      final secondJson = jsonEncode(second.toJson());
      SharedPreferences.setMockInitialValues({
        'structured_reports': [jsonEncode(first.toJson()), secondJson],
      });
      final store = ReportStore(
        factory: databaseFactoryFfi,
      vault: _vault,
        databasePath: databasePath,
      );

      await store.delete(first.id);
      final loaded = await store.load();
      await store.close();

      expect(loaded.map((report) => report.id), <String>['outro-ficticio']);
      // The plain legacy copy is gone after encryption (see below).
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getStringList('structured_reports'), isNull);
      expect(secondJson, isNotEmpty);
    },
  );

  test('database overwrites deleted content (secure_delete on)', () async {
    final store = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    final secret = _fakeReport(title: 'TEXTO-SIGILOSO-FICTICIO');
    await store.save([secret, _fakeReport(id: 'fica')]);
    await store.delete(secret.id);
    await store.close();

    final bytes = File(databasePath).readAsBytesSync();
    expect(latin1.decode(bytes).contains('TEXTO-SIGILOSO-FICTICIO'), isFalse);
  });

  test('persists reports after closing and reopening the database', () async {
    final report = _fakeReport();

    final firstStore = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    await firstStore.save([report]);
    await firstStore.close();

    final reopenedStore = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    final loaded = await reopenedStore.load();
    await reopenedStore.close();

    expect(loaded, hasLength(1));
    expect(loaded.single.toJson(), equals(report.toJson()));
  });

  test('persists structured triage fields after reopening', () async {
    final report = _fakeReport(
      searchTriage: const SearchTriage(
        metadata: TriageMetadata(
          formNumber: 'FORM-DB-FICTICIO',
          factDate: '02/10/2026',
          factTime: '09:00',
          noticeDate: '02/10/2026',
          noticeTime: '09:30',
        ),
        person: PersonIdentification.empty,
        relatedPeople: <RelatedPerson>[
          RelatedPerson(
            relation: 'Familiar fictício',
            name: 'Pessoa fictícia',
            contact: 'Contato fictício',
          ),
        ],
        historyAndDestination: HistoryAndDestination.empty,
        transportation: Transportation.empty,
        lastSeen: LastSeen.empty,
        physicalDescription: PhysicalDescription.empty,
        clothingAndAccessories: ClothingAndAccessories.empty,
        personalSupplies: PersonalSupplies.empty,
        healthAndBehavior: HealthAndBehavior.empty,
        experienceAndResistance: ExperienceAndResistance.empty,
        previousActions: PreviousActions.empty,
      ),
    );

    final firstStore = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    await firstStore.upsert(report);
    await firstStore.close();

    final reopenedStore = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    final loaded = await reopenedStore.load();
    await reopenedStore.close();

    expect(loaded.single.searchTriage.metadata.formNumber, 'FORM-DB-FICTICIO');
    expect(loaded.single.searchTriage.relatedPeople, hasLength(1));
    expect(
      loaded.single.searchTriage.relatedPeople.single.relation,
      'Familiar fictício',
    );
  });

  test('persists structured operational content after reopening', () async {
    final report = _fakeReport(
      operationalContent: const OperationalReportContent(
        generalInformation: OperationalGeneralInformation(
          externalReference: 'REF-DB-FICTICIA',
          documentRg: '',
          documentCpf: '',
          phone: '',
          contactMadeBy: 'Contato fictício',
        ),
        occurrenceNarrative: 'Ocorrência fictícia.',
        developmentNarrative: 'Desenvolvimento fictício.',
        teams: <OperationalTeam>[
          OperationalTeam(
            name: 'Equipe fictícia',
            members: <String>['Integrante fictício'],
          ),
        ],
        resources: <OperationalResource>[
          OperationalResource(
            description: 'Recurso fictício',
            purpose: 'Finalidade fictícia',
          ),
        ],
        conclusion: 'Conclusão fictícia.',
      ),
    );

    final firstStore = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    await firstStore.upsert(report);
    await firstStore.close();

    final reopenedStore = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    final loaded = await reopenedStore.load();
    await reopenedStore.close();

    expect(
      loaded.single.operationalContent.generalInformation.externalReference,
      'REF-DB-FICTICIA',
    );
    expect(
      loaded.single.operationalContent.developmentNarrative,
      'Desenvolvimento fictício.',
    );
    expect(loaded.single.operationalContent.teams.single.members, hasLength(1));
  });

  test('persists structured attachment metadata after reopening', () async {
    final report = _fakeReport().copyWith(
      attachmentItems: const <ReportAttachment>[
        ReportAttachment(
          id: 'att-db-001',
          localPath: '/local/ficticio/anexo.jpg',
          originalName: 'anexo.jpg',
          caption: 'Legenda persistida fictícia',
          managedLocalFile: true,
        ),
      ],
    );

    final firstStore = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    await firstStore.upsert(report);
    await firstStore.close();

    final reopenedStore = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    final loaded = await reopenedStore.load();
    await reopenedStore.close();

    expect(loaded.single.attachmentItems, hasLength(1));
    expect(loaded.single.attachmentItems.single.id, 'att-db-001');
    expect(
      loaded.single.attachmentItems.single.caption,
      'Legenda persistida fictícia',
    );
  });

  test('upsert updates one report without deleting the others', () async {
    final first = _fakeReport(id: 'report-001', title: 'Primeiro');
    final second = _fakeReport(id: 'report-002', title: 'Segundo');

    final store = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    await store.save([first, second]);

    final updatedFirst = _fakeReport(
      id: first.id,
      title: 'Primeiro atualizado',
      updatedAt: DateTime.utc(2026, 10, 1, 13),
      lifecycle: ReportLifecycle.draft,
      lastEditedStep: 3,
    );
    await store.upsert(updatedFirst);

    final loaded = await store.load();
    await store.close();

    expect(loaded, hasLength(2));
    expect(
      loaded.singleWhere((report) => report.id == first.id).title,
      'Primeiro atualizado',
    );
    expect(
      loaded.singleWhere((report) => report.id == second.id).title,
      'Segundo',
    );
  });

  test('save rolls back all changes when deletion fails', () async {
    final store = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    addTearDown(store.close);
    final original = _fakeReport(id: 'original');
    final retained = _fakeReport(id: 'retained');
    await store.save([original, retained]);
    final db = await databaseFactoryFfi.openDatabase(databasePath);
    await db.execute("""
      CREATE TRIGGER reject_delete BEFORE DELETE ON reports
      WHEN OLD.id = 'retained'
      BEGIN SELECT RAISE(ABORT, 'simulated storage failure'); END
    """);
    await expectLater(
      store.save([
        original.copyWith(syncStatus: SyncStatus.synced),
        _fakeReport(id: 'new-report'),
      ]),
      throwsA(isA<DatabaseException>()),
    );
    final restored = await store.load();
    expect(
      restored.map((r) => r.id),
      unorderedEquals(['original', 'retained']),
    );
    expect(
      restored.singleWhere((r) => r.id == 'original').syncStatus,
      SyncStatus.pending,
    );
  });

  test(
    'corrupt legacy data never partially migrates or deletes source',
    () async {
      final valid = jsonEncode(_fakeReport(id: 'legacy-valid').toJson());
      SharedPreferences.setMockInitialValues({
        'structured_reports': [valid, '{invalid json'],
      });
      final store = ReportStore(
        factory: databaseFactoryFfi,
      vault: _vault,
        databasePath: databasePath,
      );
      await expectLater(store.load(), throwsA(isA<FormatException>()));
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getStringList('structured_reports'), [
        valid,
        '{invalid json',
      ]);
      expect(
        preferences.getBool('structured_reports_sqlite_migrated_v1'),
        isNot(true),
      );
      final db = await databaseFactoryFfi.openDatabase(databasePath);
      expect(await db.query('reports'), isEmpty);
      await db.close();
    },
  );

  test('migrates legacy SharedPreferences data, then drops the plain copy',
      () async {
    final report = _fakeReport();
    final legacyJson = jsonEncode(report.toJson());
    SharedPreferences.setMockInitialValues({
      'structured_reports': [legacyJson],
    });

    final store = ReportStore(
      factory: databaseFactoryFfi,
      vault: _vault,
      databasePath: databasePath,
    );
    final loaded = await store.load();
    await store.close();

    expect(loaded, hasLength(1));
    expect(loaded.single.toJson(), equals(report.toJson()));

    final preferences = await SharedPreferences.getInstance();
    // The report lives encrypted in SQLite; the plain list is removed.
    expect(preferences.getStringList('structured_reports'), isNull);
    expect(legacyJson, isNotEmpty);
    expect(
      preferences.getBool('structured_reports_sqlite_migrated_v1'),
      isTrue,
    );
  });
}

Report _fakeReport({
  String id = 'report-test-001',
  String title = 'Operação de teste',
  DateTime? updatedAt,
  ReportLifecycle lifecycle = ReportLifecycle.readyForReview,
  int lastEditedStep = 0,
  SearchTriage? searchTriage,
  OperationalReportContent? operationalContent,
}) {
  final timestamp = updatedAt ?? DateTime.utc(2026, 10, 1, 12, 30);
  return Report(
    id: id,
    identification: Identification(
      title: title,
      date: DateTime.utc(2026, 10, 1),
      coordinator: 'Equipe de teste',
    ),
    searchTriage: searchTriage,
    missing: const MissingPerson(
      name: 'Pessoa fictícia',
      lastSeen: 'Local fictício',
      contact: 'Contato fictício',
    ),
    operation: const Operation(
      location: 'Cidade fictícia',
      start: '08:00',
      end: '12:00',
    ),
    operationalContent: operationalContent,
    physicalDescription: 'Descrição fictícia.',
    clothing: 'Vestimenta fictícia.',
    health: 'Sem dados reais.',
    procedures: 'Procedimentos de teste.',
    teams: const ['Equipe Alpha'],
    resources: const ['Recurso de teste'],
    conclusion: 'Conclusão fictícia.',
    attachments: const [],
    createdAt: DateTime.utc(2026, 10, 1, 12),
    updatedAt: timestamp,
    lifecycle: lifecycle,
    lastEditedStep: lastEditedStep,
    syncStatus: SyncStatus.pending,
  );
}
