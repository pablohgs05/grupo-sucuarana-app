import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

/// The four Liberation Sans variants are bundled in Flutter assets.
///
/// Liberation Sans is metric-compatible with Arial, the font of the
/// institutional model document, and is licensed under the SIL Open Font
/// License 1.1 (assets/fonts/OFL.txt). No font is fetched at PDF-generation
/// time; field devices can remain offline.
Future<pw.ThemeData>? _offlineTheme;

Future<pw.ThemeData> loadOfflinePdfTheme() =>
    _offlineTheme ??= _buildOfflinePdfTheme();

Future<pw.ThemeData> _buildOfflinePdfTheme() async {
  const directory = 'assets/fonts';
  final regular = await rootBundle.load(
    '$directory/LiberationSans-Regular.ttf',
  );
  final bold = await rootBundle.load('$directory/LiberationSans-Bold.ttf');
  final italic = await rootBundle.load('$directory/LiberationSans-Italic.ttf');
  final boldItalic = await rootBundle.load(
    '$directory/LiberationSans-BoldItalic.ttf',
  );

  return pw.ThemeData.withFont(
    base: pw.Font.ttf(regular),
    bold: pw.Font.ttf(bold),
    italic: pw.Font.ttf(italic),
    boldItalic: pw.Font.ttf(boldItalic),
  );
}

/// Official crest of the group, bundled for offline use on the cover, the
/// page header and the signature block.
Future<pw.MemoryImage>? _crest;

Future<pw.MemoryImage> loadInstitutionalCrest() => _crest ??= _loadCrest();

Future<pw.MemoryImage> _loadCrest() async {
  final data = await rootBundle.load('assets/images/brasao_gs.png');
  return pw.MemoryImage(data.buffer.asUint8List());
}
