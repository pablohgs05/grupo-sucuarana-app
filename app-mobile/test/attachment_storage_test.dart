import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/security/local_vault.dart';
import 'package:grupo_sucuarana_app/attachment_storage.dart';
import 'package:grupo_sucuarana_app/image_privacy.dart';
import 'package:grupo_sucuarana_app/report_attachment.dart';

/// These tests cover file handling, not image cleaning (see
/// image_privacy_test.dart), so arbitrary bytes are accepted as clean.
Future<CleanedImage> _passThrough(Uint8List bytes) async =>
    CleanedImage(bytes, ImageCleanStatus.clean);

final _vault = LocalVault.withKey(List<int>.filled(32, 7));

void main() {
  late Directory tempDirectory;

  setUp(() async {
    tempDirectory =
        await Directory.systemTemp.createTemp('attachment_storage_test_');
  });

  tearDown(() async {
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  });

  test('deleteReport removes the whole folder of one report only', () async {
    var next = 0;
    final storage = LocalAttachmentStorage(
      vault: _vault,
      imageCleaner: _passThrough,
      documentsDirectoryProvider: () async => tempDirectory,
      idFactory: () => 'attachment-${next++}',
    );
    final bytes = Uint8List.fromList(<int>[1, 2, 3]);
    final gone = await storage.persistImage(
      reportId: 'report-apagar',
      originalName: 'a.jpg',
      bytes: bytes,
    );
    final kept = await storage.persistImage(
      reportId: 'report-manter',
      originalName: 'b.jpg',
      bytes: bytes,
    );

    await storage.deleteReport('report-apagar');

    expect(await File(gone.localPath).exists(), isFalse);
    expect(await File(gone.localPath).parent.parent.exists(), isFalse);
    expect(await File(kept.localPath).exists(), isTrue);
    // A missing folder is not an error.
    await storage.deleteReport('report-apagar');
    // Path tricks stay inside managed storage.
    await storage.deleteReport('..');
    expect(await File(kept.localPath).exists(), isTrue);
  });

  test('persists image bytes under managed report storage', () async {
    final storage = LocalAttachmentStorage(
      vault: _vault,
      imageCleaner: _passThrough,
      documentsDirectoryProvider: () async => tempDirectory,
      idFactory: () => 'attachment-001',
    );
    final bytes = Uint8List.fromList(<int>[1, 2, 3, 4]);

    final attachment = await storage.persistImage(
      reportId: 'report-test-001',
      originalName: 'imagem-ficticia.JPG',
      bytes: bytes,
    );

    expect(attachment.id, 'attachment-001');
    expect(attachment.originalName, 'imagem-ficticia.JPG');
    expect(attachment.caption, isEmpty);
    expect(attachment.managedLocalFile, isTrue);
    expect(
      attachment.localPath,
      contains('grupo_sucuarana${Platform.pathSeparator}reports'),
    );

    final persisted = File(attachment.localPath);
    expect(await persisted.exists(), isTrue);
    final stored = await persisted.readAsBytes();
    expect(LocalVault.isEncrypted(stored), isTrue);
    expect(await _vault.decrypt(stored), bytes);

    await storage.delete(attachment);
    expect(await persisted.exists(), isFalse);
  });

  test('does not delete legacy or unmanaged attachment paths', () async {
    final storage = LocalAttachmentStorage(
      vault: _vault,
      imageCleaner: _passThrough,
      documentsDirectoryProvider: () async => tempDirectory,
      idFactory: () => 'unused',
    );
    final external = File(
      '${tempDirectory.path}${Platform.pathSeparator}external-ficticio.jpg',
    );
    await external.writeAsBytes(<int>[7, 8, 9]);

    await storage.delete(
      ReportAttachment(
        id: 'legacy-0',
        localPath: external.path,
        originalName: 'external-ficticio.jpg',
        caption: '',
        managedLocalFile: false,
      ),
    );

    expect(await external.exists(), isTrue);
  });

  test('refuses managed deletion outside app attachment root', () async {
    final storage = LocalAttachmentStorage(
      vault: _vault,
      imageCleaner: _passThrough,
      documentsDirectoryProvider: () async => tempDirectory,
      idFactory: () => 'unused',
    );
    final external = File(
      '${tempDirectory.path}${Platform.pathSeparator}outside-ficticio.jpg',
    );
    await external.writeAsBytes(<int>[4, 5, 6]);

    await expectLater(
      storage.delete(
        ReportAttachment(
          id: 'unsafe',
          localPath: external.path,
          originalName: 'outside-ficticio.jpg',
          caption: '',
          managedLocalFile: true,
        ),
      ),
      throwsA(isA<StateError>()),
    );

    expect(await external.exists(), isTrue);
  });
}
