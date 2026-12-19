import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'image_privacy.dart';
import 'report_attachment.dart';
import 'security/local_vault.dart';

typedef AttachmentDirectoryProvider = Future<Directory> Function();
typedef AttachmentIdFactory = String Function();
typedef AttachmentImageCleaner = Future<CleanedImage> Function(Uint8List bytes);

/// Thrown when a picked file is not a JPEG/PNG that the app can clean of
/// metadata (for example HEIC). Nothing is stored.
class UnsupportedAttachmentFormat implements Exception {
  const UnsupportedAttachmentFormat();
}

/// Removes EXIF/GPS and other metadata, off the UI isolate when needed.
Future<CleanedImage> cleanImageInBackground(Uint8List bytes) async {
  // Already clean: keep the picker's bytes untouched (no extra loss).
  if (!imageHasMetadata(bytes)) {
    return CleanedImage(bytes, ImageCleanStatus.clean);
  }
  return compute(_cleanInIsolate, bytes);
}

CleanedImage _cleanInIsolate(Uint8List bytes) => cleanImageBytes(bytes);

abstract class AttachmentStorage {
  Future<ReportAttachment> persistImage({
    required String reportId,
    required String originalName,
    required Uint8List bytes,
  });

  Future<void> delete(ReportAttachment attachment);

  /// Removes every managed file of one report (its whole folder).
  Future<void> deleteReport(String reportId);
}

class LocalAttachmentStorage implements AttachmentStorage {
  LocalAttachmentStorage({
    AttachmentDirectoryProvider? documentsDirectoryProvider,
    AttachmentIdFactory? idFactory,
    AttachmentImageCleaner? imageCleaner,
    LocalVault? vault,
  })  : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
        _idFactory = idFactory ?? const Uuid().v4,
        _imageCleaner = imageCleaner ?? cleanImageInBackground,
        _vault = vault ?? LocalVault.device;

  final AttachmentDirectoryProvider _documentsDirectoryProvider;
  final AttachmentIdFactory _idFactory;
  final AttachmentImageCleaner _imageCleaner;

  /// Photos are stored encrypted; see [loadAttachmentBytes].
  final LocalVault _vault;

  @override
  Future<ReportAttachment> persistImage({
    required String reportId,
    required String originalName,
    required Uint8List bytes,
  }) async {
    final root = await _managedRoot();
    final reportDirectory = Directory(
      p.join(root.path, _safeSegment(reportId), 'attachments'),
    );
    await reportDirectory.create(recursive: true);

    // Photos keep no EXIF/GPS: where and with which phone a photo was
    // taken must not travel with the report.
    final cleaned = await _imageCleaner(bytes);
    if (!cleaned.isClean) throw const UnsupportedAttachmentFormat();
    final id = _safeSegment(_idFactory());
    final extension = isPngBytes(cleaned.bytes)
        ? '.png'
        : isJpegBytes(cleaned.bytes)
            ? '.jpg'
            : _safeExtension(originalName);
    final file = File(p.join(reportDirectory.path, '$id$extension'));
    await _writeAtomically(file, await _vault.encrypt(cleaned.bytes));

    return ReportAttachment(
      id: id,
      localPath: file.path,
      originalName: _displayName(originalName),
      caption: '',
      managedLocalFile: true,
    );
  }

  @override
  Future<void> delete(ReportAttachment attachment) async {
    if (!attachment.managedLocalFile || attachment.localPath.isEmpty) {
      return;
    }

    final root = await _managedRoot();
    final rootPath = p.normalize(p.absolute(root.path));
    final candidatePath = p.normalize(p.absolute(attachment.localPath));

    if (!p.isWithin(rootPath, candidatePath)) {
      throw StateError(
        'Refusing to delete attachment outside managed local storage.',
      );
    }

    final file = File(candidatePath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<void> deleteReport(String reportId) async {
    final root = await _managedRoot();
    final directory = Directory(p.join(root.path, _safeSegment(reportId)));
    final rootPath = p.normalize(p.absolute(root.path));
    final candidatePath = p.normalize(p.absolute(directory.path));
    if (!p.isWithin(rootPath, candidatePath)) {
      throw StateError(
        'Refusing to delete a folder outside managed local storage.',
      );
    }
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }

  /// Encrypts photos saved before encryption existed, removing their
  /// metadata on the way. A photo that cannot be cleaned is still encrypted
  /// unchanged, so nothing is lost. Safe to run on every start.
  Future<int> encryptExistingFiles() async {
    final root = await _managedRoot();
    if (!await root.exists()) return 0;
    final files = <File>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      if (entity.path.endsWith(_tmpSuffix)) {
        // Leftover of an interrupted write (the original is untouched).
        // Recent ones may belong to a save happening right now.
        try {
          final age = DateTime.now().difference(await entity.lastModified());
          if (age > const Duration(minutes: 10)) await entity.delete();
        } catch (_) {}
        continue;
      }
      files.add(entity);
    }

    var migrated = 0;
    for (final file in files) {
      try {
        final bytes = await file.readAsBytes();
        if (LocalVault.isEncrypted(bytes)) continue;
        Uint8List clean;
        try {
          final cleaned = await _imageCleaner(bytes);
          clean = cleaned.isClean ? cleaned.bytes : bytes;
        } catch (_) {
          clean = bytes; // still encrypt it; never leave it in plain text
        }
        final sealed = await _vault.encrypt(clean);
        // The report may have been deleted meanwhile: do not bring it back.
        if (!await file.exists()) continue;
        await _writeAtomically(file, sealed);
        if (!await file.parent.exists()) {
          // Deleted during the write: remove the orphan we just created.
          try {
            await file.delete();
          } catch (_) {}
          continue;
        }
        migrated++;
      } on VaultKeyUnavailable {
        rethrow;
      } catch (_) {
        // Leave this file as it is and try again on the next start.
      }
    }
    return migrated;
  }

  static const _tmpSuffix = '.tmp';

  /// Writes to a temporary file and renames it over [target], so a crash
  /// never leaves a half-written photo in place of a good one.
  Future<void> _writeAtomically(File target, Uint8List bytes) async {
    final tmp = File('${target.path}$_tmpSuffix');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
  }

  Future<Directory> _managedRoot() async {
    final documents = await _documentsDirectoryProvider();
    return Directory(
      p.join(documents.path, 'grupo_sucuarana', 'reports'),
    );
  }

  String _safeSegment(String value) {
    final sanitized = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return sanitized.isEmpty ? 'item' : sanitized;
  }

  String _safeExtension(String originalName) {
    final extension = p.extension(originalName);
    if (RegExp(r'^\.[A-Za-z0-9]{1,10}$').hasMatch(extension)) {
      return extension.toLowerCase();
    }
    return '.bin';
  }

  String _displayName(String originalName) {
    final name = p.basename(originalName.trim());
    return name.isEmpty ? 'imagem' : name;
  }
}

/// Reads a stored attachment, decrypting it. Photos saved before encryption
/// are read as they are. Returns null when the file is missing or unreadable.
Future<Uint8List?> loadAttachmentBytes(
  ReportAttachment attachment, {
  LocalVault? vault,
}) async {
  if (attachment.localPath.trim().isEmpty) return null;
  try {
    final file = File(attachment.localPath);
    if (!await file.exists()) return null;
    return await (vault ?? LocalVault.device).decrypt(await file.readAsBytes());
  } on VaultKeyUnavailable {
    rethrow; // the PDF must not silently go out without its photos
  } on VaultDataCorrupted {
    rethrow;
  } catch (_) {
    return null;
  }
}
