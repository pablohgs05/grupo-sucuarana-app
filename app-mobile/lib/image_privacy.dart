import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Result of [cleanImageBytes].
class CleanedImage {
  const CleanedImage(this.bytes, {required this.cleaned});

  final Uint8List bytes;

  /// False when the bytes could not be decoded and were returned unchanged.
  final bool cleaned;
}

/// Returns a copy of a JPEG/PNG image without metadata (EXIF with GPS,
/// device model and date, PNG text chunks), with the EXIF orientation baked
/// into the pixels so the photo keeps looking upright.
///
/// When [maxDimension] is given, the image is also reduced to fit it.
/// Bytes that cannot be decoded are returned unchanged with `cleaned: false`,
/// so a field photo is never lost because of a cleaning failure.
///
/// Synchronous and CPU-bound: call it from an isolate on a device.
CleanedImage cleanImageBytes(
  Uint8List bytes, {
  int? maxDimension,
  int jpegQuality = 90,
}) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) return CleanedImage(bytes, cleaned: false);

  var image = img.bakeOrientation(decoded);
  if (maxDimension != null &&
      math.max(image.width, image.height) > maxDimension) {
    image = image.width >= image.height
        ? img.copyResize(
            image,
            width: maxDimension,
            interpolation: img.Interpolation.linear,
          )
        : img.copyResize(
            image,
            height: maxDimension,
            interpolation: img.Interpolation.linear,
          );
  }
  image.exif.clear();
  image.textData = null;

  final encoded = isPngBytes(bytes) && image.hasAlpha
      ? img.encodePng(image, level: 6)
      : img.encodeJpg(image, quality: jpegQuality);
  return CleanedImage(Uint8List.fromList(encoded), cleaned: true);
}

/// True when JPEG/PNG bytes carry metadata segments that can identify a
/// place, device or person: JPEG APP1 (EXIF/XMP), APP13 (IPTC) and comments;
/// PNG eXIf and text chunks. Reads only segment headers, so it is cheap
/// enough for the UI isolate. Unknown formats report false.
bool imageHasMetadata(Uint8List bytes) {
  if (isPngBytes(bytes)) return _pngHasMetadata(bytes);
  if (bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
    return _jpegHasMetadata(bytes);
  }
  return false;
}

bool _jpegHasMetadata(Uint8List bytes) {
  var offset = 2;
  while (offset + 4 <= bytes.length) {
    if (bytes[offset] != 0xFF) return false;
    final marker = bytes[offset + 1];
    if (marker == 0xFF) {
      offset++;
      continue;
    }
    // Start of scan or end of image: no more header segments.
    if (marker == 0xDA || marker == 0xD9) return false;
    // Standalone markers without a length.
    if (marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
      offset += 2;
      continue;
    }
    if (marker == 0xE1 || marker == 0xED || marker == 0xFE) return true;
    final length = (bytes[offset + 2] << 8) | bytes[offset + 3];
    if (length < 2) return false;
    offset += 2 + length;
  }
  return false;
}

bool _pngHasMetadata(Uint8List bytes) {
  var offset = 8;
  while (offset + 8 <= bytes.length) {
    final length = (bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    final type = String.fromCharCodes(bytes.sublist(offset + 4, offset + 8));
    if (type == 'eXIf' || type == 'tEXt' || type == 'iTXt' || type == 'zTXt') {
      return true;
    }
    if (type == 'IEND' || length < 0) return false;
    offset += 12 + length;
  }
  return false;
}

bool isPngBytes(Uint8List bytes) =>
    bytes.length >= 8 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4E &&
    bytes[3] == 0x47;
