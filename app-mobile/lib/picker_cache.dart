import 'dart:io';

import 'package:path/path.dart' as p;

final _uuidPrefix = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
);

/// Deletes the copies that the Android image picker leaves in the app cache:
/// camera captures (`<uuid>….jpg`), gallery copies (`<uuid>/<name>`) and
/// resized copies (`scaled_<name>`). They may still carry EXIF/GPS; the
/// cleaned copy kept by [AttachmentStorage] is the only one that must stay.
///
/// Call it only when no pick is in progress and no photo is waiting to be
/// recovered after Android closed the app during the camera.
Future<void> sweepImagePickerCache(Directory cache) async {
  if (!await cache.exists()) return;
  await for (final entity in cache.list(followLinks: false)) {
    final name = p.basename(entity.path);
    if (!_uuidPrefix.hasMatch(name) && !name.startsWith('scaled_')) continue;
    try {
      await entity.delete(recursive: true);
    } catch (_) {
      // Best effort: the cache is private to the app.
    }
  }
}
