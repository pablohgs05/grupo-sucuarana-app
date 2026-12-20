import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/attachment_storage.dart';
import 'package:grupo_sucuarana_app/image_privacy.dart';
import 'package:grupo_sucuarana_app/report_attachment.dart';
import 'package:grupo_sucuarana_app/report_model.dart';
import 'package:grupo_sucuarana_app/report_store.dart';
import 'package:grupo_sucuarana_app/security/local_vault.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _KeyStore implements VaultKeyStore {
  String? value;
  bool failWrites = false;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async {
    if (!failWrites) value = v;
  }
}

class _Marker implements VaultKeyMarker {
  bool value = false;
  @override
  Future<bool> exists() async => value;
  @override
  Future<void> set() async => value = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  group('LocalVault', () {
    test('cifra e decifra bytes e texto; cada cifra é diferente', () async {
      final vault = LocalVault.withKey(List<int>.filled(32, 1));
      final plain = Uint8List.fromList(utf8.encode('vítima fictícia'));

      final a = await vault.encrypt(plain);
      final b = await vault.encrypt(plain);
      expect(LocalVault.isEncrypted(a), isTrue);
      expect(a, isNot(equals(b))); // fresh nonce
      expect(await vault.decrypt(a), plain);

      final text = await vault.encryptText('{"nome":"Fulano"}');
      expect(text, startsWith('gsv1:'));
      expect(text.contains('Fulano'), isFalse);
      expect(await vault.decryptText(text), '{"nome":"Fulano"}');
    });

    test('dado antigo sem cifra continua legível', () async {
      final vault = LocalVault.withKey(List<int>.filled(32, 1));
      expect(await vault.decryptText('{"a":1}'), '{"a":1}');
      final raw = Uint8List.fromList([0xFF, 0xD8, 1, 2]);
      expect(await vault.decrypt(raw), raw);
    });

    test('dado alterado ou chave errada é recusado', () async {
      final vault = LocalVault.withKey(List<int>.filled(32, 1));
      final other = LocalVault.withKey(List<int>.filled(32, 2));
      final sealed = await vault.encrypt(Uint8List.fromList([1, 2, 3, 4]));

      final tampered = Uint8List.fromList(sealed)..[20] ^= 0x01;
      await expectLater(
        vault.decrypt(tampered),
        throwsA(isA<VaultDataCorrupted>()),
      );
      await expectLater(
        other.decrypt(sealed),
        throwsA(isA<VaultDataCorrupted>()),
      );
    });

    test('cria a chave na primeira vez e reaproveita depois', () async {
      final store = _KeyStore();
      final marker = _Marker();
      final first = LocalVault(keyStore: store, marker: marker);
      final sealed = await first.encryptText('relatório');
      expect(store.value, isNotNull);
      expect(marker.value, isTrue);

      final again = LocalVault(keyStore: store, marker: marker);
      expect(await again.decryptText(sealed), 'relatório');
    });

    test('chave sumida com dados existentes: para, não cria outra', () async {
      final store = _KeyStore();
      final marker = _Marker()..value = true; // a key was created before
      final vault = LocalVault(keyStore: store, marker: marker);

      await expectLater(
        vault.encryptText('x'),
        throwsA(isA<VaultKeyUnavailable>()),
      );
      expect(store.value, isNull); // nothing overwritten
    });

    test('chave que não foi gravada de verdade não é usada', () async {
      final store = _KeyStore()..failWrites = true;
      final vault = LocalVault(keyStore: store, marker: _Marker());
      await expectLater(
        vault.encryptText('x'),
        throwsA(isA<VaultKeyUnavailable>()),
      );
    });
  });

  group('Migração', () {
    late Directory temp;
    final vault = LocalVault.withKey(List<int>.filled(32, 9));

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('vault_migration_');
      SharedPreferences.setMockInitialValues({});
    });
    tearDown(() => temp.delete(recursive: true));

    test('banco antigo em texto puro é cifrado e o texto some do arquivo',
        () async {
      final path = '${temp.path}/rel.db';
      // A database written by the previous version (plain payload_json).
      final old = ReportStore(
        factory: databaseFactoryFfi,
        databasePath: path,
        vault: _PlainVault(),
      );
      final report = Report.fromJson({
        ..._minimalReportJson,
        'identification': {
          ...(_minimalReportJson['identification'] as Map),
          'title': 'OPERACAO-SIGILOSA-FICTICIA',
        },
      });
      await old.upsert(report);
      await old.close();
      final before = await File(path).readAsBytes();
      expect(latin1.decode(before).contains('OPERACAO-SIGILOSA'), isTrue);

      final store = ReportStore(
        factory: databaseFactoryFfi,
        databasePath: path,
        vault: vault,
      );
      final loaded = await store.load();
      await store.close();

      expect(loaded.single.identification.title, 'OPERACAO-SIGILOSA-FICTICIA');
      for (final file in temp.listSync().whereType<File>()) {
        final content = latin1.decode(await file.readAsBytes());
        expect(content.contains('OPERACAO-SIGILOSA'), isFalse,
            reason: file.path);
      }
    });

    test('um relatório danificado não esconde os outros', () async {
      final path = '${temp.path}/rel.db';
      final store = ReportStore(
        factory: databaseFactoryFfi,
        databasePath: path,
        vault: vault,
      );
      await store.upsert(Report.fromJson(_minimalReportJson));
      await store.upsert(
        Report.fromJson({..._minimalReportJson, 'id': 'r-estragado'}),
      );
      await store.close();
      final db = await databaseFactoryFfi.openDatabase(path);
      await db.update(
        'reports',
        {'payload_json': 'gsv1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'},
        where: 'id = ?',
        whereArgs: ['r-estragado'],
      );
      await db.close();

      final reopened = ReportStore(
        factory: databaseFactoryFfi,
        databasePath: path,
        vault: vault,
      );
      final loaded = await reopened.load();
      expect(loaded.map((r) => r.id), ['r-migracao']);
      expect(reopened.lastLoadDamagedCount, 1);
      // Saving the visible list must not wipe the damaged row.
      await reopened.save(loaded);
      await reopened.close();
      final raw = await databaseFactoryFfi.openDatabase(path);
      final ids = (await raw.query('reports', columns: ['id']))
          .map((r) => r['id'])
          .toSet();
      await raw.close();
      expect(ids, containsAll(<String>['r-migracao', 'r-estragado']));
    });

    test('fotos antigas são cifradas e perdem o GPS', () async {
      final storage = LocalAttachmentStorage(
        documentsDirectoryProvider: () async => temp,
        vault: vault,
      );
      final dir = Directory('${temp.path}/grupo_sucuarana/reports/r1/attachments')
        ..createSync(recursive: true);
      final source = img.Image(width: 30, height: 20);
      source.exif.gpsIfd.gpsLatitude = -23.55;
      final photo = Uint8List.fromList(img.encodeJpg(source));
      final file = File('${dir.path}/antiga.jpg')..writeAsBytesSync(photo);
      File('${dir.path}/meio.jpg.tmp')
        ..writeAsBytesSync([1, 2, 3])
        ..setLastModifiedSync(DateTime.now().subtract(const Duration(hours: 1)));
      // A temporary file being written right now must be left alone.
      final busy = File('${dir.path}/agora.jpg.tmp')..writeAsBytesSync([4]);

      expect(await storage.encryptExistingFiles(), 1);
      expect(await storage.encryptExistingFiles(), 0); // idempotent

      final stored = await file.readAsBytes();
      expect(LocalVault.isEncrypted(stored), isTrue);
      expect(File('${dir.path}/meio.jpg.tmp').existsSync(), isFalse);
      expect(busy.existsSync(), isTrue);

      final read = await loadAttachmentBytes(
        ReportAttachment(
          id: 'antiga',
          localPath: file.path,
          originalName: 'antiga.jpg',
          caption: '',
          managedLocalFile: true,
        ),
        vault: vault,
      );
      expect(read, isNotNull);
      expect(imageHasMetadata(read!), isFalse);
      expect(img.decodeJpg(read)!.width, 30);
    });
  });
}

/// Stands in for the previous app version, which stored plain JSON.
class _PlainVault extends LocalVault {
  _PlainVault() : super.withKey(List<int>.filled(32, 0));
  @override
  Future<String> encryptText(String plain) async => plain;
}

final Map<String, dynamic> _minimalReportJson = () {
  final now = DateTime.utc(2026, 1, 2, 3);
  return <String, dynamic>{
    'id': 'r-migracao',
    'createdAt': now.toIso8601String(),
    'updatedAt': now.toIso8601String(),
    'identification': {
      'title': 'x',
      'date': now.toIso8601String(),
      'coordinator': 'y',
    },
    'operation': {'location': 'z', 'start': '08:00', 'end': '09:00'},
  };
}();
