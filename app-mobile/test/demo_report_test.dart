import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/demo_report.dart';
import 'package:grupo_sucuarana_app/report_sync.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('exemplo contém identificação fictícia e gera PDF offline', () async {
    final report = buildDemoReport();
    expect(report.title, contains('DEMONSTRAÇÃO'));
    expect(report.missing.name, 'Pessoa fictícia');
    expect(isReportSyncEligible(report), isFalse);
    expect(report.attachmentItems.single.managedLocalFile, isFalse);
    final bytes = await buildDemoReportPdfBytes(report);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(bytes.length, greaterThan(1500));
  });
}
