import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/report_pdf.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory cache;

  setUp(() async {
    cache = await Directory.systemTemp.createTemp('share_cache_test_');
  });

  tearDown(() async {
    if (await cache.exists()) await cache.delete(recursive: true);
  });

  test('remove PDFs de relatório deixados pelo compartilhamento', () async {
    final share = Directory(p.join(cache.path, 'share'))..createSync();
    final pdf = File(p.join(share.path, 'relatorio-ficticio.pdf'))
      ..writeAsStringSync('%PDF');
    final other = File(p.join(share.path, 'outro-app.pdf'))
      ..writeAsStringSync('%PDF');

    final removed = await clearSharedReportPdfs(
      cacheDirectory: () async => cache,
    );

    expect(removed, 1);
    expect(pdf.existsSync(), isFalse);
    expect(other.existsSync(), isTrue);
  });

  test('sem pasta de compartilhamento ou com erro, não falha', () async {
    expect(await clearSharedReportPdfs(cacheDirectory: () async => cache), 0);
    expect(
      await clearSharedReportPdfs(
        cacheDirectory: () async => throw StateError('sem cache'),
      ),
      0,
    );
  });

  test(
    'cópia recente não é apagada (outro app ainda pode estar lendo)',
    () async {
      final share = Directory(p.join(cache.path, 'share'))..createSync();
      final recent = File(p.join(share.path, 'relatorio-novo.pdf'))
        ..writeAsStringSync('%PDF');
      final old = File(p.join(share.path, 'relatorio-velho.pdf'))
        ..writeAsStringSync('%PDF');
      old.setLastModifiedSync(
        DateTime.now().subtract(const Duration(hours: 2)),
      );

      final removed = await clearSharedReportPdfs(
        cacheDirectory: () async => cache,
        olderThan: sharedPdfGracePeriod,
      );

      expect(removed, 1);
      expect(recent.existsSync(), isTrue);
      expect(old.existsSync(), isFalse);
    },
  );

  test(
    'ao apagar um relatório, remove só a cópia dele, mesmo recente',
    () async {
      final share = Directory(p.join(cache.path, 'share'))..createSync();
      final mine = File(p.join(share.path, 'relatorio-a.pdf'))
        ..writeAsStringSync('%PDF');
      final other = File(p.join(share.path, 'relatorio-b.pdf'))
        ..writeAsStringSync('%PDF');

      final removed = await clearSharedReportPdfs(
        cacheDirectory: () async => cache,
        olderThan: sharedPdfGracePeriod,
        onlyFilename: 'relatorio-a.pdf',
      );

      expect(removed, 1);
      expect(mine.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
    },
  );
}
