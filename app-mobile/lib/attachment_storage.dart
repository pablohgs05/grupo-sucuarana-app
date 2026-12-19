import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'image_privacy.dart';
import 'report_attachment.dart';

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
  })  : _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory,
        _idFactory = idFactory ?? const Uuid().v4,
        _imageCleaner = imageCleaner ?? cleanImageInBackground;

  final AttachmentDirectoryProvider _documentsDirectoryProvider;
  final AttachmentIdFactory _idFactory;
  final AttachmentImageCleaner _imageCleaner;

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
    await file.writeAsBytes(cleaned.bytes, flush: true);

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
