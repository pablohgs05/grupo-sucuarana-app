import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

import 'pdf/report_pdf_document.dart';
import 'pdf/report_pdf_plan.dart';
import 'report_model.dart';

String reportPdfFilename(Report report) =>
    'relatorio-${report.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf';

/// Shared copies younger than this may still be read by the app the user
/// shared to (an unsent e-mail or chat keeps pointing at the file).
const sharedPdfGracePeriod = Duration(minutes: 30);

Future<Uint8List> buildReportPdfBytes(
  Report report, {
  ReportAttachmentBytesLoader attachmentBytesLoader = loadLocalReportAttachment,
}) => buildInstitutionalReportPdf(
  ReportPdfPlan.fromReport(report),
  attachmentBytesLoader: attachmentBytesLoader,
);

Future<void> shareReportPdfBytes(
  Uint8List bytes, {
  required String filename,
}) async {
  // Old copies left by earlier shares are no longer needed.
  await clearSharedReportPdfs(olderThan: sharedPdfGracePeriod);
  await Printing.sharePdf(bytes: bytes, filename: filename);
}

/// Deletes report PDFs that the share sheet left in the app cache
/// (`<cache>/share/relatorio-*.pdf`, written by the printing plugin).
///
/// Only files last modified more than [olderThan] ago are removed. With
/// [onlyFilename], just that report's copy is removed, whatever its age.
///
/// Never throws: a failure here must not block sharing or app start.
Future<int> clearSharedReportPdfs({
  Future<Directory> Function()? cacheDirectory,
  Duration olderThan = Duration.zero,
  String? onlyFilename,
  DateTime? now,
}) async {
  var removed = 0;
  try {
    final cache = await (cacheDirectory ?? getTemporaryDirectory)();
    final share = Directory(p.join(cache.path, 'share'));
    if (!await share.exists()) return 0;
    await for (final entity in share.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (entity is File &&
          name.startsWith('relatorio-') &&
          name.endsWith('.pdf') &&
          (onlyFilename == null || name == onlyFilename)) {
        try {
          if (onlyFilename == null && olderThan > Duration.zero) {
            final modified = await entity.lastModified();
            if ((now ?? DateTime.now()).difference(modified) < olderThan) {
              continue;
            }
          }
          await entity.delete();
          removed++;
        } catch (_) {}
      }
    }
  } catch (_) {}
  return removed;
}

Future<bool> printReportPdfBytes(Uint8List bytes, {required String filename}) =>
    Printing.layoutPdf(
      name: filename,
      onLayout: (PdfPageFormat _) async => bytes,
    );

Future<void> exportReportPdf(Report report) async {
  final bytes = await buildReportPdfBytes(report);
  await shareReportPdfBytes(bytes, filename: reportPdfFilename(report));
}
