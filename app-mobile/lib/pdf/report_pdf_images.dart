import 'package:flutter/foundation.dart';

import '../image_privacy.dart';

/// Prepare an image for an A4 annex without touching the stored original.
///
/// Every image is cleaned of metadata (EXIF with GPS, device and date) so
/// the shared PDF never carries where or with which phone a photo was taken.
/// Large images are also reduced; small ones are re-encoded at higher
/// quality to limit loss. Transparency is retained for PNG with alpha.
/// Work runs in a background isolate.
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
    // An optimization failure must not remove a valid field attachment.
    return bytes;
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
  if (!cleaned.cleaned) return input.bytes;

  // A bigger result is only acceptable when it removed metadata.
  if (cleaned.bytes.length >= input.bytes.length &&
      !imageHasMetadata(input.bytes)) {
    return input.bytes;
  }
  return cleaned.bytes;
}
