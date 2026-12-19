import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

enum ImageCleanStatus {
  /// Metadata removed (or there was none); bytes are safe to keep and share.
  clean,

  /// Not a JPEG/PNG this app can clean (e.g. HEIC): bytes returned unchanged
  /// and must not be stored or shared as an attachment.
  unsupported,
}

/// Result of [cleanImageBytes].
class CleanedImage {
  const CleanedImage(this.bytes, this.status);

  final Uint8List bytes;
  final ImageCleanStatus status;

  bool get isClean => status == ImageCleanStatus.clean;
}

/// Returns a JPEG/PNG without metadata that can identify a place, device or
/// person (EXIF with GPS, XMP, IPTC, comments, maker segments, PNG text
/// chunks, data appended after the image).
///
/// Upright photos are cleaned losslessly, by dropping metadata segments.
/// Rotated photos (EXIF orientation) and photos larger than [maxDimension]
/// are decoded, rotated into the pixels, reduced and re-encoded.
/// A JPEG/PNG that cannot be decoded is still cleaned losslessly.
///
/// Synchronous and CPU-bound: call it from an isolate on a device.
CleanedImage cleanImageBytes(
  Uint8List bytes, {
  int? maxDimension,
  int jpegQuality = 90,
}) {
  final isPng = isPngBytes(bytes);
  final isJpeg = isJpegBytes(bytes);
  if (!isPng && !isJpeg) {
    return CleanedImage(bytes, ImageCleanStatus.unsupported);
  }

  img.Image? decoded;
  try {
    decoded = isPng ? img.decodePng(bytes) : img.decodeJpg(bytes);
  } catch (_) {
    decoded = null;
  }

  // decodeJpg already turns the pixels upright and drops the orientation
  // tag, so read the orientation from the original bytes.
  img.ExifData? exif;
  try {
    exif = isJpeg ? img.decodeJpgExif(bytes) : decoded?.exif;
  } catch (_) {
    exif = null;
  }
  final rotated = decoded != null &&
      exif != null &&
      exif.imageIfd.hasOrientation &&
      exif.imageIfd.orientation != 1;
  final tooLarge = decoded != null &&
      maxDimension != null &&
      math.max(decoded.width, decoded.height) > maxDimension;

  if (decoded == null || (!rotated && !tooLarge)) {
    final stripped = stripImageMetadata(bytes);
    if (stripped != null) {
      return CleanedImage(stripped, ImageCleanStatus.clean);
    }
    if (decoded == null) {
      return CleanedImage(bytes, ImageCleanStatus.unsupported);
    }
  }

  var image = img.bakeOrientation(decoded);
  if (tooLarge) {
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

  final encoded = isPng && image.hasAlpha
      ? img.encodePng(image, level: 6)
      : img.encodeJpg(image, quality: jpegQuality);
  return CleanedImage(Uint8List.fromList(encoded), ImageCleanStatus.clean);
}

/// Removes metadata without re-encoding the pixels. Returns null when the
/// bytes are not a well-formed JPEG/PNG.
///
/// JPEG keeps only JFIF (APP0), Adobe colour info (APP14), ICC colour
/// profiles (APP2 `ICC_PROFILE`) and the image itself; it stops at the
/// end-of-image marker. PNG keeps every chunk except eXIf, tEXt, iTXt, zTXt
/// and tIME, and stops at IEND.
Uint8List? stripImageMetadata(Uint8List bytes) {
  if (isPngBytes(bytes)) return _stripPng(bytes);
  if (isJpegBytes(bytes)) return _stripJpeg(bytes);
  return null;
}

/// True unless the bytes are a well-formed JPEG/PNG with no metadata that
/// [stripImageMetadata] would remove. Unknown or malformed input counts as
/// "may have metadata" (fail closed). Cheap: reads only segment headers.
bool imageHasMetadata(Uint8List bytes) {
  final stripped = stripImageMetadata(bytes);
  if (stripped == null) return true;
  return stripped.length != bytes.length;
}

bool isPngBytes(Uint8List bytes) =>
    bytes.length >= 8 &&
    bytes[0] == 0x89 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x4E &&
    bytes[3] == 0x47 &&
    bytes[4] == 0x0D &&
    bytes[5] == 0x0A &&
    bytes[6] == 0x1A &&
    bytes[7] == 0x0A;

bool isJpegBytes(Uint8List bytes) =>
    bytes.length >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8;

const _iccSignature = <int>[
  0x49, 0x43, 0x43, 0x5F, 0x50, 0x52, 0x4F, 0x46, 0x49, 0x4C, 0x45, 0x00, //
];

bool _keepJpegSegment(Uint8List bytes, int marker, int start, int length) {
  if (marker == 0xE0 || marker == 0xEE) return true; // JFIF, Adobe
  if (marker == 0xE2) {
    // Keep ICC colour profiles only (drop MPF and other APP2 payloads).
    final payload = start + 4;
    if (length - 2 < _iccSignature.length) return false;
    for (var i = 0; i < _iccSignature.length; i++) {
      if (bytes[payload + i] != _iccSignature[i]) return false;
    }
    return true;
  }
  if (marker >= 0xE1 && marker <= 0xEF) return false; // EXIF, XMP, IPTC...
  if (marker == 0xFE) return false; // comment
  return true; // tables, frame headers, restart intervals...
}

Uint8List? _stripJpeg(Uint8List bytes) {
  final out = BytesBuilder(copy: false)..add(const [0xFF, 0xD8]);
  var offset = 2;
  while (offset + 4 <= bytes.length) {
    if (bytes[offset] != 0xFF) return null;
    final marker = bytes[offset + 1];
    if (marker == 0xFF) {
      offset++; // fill byte
      continue;
    }
    if (marker == 0xD8 ||
        marker == 0xD9 ||
        marker == 0x01 ||
        (marker >= 0xD0 && marker <= 0xD7)) {
      return null; // unexpected standalone marker before the scan
    }
    final length = (bytes[offset + 2] << 8) | bytes[offset + 3];
    if (length < 2 || offset + 2 + length > bytes.length) return null;

    if (marker == 0xDA) {
      // Start of scan: copy everything up to and including the first
      // end-of-image marker. Inside entropy-coded data 0xFF is always
      // followed by 0x00 or a restart marker, and later scans of a
      // progressive JPEG start with their own SOS, so the first FFD9 is
      // the real end. Anything after it (e.g. a second picture) is dropped.
      for (var i = offset + 2 + length; i + 1 < bytes.length; i++) {
        if (bytes[i] == 0xFF && bytes[i + 1] == 0xD9) {
          out.add(Uint8List.sublistView(bytes, offset, i + 2));
          return out.takeBytes();
        }
      }
      return null; // truncated: no end-of-image
    }

    if (_keepJpegSegment(bytes, marker, offset, length)) {
      out.add(Uint8List.sublistView(bytes, offset, offset + 2 + length));
    }
    offset += 2 + length;
  }
  return null;
}

const _pngDropped = {'eXIf', 'tEXt', 'iTXt', 'zTXt', 'tIME'};

Uint8List? _stripPng(Uint8List bytes) {
  final out = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(bytes, 0, 8));
  var offset = 8;
  while (offset + 12 <= bytes.length) {
    final length = (bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    if (length < 0 || offset + 12 + length > bytes.length) return null;
    final type = String.fromCharCodes(
      Uint8List.sublistView(bytes, offset + 4, offset + 8),
    );
    final end = offset + 12 + length;
    if (!_pngDropped.contains(type)) {
      out.add(Uint8List.sublistView(bytes, offset, end));
    }
    if (type == 'IEND') return out.takeBytes();
    offset = end;
  }
  return null; // truncated: no IEND
}
