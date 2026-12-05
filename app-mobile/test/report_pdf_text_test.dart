import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/pdf/report_pdf_text.dart';

void main() {
  test('preserva pontuação, mantém sentido de status e remove emoji', () {
    const original =
        'Operação fictícia — localização • 13/10/2026 → encerramento ✅ 👽';
    final result = safePdfText(original);

    expect(result, contains('Operação fictícia — localização •'));
    expect(result, contains('13/10/2026 → encerramento'));
    expect(result, contains('[OK]'));
    expect(result, isNot(contains('[U+')));
    expect(result, isNot(contains('👽')));
  });

  test('emoji de teclado de celular não viram código', () {
    for (final emoji in <String>[
      '⭐',
      '⏰',
      '⌚',
      '▶️',
      'ℹ️',
      '⁉️',
      '1️⃣',
      '🇧🇷',
      '👍🏽',
      '👨‍👩‍👧',
      '①',
    ]) {
      final result = safePdfText('A $emoji B');
      expect(result, isNot(contains('[U+')), reason: emoji);
      expect(result.startsWith('A '), isTrue, reason: emoji);
    }
    expect(
      safePdfText('❌ área 3 ⚠ hipotermia ✔'),
      '[X] área 3 [ATENCAO] hipotermia [OK]',
    );
    expect(safePdfText('↖ norte'), ' ->  norte');
  });

  test('aspas curvas, reticências e quebras do Windows ficam legíveis', () {
    final result = safePdfText('“Relatório”…\r\n‘Teste’ — ok');
    expect(result, '“Relatório”…\n‘Teste’ — ok');
  });

  test('converte caracteres desconhecidos sem apagá-los silenciosamente', () {
    expect(safePdfText('A ✓ B ↔ C'), 'A [OK] B ↔ C');
    expect(safePdfText('\u{10380}'), '[U+10380]');
    expect(safePdfText(''), '');
  });

  test('narrativa longa vira um único bloco por parágrafo', () {
    final narrative = List.filled(
      250,
      'Equipe fictícia verificou o setor de teste.',
    ).join(' ');
    final paragraphs = pdfNarrativeParagraphs(narrative);
    // One block: the PDF wraps it naturally, never mid-sentence.
    expect(paragraphs, [narrative]);
  });

  test('quebras de parágrafo são mantidas', () {
    const value =
        'Primeiro parágrafo de teste.\r\n\r\n  \nSegundo parágrafo de teste.\n\n';
    expect(pdfNarrativeParagraphs(value), [
      'Primeiro parágrafo de teste.',
      'Segundo parágrafo de teste.',
    ]);
    expect(pdfNarrativeParagraphs('  '), isEmpty);
  });
}
