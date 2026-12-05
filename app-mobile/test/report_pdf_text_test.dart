import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/pdf/report_pdf_text.dart';

void main() {
  test('preserva acentos e pontuação e remove emoji sem deixar códigos', () {
    const original =
        'Operação fictícia — localização • 13/10/2026 → encerramento ✅ 👽';
    final result = safePdfText(original);

    expect(result, contains('Operação fictícia — localização •'));
    expect(result, contains('13/10/2026 → encerramento'));
    expect(result, isNot(contains('[U+')));
    expect(result, isNot(contains('👽')));
    expect(result, isNot(contains('✅')));
    expect(result, contains('—'));
    expect(result, contains('•'));
    expect(original, contains('—'));
  });

  test('aspas curvas, reticências e quebras do Windows ficam legíveis', () {
    final result = safePdfText('“Relatório”…\r\n‘Teste’ — ok');
    expect(result, '“Relatório”…\n‘Teste’ — ok');
  });

  test('converte caracteres desconhecidos sem apagá-los silenciosamente', () {
    expect(safePdfText('A ✓ B ↔ C'), 'A [OK] B ↔ C');
    expect(safePdfText('①'), '[U+2460]');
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
