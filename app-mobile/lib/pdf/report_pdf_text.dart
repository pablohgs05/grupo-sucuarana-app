/// Prepare PDF text for the four bundled Liberation Sans font variants
/// (metric-compatible with Arial, used by the institutional model document).
///
/// Portuguese accents, dashes, quotation marks, bullets and arrows remain
/// unchanged. Status symbols (✅ ❌ ⚠) become [OK], [X] and [ATENCAO]; other
/// emoji are dropped, because they would otherwise print as codes. Other rare symbols missing from
/// the bundled font are represented by a readable fallback, never a
/// missing-glyph box. Original data is preserved in the report.
/// The supported intervals are the common cmap of the four pinned font files.
/// See assets/fonts/OFL.txt for their license.
String safePdfText(String source) {
  final result = StringBuffer();
  for (final rune in source.runes) {
    if (rune == 0x0A) {
      result.write('\n');
      continue;
    }
    if (rune == 0x0D) continue;
    if (rune == 0x09 || rune == 0x00A0 || rune == 0x2007 || rune == 0x202F) {
      result.write(' ');
      continue;
    }
    if (rune == 0x200B ||
        rune == 0x200C ||
        rune == 0x200D ||
        rune == 0xFE0E ||
        rune == 0xFE0F ||
        rune == 0xFEFF) {
      continue;
    }

    // Status symbols carry meaning in field notes: keep it as text.
    final status = _statusSymbols[rune];
    if (status != null) {
      result.write(status);
      continue;
    }
    if (_supportedByFont(rune)) {
      result.writeCharCode(rune);
      continue;
    }
    if (_isEmoji(rune)) continue;

    switch (rune) {
      case 0x2010:
      case 0x2011:
      case 0x2012:
      case 0x2015:
      case 0x2212:
        result.write('-');
      case 0x21D0:
        result.write(' <- ');
      case 0x21D4:
        result.write(' <-> ');
      default:
        if (rune >= 0x2190 && rune <= 0x21FF) {
          // Arrows the font lacks (e.g. diagonal ones) keep a direction hint.
          result.write(' -> ');
        } else {
          result.write('[U+${rune.toRadixString(16).toUpperCase()}]');
        }
    }
  }
  return result.toString();
}

const _statusSymbols = <int, String>{
  0x2705: '[OK]',
  0x2713: '[OK]',
  0x2714: '[OK]',
  0x2611: '[OK]',
  0x274C: '[X]',
  0x274E: '[X]',
  0x2717: '[X]',
  0x2718: '[X]',
  0x26A0: '[ATENCAO]',
};

// Pictographic emoji not covered by the font (checked after the font). Covers
// the emoji blocks, technical/symbol blocks used by phone keyboards, enclosed
// numbers, regional indicators, skin tones and the keycap/tag modifiers.
bool _isEmoji(int rune) =>
    (rune >= 0x1F000 && rune <= 0x1FAFF) ||
    (rune >= 0x2300 && rune <= 0x23FF) ||
    (rune >= 0x2460 && rune <= 0x24FF) ||
    (rune >= 0x25A0 && rune <= 0x27BF) ||
    (rune >= 0x2900 && rune <= 0x297F) ||
    (rune >= 0x2B00 && rune <= 0x2BFF) ||
    (rune >= 0xE0020 && rune <= 0xE007F) ||
    rune == 0x2049 ||
    rune == 0x2139 ||
    rune == 0x20E3 ||
    rune == 0x3030 ||
    rune == 0x303D ||
    rune == 0x3297 ||
    rune == 0x3299;

bool _supportedByFont(int codepoint) {
  var low = 0;
  var high = _fontGlyphRanges.length - 1;
  while (low <= high) {
    final mid = (low + high) ~/ 2;
    final range = _fontGlyphRanges[mid];
    if (codepoint < range.$1) {
      high = mid - 1;
    } else if (codepoint > range.$2) {
      low = mid + 1;
    } else {
      return true;
    }
  }
  return false;
}

const _fontGlyphRanges = <(int, int)>[
  (0x20, 0x7E),
  (0xA0, 0x36F),
  (0x374, 0x375),
  (0x37A, 0x37E),
  (0x384, 0x38A),
  (0x38C, 0x38C),
  (0x38E, 0x3A1),
  (0x3A3, 0x3CE),
  (0x3D0, 0x513),
  (0x51A, 0x51D),
  (0x591, 0x5C7),
  (0x5D0, 0x5EA),
  (0x5F0, 0x5F4),
  (0x1D00, 0x1DCA),
  (0x1DFE, 0x1E9B),
  (0x1E9E, 0x1E9E),
  (0x1EA0, 0x1EF9),
  (0x1F00, 0x1F15),
  (0x1F18, 0x1F1D),
  (0x1F20, 0x1F45),
  (0x1F48, 0x1F4D),
  (0x1F50, 0x1F57),
  (0x1F59, 0x1F59),
  (0x1F5B, 0x1F5B),
  (0x1F5D, 0x1F5D),
  (0x1F5F, 0x1F7D),
  (0x1F80, 0x1FB4),
  (0x1FB6, 0x1FC4),
  (0x1FC6, 0x1FD3),
  (0x1FD6, 0x1FDB),
  (0x1FDD, 0x1FEF),
  (0x1FF2, 0x1FF4),
  (0x1FF6, 0x1FFE),
  (0x2000, 0x2010),
  (0x2012, 0x2022),
  (0x2026, 0x2026),
  (0x202A, 0x2030),
  (0x2032, 0x2034),
  (0x2039, 0x203A),
  (0x203C, 0x203C),
  (0x203E, 0x203E),
  (0x2044, 0x2044),
  (0x205E, 0x205E),
  (0x206A, 0x206F),
  (0x2074, 0x2079),
  (0x207F, 0x2089),
  (0x2090, 0x2094),
  (0x20A0, 0x20B5),
  (0x20BF, 0x20BF),
  (0x20F0, 0x20F0),
  (0x2105, 0x2105),
  (0x2113, 0x2113),
  (0x2116, 0x2117),
  (0x2122, 0x2122),
  (0x2126, 0x2126),
  (0x212E, 0x212E),
  (0x214D, 0x214E),
  (0x2153, 0x2154),
  (0x215B, 0x215E),
  (0x2184, 0x2184),
  (0x2190, 0x2195),
  (0x21A8, 0x21A8),
  (0x21D4, 0x21D4),
  (0x2202, 0x2202),
  (0x2206, 0x2206),
  (0x220F, 0x220F),
  (0x2211, 0x2212),
  (0x2215, 0x2215),
  (0x2219, 0x221A),
  (0x221E, 0x221F),
  (0x2229, 0x2229),
  (0x222B, 0x222B),
  (0x2248, 0x2248),
  (0x2260, 0x2262),
  (0x2264, 0x2265),
  (0x2302, 0x2302),
  (0x2310, 0x2310),
  (0x2320, 0x2321),
  (0x2500, 0x2500),
  (0x2502, 0x2502),
  (0x250C, 0x250C),
  (0x2510, 0x2510),
  (0x2514, 0x2514),
  (0x2518, 0x2518),
  (0x251C, 0x251C),
  (0x2524, 0x2524),
  (0x252C, 0x252C),
  (0x2534, 0x2534),
  (0x253C, 0x253C),
  (0x2550, 0x256C),
  (0x2580, 0x2580),
  (0x2584, 0x2584),
  (0x2588, 0x2588),
  (0x258C, 0x258C),
  (0x2590, 0x2593),
  (0x25A0, 0x25A1),
  (0x25AA, 0x25AC),
  (0x25B2, 0x25B2),
  (0x25BA, 0x25BA),
  (0x25BC, 0x25BC),
  (0x25C4, 0x25C4),
  (0x25CA, 0x25CC),
  (0x25CF, 0x25D9),
  (0x25E6, 0x25E6),
  (0x263A, 0x263C),
  (0x263F, 0x2647),
  (0x2660, 0x2660),
  (0x2663, 0x2663),
  (0x2665, 0x2666),
  (0x2669, 0x266C),
  (0x266F, 0x266F),
  (0x2C60, 0x2C6D),
  (0x2C71, 0x2C77),
  (0x2E17, 0x2E17),
  (0xA717, 0xA721),
  (0xA788, 0xA78C),
  (0xFB01, 0xFB02),
  (0xFB1D, 0xFB36),
  (0xFB38, 0xFB3C),
  (0xFB3E, 0xFB3E),
  (0xFB40, 0xFB41),
  (0xFB43, 0xFB44),
  (0xFB46, 0xFB4F),
  (0xFE20, 0xFE23),
  (0xFFFC, 0xFFFC),
];

/// Split a narrative into its paragraphs (blank-line separated).
///
/// Each paragraph is rendered as one flowing text block that may continue on
/// the next page, so lines are never broken in the middle of a sentence.
List<String> pdfNarrativeParagraphs(String value) => value
    .replaceAll('\r\n', '\n')
    .trim()
    .split(RegExp(r'\n[ \t]*\n'))
    .map((paragraph) => paragraph.trim())
    .where((paragraph) => paragraph.isNotEmpty)
    .toList(growable: false);
