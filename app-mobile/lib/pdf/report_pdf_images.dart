import 'package:flutter/foundation.dart';

import '../image_privacy.dart';

/// Prepare an image for an A4 annex without touching the stored original.
///
/// Every image leaves without metadata (EXIF with GPS, device, date, XMP...)
/// so the shared PDF never says where or with which phone a photo was taken.
/// Large images are also reduced. Small upright images are cleaned without
/// re-encoding. Transparency is retained for PNG with alpha. Heavy work runs
/// in a background isolate.
///
/// Fails closed: an image that cannot be cleaned and may carry metadata
/// comes back empty, and the PDF shows the "image unavailable" box instead.
Future<Uint8List> optimizePdfImage(
  Uint8List bytes, {
  int maxDimension = 1800,
  int minBytes = 700 * 1024,
}) async {
  if (maxDimension <= 0 || minBytes < 0) {
    throw ArgumentError('Image optimization bounds must be positive.');
  }

  // Small files without metadata are used as-is to avoid quality loss.
  if (bytes.lengthInBytes < minBytes && !imageHasMetadata(bytes)) {
    return bytes;
  }

  try {
    return await compute(
      _optimizePdfImageInIsolate,
      (bytes: bytes, maxDimension: maxDimension, minBytes: minBytes),
    );
  } catch (_) {
    return imageHasMetadata(bytes) ? Uint8List(0) : bytes;
  }
}

Uint8List _optimizePdfImageInIsolate(
  ({Uint8List bytes, int maxDimension, int minBytes}) input,
) {
  final small = input.bytes.lengthInBytes < input.minBytes;
  final cleaned = cleanImageBytes(
    input.bytes,
    maxDimension: small ? null : input.maxDimension,
    jpegQuality: small ? 90 : 78,
  );
  if (!cleaned.isClean) return Uint8List(0);

  // A bigger result is only acceptable when it removed metadata.
  if (cleaned.bytes.length >= input.bytes.length &&
      !imageHasMetadata(input.bytes)) {
    return input.bytes;
  }
  return cleaned.bytes;
}
