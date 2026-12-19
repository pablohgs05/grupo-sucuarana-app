import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/attachment_storage.dart';
import 'package:grupo_sucuarana_app/image_privacy.dart';
import 'package:grupo_sucuarana_app/pdf/report_pdf_images.dart';
import 'package:image/image.dart' as img;

img.Image _picture(int width, int height, {int channels = 3}) {
  final source = img.Image(width: width, height: height, numChannels: channels);
  for (final pixel in source) {
    pixel
      ..r = (pixel.x * 11 + pixel.y * 7) % 256
      ..g = (pixel.x * 17 + pixel.y * 3) % 256
      ..b = (pixel.x * 5 + pixel.y * 19) % 256;
    if (channels == 4) pixel.a = pixel.x.isEven ? 0 : 255;
  }
  return source;
}

/// A phone-like photo: GPS, maker and a "rotate 90°" orientation tag.
Uint8List _photoWithGps({int width = 64, int height = 32}) {
  final source = _picture(width, height);
  source.exif.imageIfd.make = 'Telefone de Campo';
  source.exif.imageIfd.orientation = 6;
  source.exif.gpsIfd.gpsLatitude = -23.5505;
  source.exif.gpsIfd.gpsLongitude = -46.6333;
  return Uint8List.fromList(img.encodeJpg(source, quality: 95));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a foto de teste carrega GPS de verdade', () {
    final photo = _photoWithGps();
    final decoded = img.decodeJpg(photo)!;
    expect(decoded.exif.gpsIfd.gpsLatitude, closeTo(-23.5505, 0.001));
    expect(imageHasMetadata(photo), isTrue);
  });

  test('limpa EXIF/GPS e aplica a rotação nos pixels', () {
    final cleaned = cleanImageBytes(_photoWithGps());

    expect(cleaned.cleaned, isTrue);
    expect(imageHasMetadata(cleaned.bytes), isFalse);
    final decoded = img.decodeJpg(cleaned.bytes)!;
    expect(decoded.exif.isEmpty, isTrue);
    // Orientation 6 = rotate 90°: 64x32 becomes 32x64, still upright.
    expect(decoded.width, 32);
    expect(decoded.height, 64);
  });

  test('remove texto de PNG e mantém transparência', () {
    final source = _picture(40, 20, channels: 4);
    source.addTextData({'Location': '-23.55,-46.63'});
    final png = Uint8List.fromList(img.encodePng(source));
    expect(imageHasMetadata(png), isTrue);

    final cleaned = cleanImageBytes(png);
    expect(isPngBytes(cleaned.bytes), isTrue);
    expect(imageHasMetadata(cleaned.bytes), isFalse);
    expect(img.decodePng(cleaned.bytes)!.hasAlpha, isTrue);
  });

  test('bytes que não são imagem voltam intactos', () {
    final bytes = Uint8List.fromList(<int>[1, 2, 3, 4]);
    final cleaned = cleanImageBytes(bytes);
    expect(cleaned.cleaned, isFalse);
    expect(cleaned.bytes, bytes);
    expect(imageHasMetadata(bytes), isFalse);
  });

  test('foto limpa sem metadados não é reprocessada no anexo', () async {
    final plain = Uint8List.fromList(img.encodeJpg(_picture(30, 30)));
    expect(imageHasMetadata(plain), isFalse);
    final result = await cleanImageInBackground(plain);
    expect(result.cleaned, isFalse);
    expect(identical(result.bytes, plain), isTrue);
  });

  test('PDF: foto pequena com GPS sai sem metadados', () async {
    final photo = _photoWithGps();
    expect(photo.lengthInBytes, lessThan(700 * 1024));

    final forPdf = await optimizePdfImage(photo);

    expect(imageHasMetadata(forPdf), isFalse);
    expect(img.decodeJpg(forPdf)!.exif.isEmpty, isTrue);
  });

  test('PDF: foto grande com GPS é reduzida e limpa', () async {
    final photo = _photoWithGps(width: 640, height: 420);
    final forPdf = await optimizePdfImage(
      photo,
      maxDimension: 200,
      minBytes: 0,
    );

    final decoded = img.decodeJpg(forPdf)!;
    expect(decoded.exif.isEmpty, isTrue);
    expect(decoded.height, 200); // rotated: the long side is now vertical
  });

  test('anexo salvo no aparelho fica sem GPS', () async {
    final directory = await Directory.systemTemp.createTemp('privacy_test_');
    addTearDown(() => directory.delete(recursive: true));
    final storage = LocalAttachmentStorage(
      documentsDirectoryProvider: () async => directory,
      idFactory: () => 'foto-1',
    );

    final attachment = await storage.persistImage(
      reportId: 'r1',
      originalName: 'IMG_0001.HEIC.jpeg',
      bytes: _photoWithGps(),
    );

    expect(attachment.localPath, endsWith('foto-1.jpg'));
    final stored = await File(attachment.localPath).readAsBytes();
    expect(imageHasMetadata(stored), isFalse);
    expect(img.decodeJpg(stored)!.exif.isEmpty, isTrue);
  });
}
