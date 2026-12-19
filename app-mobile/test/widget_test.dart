import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grupo_sucuarana_app/attachment_storage.dart';
import 'package:grupo_sucuarana_app/operational_report.dart';
import 'package:grupo_sucuarana_app/report_attachment.dart';
import 'package:grupo_sucuarana_app/main.dart';
import 'package:grupo_sucuarana_app/report_model.dart';
import 'package:grupo_sucuarana_app/report_store.dart';
import 'package:grupo_sucuarana_app/search_triage.dart';

void main() {
  testWidgets('exibe a tela inicial após carregar relatórios', (tester) async {
    final repository = _FakeReportRepository();

    await tester.pumpWidget(
      GrupoSucuaranaApp(reportRepository: repository),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    repository.completeNext(const <Report>[]);
    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Suçuarana Relatórios'), findsOneWidget);
    expect(find.text('Novo relatório'), findsOneWidget);
    expect(find.byTooltip('Relatório de exemplo'), findsOneWidget);
    expect(find.text('Ver relatório de exemplo'), findsOneWidget);
    expect(repository.upserts, isEmpty);
    expect(find.text('Nenhum relatório ainda'), findsOneWidget);
  });

  testWidgets('mostra erro e permite tentar carregar novamente', (tester) async {
    final repository = _FakeReportRepository();

    await tester.pumpWidget(
      GrupoSucuaranaApp(reportRepository: repository),
    );

    repository.failNext(StateError('falha simulada'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      find.text('Não foi possível carregar os relatórios salvos.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Tentar novamente'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    repository.completeNext(const <Report>[]);
    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Nenhum relatório ainda'), findsOneWidget);
  });

  testWidgets('ordena uma lista imutável sem modificar a origem', (tester) async {
    final repository = _FakeReportRepository();
    final older = _fakeReport(
      id: 'older',
      title: 'Relatório antigo',
      updatedAt: DateTime.utc(2026, 9, 30),
    );
    final newer = _fakeReport(
      id: 'newer',
      title: 'Relatório novo',
      updatedAt: DateTime.utc(2026, 10, 1),
    );
    final reports = List<Report>.unmodifiable([older, newer]);

    await tester.pumpWidget(
      GrupoSucuaranaApp(reportRepository: repository),
    );

    repository.completeNext(reports);
    await tester.pump();
    await tester.pump();

    expect(find.text('Relatório novo'), findsOneWidget);
    expect(find.text('Relatório antigo'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Relatório novo')).dy,
      lessThan(tester.getTopLeft(find.text('Relatório antigo')).dy),
    );
    expect(reports.first.id, 'older');
  });

  testWidgets('apagar relatório pede confirmação e apaga relatório e fotos',
      (tester) async {
    final repository = _FakeReportRepository();
    final attachments = _FakeAttachmentStorage();
    await tester.pumpWidget(
      GrupoSucuaranaApp(
        reportRepository: repository,
        attachmentStorage: attachments,
      ),
    );
    repository.completeNext([
      _fakeReport(
        id: 'apagar-ficticio',
        title: 'Relatório para apagar',
        updatedAt: DateTime.utc(2026, 10, 13),
      ),
    ]);
    await tester.pump();
    await tester.pump();

    // Cancelar não apaga nada.
    await tester.tap(find.byKey(const ValueKey('delete-report-apagar-ficticio')));
    await tester.pumpAndSettle();
    expect(find.text('Apagar relatório?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(repository.deleted, isEmpty);
    expect(attachments.deletedReports, isEmpty);

    await tester.tap(find.byKey(const ValueKey('delete-report-apagar-ficticio')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-delete-report')));
    await tester.pump();
    await tester.pump();
    repository.completeNext(<Report>[]);
    await tester.pump();
    await tester.pump();

    expect(repository.deleted, <String>['apagar-ficticio']);
    expect(attachments.deletedReports, <String>['apagar-ficticio']);
    expect(find.text('Relatório para apagar'), findsNothing);
    expect(find.text('Relatório apagado.'), findsOneWidget);
  });

  testWidgets('home resume rascunhos e relatórios prontos', (tester) async {
    final repository = _FakeReportRepository();
    await tester.pumpWidget(
      GrupoSucuaranaApp(reportRepository: repository),
    );
    repository.completeNext([
      _fakeReport(
        id: 'draft-summary',
        updatedAt: DateTime.utc(2026, 10, 13),
        title: 'Rascunho fictício',
        lifecycle: ReportLifecycle.draft,
      ),
      _fakeReport(
        id: 'ready-summary',
        updatedAt: DateTime.utc(2026, 10, 13),
        title: 'Pronto fictício',
        lifecycle: ReportLifecycle.readyForReview,
      ),
    ]);
    await tester.pump();
    await tester.pump();

    expect(find.text('Seu trabalho neste dispositivo'), findsOneWidget);
    expect(find.text('1 rascunho(s) • 1 pronto(s) para revisão'), findsOneWidget);
  });

  testWidgets('home oferece preview para relatório revisado, não para rascunho',
      (tester) async {
    final repository = _FakeReportRepository();
    final ready = _fakeReport(
      id: 'ready-home',
      title: 'Relatório revisado fictício',
      updatedAt: DateTime.utc(2026, 10, 5, 16),
      lifecycle: ReportLifecycle.readyForReview,
    );
    final draft = _fakeReport(
      id: 'draft-home',
      title: 'Rascunho fictício',
      updatedAt: DateTime.utc(2026, 10, 5, 15),
      lifecycle: ReportLifecycle.draft,
    );

    await tester.pumpWidget(
      GrupoSucuaranaApp(reportRepository: repository),
    );

    repository.completeNext(<Report>[ready, draft]);
    await tester.pump();
    await tester.pump();

    expect(
      find.byKey(const ValueKey('preview-report-ready-home')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('preview-report-draft-home')),
      findsNothing,
    );
  });

  testWidgets('navega pelo formulário estruturado', (tester) async {
    final repository = _FakeReportRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(reportRepository: repository),
      ),
    );
    await tester.pump();

    expect(find.text('Identificação'), findsOneWidget);
    expect(find.text('Título do relatório'), findsOneWidget);
    expect(find.text('Próximo'), findsWidgets);
    expect(find.text('Rascunho local'), findsOneWidget);
  });

  testWidgets('salva rascunho automaticamente após edição', (tester) async {
    final repository = _FakeReportRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(reportRepository: repository),
      ),
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Título do relatório'),
      'Rascunho fictício',
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();

    expect(repository.upserts, isNotEmpty);
    expect(repository.upserts.last.title, 'Rascunho fictício');
    expect(repository.upserts.last.lifecycle, ReportLifecycle.draft);
    expect(find.text('Salvo no dispositivo'), findsOneWidget);
  });

  testWidgets('salva o cargo do responsável no rascunho', (tester) async {
    final repository = _FakeReportRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(reportRepository: repository),
      ),
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Cargo/função do responsável'),
      'Cargo fictício',
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();

    expect(repository.upserts, isNotEmpty);
    expect(
      repository.upserts.last.identification.coordinatorRole,
      'Cargo fictício',
    );
  });

  testWidgets('restaura a seção estável salva de um rascunho', (tester) async {
    final repository = _FakeReportRepository();
    final report = _fakeReport(
      id: 'draft-001',
      title: 'Rascunho recuperado',
      updatedAt: DateTime.utc(2026, 10, 1, 15),
      lifecycle: ReportLifecycle.draft,
      lastEditedStep: 0,
      lastEditedSection: 'healthAndBehavior',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(
          report: report,
          reportRepository: repository,
        ),
      ),
    );

    expect(find.text('Saúde e comportamento'), findsOneWidget);
    expect(find.text('Etapa 9 de 17'), findsOneWidget);
    expect(find.text('Salvo no dispositivo'), findsOneWidget);
    expect(find.byTooltip('Visualizar PDF'), findsOneWidget);
  });

  testWidgets('mapeia posição legada para a nova seção', (tester) async {
    final repository = _FakeReportRepository();
    final report = _fakeReport(
      id: 'legacy-draft-001',
      title: 'Rascunho legado fictício',
      updatedAt: DateTime.utc(2026, 10, 1, 15),
      lifecycle: ReportLifecycle.draft,
      lastEditedStep: 3,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(
          report: report,
          reportRepository: repository,
        ),
      ),
    );

    expect(find.text('Descrição física'), findsOneWidget);
    expect(find.text('Etapa 7 de 17'), findsOneWidget);
  });

  testWidgets('autosave persiste campo estruturado da triagem', (tester) async {
    final repository = _FakeReportRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(reportRepository: repository),
      ),
    );

    await tester.tap(find.text('Próximo'));
    await tester.pump();

    expect(find.text('Dados do formulário'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Número do formulário'),
      'FORM-FICTICIO-001',
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();

    expect(repository.upserts, isNotEmpty);
    expect(
      repository.upserts.last.searchTriage.metadata.formNumber,
      'FORM-FICTICIO-001',
    );
    expect(repository.upserts.last.lifecycle, ReportLifecycle.draft);
  });

  testWidgets('normaliza data e hora da triagem durante digitação',
      (tester) async {
    final repository = _FakeReportRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(reportRepository: repository),
      ),
    );

    await tester.tap(find.text('Próximo'));
    await tester.pump();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Data do fato'),
      '06102026',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Hora do fato'),
      '1238',
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();

    expect(repository.upserts, isNotEmpty);
    expect(
      repository.upserts.last.searchTriage.metadata.factDate,
      '06/10/2026',
    );
    expect(
      repository.upserts.last.searchTriage.metadata.factTime,
      '12:38',
    );
  });

  testWidgets('normaliza horários operacionais antes do autosave',
      (tester) async {
    final repository = _FakeReportRepository();
    final report = _fakeReport(
      id: 'operation-time-001',
      title: 'Relatório com horário fictício',
      updatedAt: DateTime.utc(2026, 10, 6, 12),
      lifecycle: ReportLifecycle.draft,
      lastEditedSection: 'operation',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(
          report: report,
          reportRepository: repository,
        ),
      ),
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Início'),
      '0900',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Término'),
      '1745',
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();

    expect(repository.upserts, isNotEmpty);
    expect(repository.upserts.last.operation.start, '09:00');
    expect(repository.upserts.last.operation.end, '17:45');
  });

  testWidgets('autosave persiste narrativa operacional estruturada',
      (tester) async {
    final repository = _FakeReportRepository();
    final report = _fakeReport(
      id: 'operational-draft-001',
      title: 'Rascunho operacional fictício',
      updatedAt: DateTime.utc(2026, 10, 5, 12),
      lifecycle: ReportLifecycle.draft,
      lastEditedSection: 'occurrenceNarrative',
      operationalContent: OperationalReportContent.empty,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(
          report: report,
          reportRepository: repository,
        ),
      ),
    );

    expect(find.text('Descrição da ocorrência'), findsWidgets);
    expect(find.text('Etapa 13 de 17'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Descrição da ocorrência'),
      'Narrativa operacional fictícia.',
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();

    expect(repository.upserts, isNotEmpty);
    expect(
      repository.upserts.last.operationalContent.occurrenceNarrative,
      'Narrativa operacional fictícia.',
    );
    expect(repository.upserts.last.lifecycle, ReportLifecycle.draft);
  });

  testWidgets('gerencia legenda ordem e remoção de anexos persistentes',
      (tester) async {
    final repository = _FakeReportRepository();
    final attachmentStorage = _FakeAttachmentStorage();
    final report = _fakeReport(
      id: 'attachments-draft-001',
      title: 'Rascunho com anexos fictícios',
      updatedAt: DateTime.utc(2026, 10, 5, 12),
      lifecycle: ReportLifecycle.draft,
      lastEditedSection: 'conclusionAndAttachments',
      attachmentItems: const <ReportAttachment>[
        ReportAttachment(
          id: 'att-a',
          localPath: '/managed/ficticio/a.jpg',
          originalName: 'a.jpg',
          caption: '',
          managedLocalFile: true,
        ),
        ReportAttachment(
          id: 'att-b',
          localPath: '/managed/ficticio/b.jpg',
          originalName: 'b.jpg',
          caption: '',
          managedLocalFile: true,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(
          report: report,
          reportRepository: repository,
          attachmentStorage: attachmentStorage,
        ),
      ),
    );

    expect(find.text('Etapa 17 de 17'), findsOneWidget);
    expect(find.text('a.jpg'), findsOneWidget);
    expect(find.text('b.jpg'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('attachment-caption-att-a')),
      'Legenda fictícia do anexo A',
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();

    expect(repository.upserts, isNotEmpty);
    expect(
      repository.upserts.last.attachmentItems.first.caption,
      'Legenda fictícia do anexo A',
    );

    final moveDown = find.byTooltip('Mover para baixo').first;
    await tester.ensureVisible(moveDown);
    await tester.tap(moveDown);
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();

    expect(
      repository.upserts.last.attachmentItems.map((item) => item.id).toList(),
      <String>['att-b', 'att-a'],
    );

    final remove = find.byTooltip('Remover anexo').first;
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pump();
    await tester.pump();

    expect(repository.upserts.last.attachmentItems, hasLength(1));
    expect(repository.upserts.last.attachmentItems.single.id, 'att-a');
    expect(attachmentStorage.deleted.single.id, 'att-b');
  });

  testWidgets('Back do Android aguarda o salvamento em andamento',
      (tester) async {
    final gate = Completer<void>();
    final repository = _ControlledReportRepository(gate: gate);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ReportFormPage(reportRepository: repository),
                ),
              ),
              child: const Text('Abrir formulário fictício'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir formulário fictício'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Título do relatório'),
      'Rascunho que deve sobreviver',
    );

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(repository.calls, 1);
    expect(find.byType(ReportFormPage), findsOneWidget);

    // A second Back must not start another save or pop before it completes.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(repository.calls, 1);
    expect(find.byType(ReportFormPage), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(ReportFormPage), findsNothing);
    expect(repository.saved, hasLength(1));
    expect(repository.saved.single.title, 'Rascunho que deve sobreviver');
  });

  testWidgets('falha de gravação impede saída e permite tentar novamente',
      (tester) async {
    final repository = _ControlledReportRepository(failFirst: true);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ReportFormPage(reportRepository: repository),
                ),
              ),
              child: const Text('Abrir formulário para falha'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir formulário para falha'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Título do relatório'),
      'Rascunho recuperável',
    );
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();

    expect(find.byType(ReportFormPage), findsOneWidget);
    expect(find.text('Não foi possível salvar as alterações.'), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-draft-save')), findsOneWidget);
    expect(repository.saved, isEmpty);

    await tester.tap(find.byKey(const ValueKey('retry-draft-save')));
    await tester.pump();
    expect(find.text('Salvo no dispositivo'), findsOneWidget);
    expect(repository.saved.single.title, 'Rascunho recuperável');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ReportFormPage), findsNothing);
  });

  testWidgets('duplo toque não exclui anexo errado durante gravação lenta',
      (tester) async {
    final gate = Completer<void>();
    final repository = _ControlledReportRepository(gate: gate);
    final storage = _FakeAttachmentStorage();
    final report = _fakeReport(
      id: 'annex-race-ficticio',
      title: 'Teste seguro de anexos',
      updatedAt: DateTime.utc(2026, 10, 14),
      lifecycle: ReportLifecycle.draft,
      lastEditedSection: 'conclusionAndAttachments',
      attachmentItems: const <ReportAttachment>[
        ReportAttachment(
          id: 'att-a',
          localPath: '/managed/ficticio/a.jpg',
          originalName: 'a.jpg',
          caption: '',
          managedLocalFile: true,
        ),
        ReportAttachment(
          id: 'att-b',
          localPath: '/managed/ficticio/b.jpg',
          originalName: 'b.jpg',
          caption: '',
          managedLocalFile: true,
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(
          report: report,
          reportRepository: repository,
          attachmentStorage: storage,
        ),
      ),
    );

    final firstRemove = tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip('Remover anexo').first,
        matching: find.byType(IconButton),
      ).first,
    );
    firstRemove.onPressed!();
    firstRemove.onPressed!();
    await tester.pump();

    expect(repository.calls, 1);
    expect(find.text('a.jpg'), findsNothing);
    expect(find.text('b.jpg'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.ancestor(
              of: find.byTooltip('Remover anexo'),
              matching: find.byType(IconButton),
            ).first,
          )
          .onPressed,
      isNull,
    );
    expect(storage.deleted, isEmpty);

    gate.complete();
    await tester.pump();
    await tester.pump();

    expect(repository.saved, hasLength(1));
    expect(repository.saved.single.attachmentItems.single.id, 'att-b');
    expect(storage.deleted.map((item) => item.id), ['att-a']);
    expect(find.text('b.jpg'), findsOneWidget);
  });

  testWidgets('APK de campo oculta sincronização experimental por padrão',
      (tester) async {
    final repository = _FakeReportRepository();
    await tester.pumpWidget(
      GrupoSucuaranaApp(reportRepository: repository),
    );
    repository.completeNext([
      _fakeReport(
        id: 'synced-disabled-ficticio',
        title: 'Pronto apenas local',
        updatedAt: DateTime.utc(2026, 10, 14),
      ),
    ]);
    await tester.pump();
    await tester.pump();

    expect(find.text('Pronto apenas local'), findsOneWidget);
    expect(find.byTooltip('Sincronizar'), findsNothing);
  });

  testWidgets('revisão explícita precede readyForReview',
      (tester) async {
    final repository = _FakeReportRepository();
    final report = _fakeReport(
      id: 'review-flow-001',
      title: 'Relatório para revisão fictício',
      updatedAt: DateTime.utc(2026, 10, 5, 12),
      lifecycle: ReportLifecycle.draft,
      lastEditedSection: 'conclusionAndAttachments',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(
          report: report,
          reportRepository: repository,
        ),
      ),
    );

    final reviewButton = find.text('Revisar relatório');
    await tester.ensureVisible(reviewButton);
    await tester.tap(reviewButton);
    await tester.pumpAndSettle();

    expect(find.text('Revisar relatório'), findsOneWidget);
    expect(
      repository.upserts.where(
        (item) => item.lifecycle == ReportLifecycle.readyForReview,
      ),
      isEmpty,
    );

    final confirm = find.byKey(const ValueKey('confirm-review'));
    await tester.dragUntilVisible(
      confirm,
      find.byKey(const ValueKey('report-review-list')),
      const Offset(0, -700),
    );
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(repository.upserts, isNotEmpty);
    expect(
      repository.upserts.last.lifecycle,
      ReportLifecycle.readyForReview,
    );
  });

  testWidgets('revisão permite voltar diretamente para uma seção',
      (tester) async {
    final repository = _FakeReportRepository();
    final report = _fakeReport(
      id: 'review-edit-001',
      title: 'Relatório para edição fictício',
      updatedAt: DateTime.utc(2026, 10, 5, 12),
      lifecycle: ReportLifecycle.draft,
      lastEditedSection: 'conclusionAndAttachments',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(
          report: report,
          reportRepository: repository,
        ),
      ),
    );

    final reviewButton = find.text('Revisar relatório');
    await tester.ensureVisible(reviewButton);
    await tester.tap(reviewButton);
    await tester.pumpAndSettle();

    final editOperation = find.byKey(const ValueKey('edit-operation'));
    await tester.dragUntilVisible(
      editOperation,
      find.byKey(const ValueKey('report-review-list')),
      const Offset(0, -500),
    );
    await tester.tap(editOperation);
    await tester.pumpAndSettle();

    expect(find.text('Operação'), findsOneWidget);
    expect(find.text('Etapa 14 de 17'), findsOneWidget);
    expect(
      repository.upserts.where(
        (item) => item.lifecycle == ReportLifecycle.readyForReview,
      ),
      isEmpty,
    );
  });

  testWidgets('campo condicional preserva conteúdo ao ocultar e reexibir',
      (tester) async {
    final repository = _FakeReportRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: ReportFormPage(reportRepository: repository),
      ),
    );

    for (var index = 0; index < 4; index++) {
      final next = find.text('Próximo');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pump();
    }

    expect(find.text('Transporte'), findsOneWidget);
    expect(find.text('Bicicleta - marca/modelo'), findsNothing);

    Finder bicycleSelector() => find.byWidgetPredicate(
          (widget) =>
              widget is DropdownButtonFormField<AnswerState> &&
              widget.decoration.labelText == 'Utilizou bicicleta?',
        );

    var selector =
        tester.widget<DropdownButtonFormField<AnswerState>>(bicycleSelector());
    selector.onChanged!(AnswerState.yes);
    await tester.pump();

    expect(find.text('Bicicleta - marca/modelo'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Bicicleta - marca/modelo'),
      'Modelo fictício',
    );
    await tester.pump();

    selector =
        tester.widget<DropdownButtonFormField<AnswerState>>(bicycleSelector());
    selector.onChanged!(AnswerState.no);
    await tester.pump();
    expect(find.text('Bicicleta - marca/modelo'), findsNothing);

    selector =
        tester.widget<DropdownButtonFormField<AnswerState>>(bicycleSelector());
    selector.onChanged!(AnswerState.yes);
    await tester.pump();

    final restored = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, 'Bicicleta - marca/modelo'),
    );
    expect(restored.controller?.text ?? restored.initialValue, 'Modelo fictício');
  });
}

class _FakeAttachmentStorage implements AttachmentStorage {
  final List<ReportAttachment> deleted = <ReportAttachment>[];

  @override
  Future<ReportAttachment> persistImage({
    required String reportId,
    required String originalName,
    required Uint8List bytes,
  }) async =>
      ReportAttachment(
        id: 'persisted-ficticio',
        localPath: '/managed/ficticio/persisted.jpg',
        originalName: originalName,
        caption: '',
        managedLocalFile: true,
      );

  @override
  Future<void> delete(ReportAttachment attachment) async {
    deleted.add(attachment);
  }

  final List<String> deletedReports = <String>[];

  @override
  Future<void> deleteReport(String reportId) async {
    deletedReports.add(reportId);
  }
}

class _ControlledReportRepository implements ReportRepository {
  _ControlledReportRepository({this.gate, this.failFirst = false});

  final Completer<void>? gate;
  final bool failFirst;
  final List<Report> saved = <Report>[];
  int calls = 0;

  @override
  Future<List<Report>> load() async => List<Report>.from(saved);

  @override
  Future<void> save(List<Report> reports) async {}

  @override
  Future<void> upsert(Report report) async {
    calls++;
    final pending = gate;
    if (calls == 1 && pending != null) await pending.future;
    if (calls == 1 && failFirst) {
      throw StateError('Falha de gravação fictícia');
    }
    saved.add(report);
  }

  @override
  Future<void> delete(String id) async {
    saved.removeWhere((report) => report.id == id);
  }
}

class _FakeReportRepository implements ReportRepository {
  final List<Completer<List<Report>>> _loads = <Completer<List<Report>>>[];
  final List<Report> upserts = <Report>[];

  @override
  Future<List<Report>> load() {
    final completer = Completer<List<Report>>();
    _loads.add(completer);
    return completer.future;
  }

  @override
  Future<void> save(List<Report> reports) async {}

  @override
  Future<void> upsert(Report report) async {
    upserts.add(report);
  }

  final List<String> deleted = <String>[];

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
  }

  void completeNext(List<Report> reports) {
    _pendingLoad.complete(reports);
  }

  void failNext(Object error) {
    _pendingLoad.completeError(error);
  }

  Completer<List<Report>> get _pendingLoad =>
      _loads.firstWhere((completer) => !completer.isCompleted);
}

Report _fakeReport({
  required String id,
  required String title,
  required DateTime updatedAt,
  ReportLifecycle lifecycle = ReportLifecycle.readyForReview,
  int lastEditedStep = 0,
  String? lastEditedSection,
  OperationalReportContent? operationalContent,
  List<ReportAttachment>? attachmentItems,
}) {
  return Report(
    id: id,
    identification: Identification(
      title: title,
      date: updatedAt,
      coordinator: 'Equipe de teste',
    ),
    missing: const MissingPerson(
      name: 'Pessoa fictícia',
      lastSeen: 'Local fictício',
      contact: 'Contato fictício',
    ),
    operation: const Operation(
      location: 'Cidade fictícia',
      start: '08:00',
      end: '12:00',
    ),
    operationalContent: operationalContent,
    physicalDescription: 'Descrição fictícia.',
    clothing: 'Vestimenta fictícia.',
    health: 'Sem dados reais.',
    procedures: 'Procedimentos de teste.',
    teams: const <String>['Equipe Alpha'],
    resources: const <String>['Recurso de teste'],
    conclusion: 'Conclusão fictícia.',
    attachments: const <String>[],
    attachmentItems: attachmentItems,
    createdAt: updatedAt.subtract(const Duration(hours: 1)),
    updatedAt: updatedAt,
    lifecycle: lifecycle,
    lastEditedStep: lastEditedStep,
    lastEditedSection: lastEditedSection,
    syncStatus: SyncStatus.pending,
  );
}
