import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/picker_cache.dart';
import 'package:path/path.dart' as p;

void main() {
  test('apaga só as cópias deixadas pelo seletor de imagens', () async {
    final cache = await Directory.systemTemp.createTemp('picker_cache_');
    addTearDown(() => cache.delete(recursive: true));

    Future<File> file(String name) =>
        File(p.join(cache.path, name)).create(recursive: true);

    final camera = await file(
      '3f2b8c1e-1a2b-4c3d-8e9f-0123456789ab1234567890.jpg',
    );
    final galleryCopy = await file(
      '9a8b7c6d-5e4f-4a3b-9c2d-1e0f9a8b7c6d/IMG_0001.jpg',
    );
    final scaled = await file('scaled_IMG_0001.jpg');
    final sharedPdf = await file('relatorios_compartilhados/rel.pdf');
    final other = await file('flutter_engine_cache.bin');

    await sweepImagePickerCache(cache);

    expect(await camera.exists(), isFalse);
    expect(await galleryCopy.parent.exists(), isFalse);
    expect(await scaled.exists(), isFalse);
    expect(await sharedPdf.exists(), isTrue);
    expect(await other.exists(), isTrue);
  });
}
