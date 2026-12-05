import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../report_attachment.dart';
import 'report_pdf_plan.dart';
import 'report_pdf_fonts.dart';
import 'report_pdf_images.dart';
import 'report_pdf_text.dart';

typedef ReportAttachmentBytesLoader =
    Future<Uint8List?> Function(ReportAttachment attachment);

Future<Uint8List?> loadLocalReportAttachment(
  ReportAttachment attachment,
) async {
  if (attachment.localPath.trim().isEmpty) return null;

  try {
    final file = File(attachment.localPath);
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

// Colors sampled from the institutional model document.
const _olive = PdfColor.fromInt(0xFF4F6228);
const _brandGreen = PdfColor.fromInt(0xFF00A651);
const _brandOrange = PdfColor.fromInt(0xFFE36C09);
const _brandRed = PdfColor.fromInt(0xFFE00000);

const _bodySize = 11.0;
const _bodyStyle = pw.TextStyle(fontSize: _bodySize, lineSpacing: 4);
const _paragraphIndent = 36.0;
const _pageMargin = pw.EdgeInsets.fromLTRB(56, 30, 56, 34);

Future<Uint8List> buildInstitutionalReportPdf(
  ReportPdfPlan plan, {
  ReportAttachmentBytesLoader attachmentBytesLoader = loadLocalReportAttachment,
}) async {
  final attachmentBytes = <String, Uint8List?>{};
  for (final attachment in plan.attachments) {
    final raw = await attachmentBytesLoader(attachment);
    attachmentBytes[attachment.id] = raw == null || raw.isEmpty
        ? raw
        : await optimizePdfImage(raw);
  }

  final crest = await loadInstitutionalCrest();
  final document = pw.Document(theme: await loadOfflinePdfTheme());

  document.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(56, 56, 56, 48),
      build: (_) => _cover(plan, crest),
    ),
  );

  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: _pageMargin,
      maxPages: 100,
      header: (context) => _institutionalHeader(plan, crest),
      footer: (context) => _institutionalFooter(plan, context),
      build: (_) => <pw.Widget>[
        _sectionHeader('1. Informações Gerais'),
        ..._labelLines(plan.generalInformation),
        pw.SizedBox(height: 14),
        pw.NewPage(freeSpace: 100),
        _sectionHeader('2. Descrição da Ocorrência'),
        ..._narrativeBlocks(plan.occurrenceNarrative),
        pw.SizedBox(height: 4),
        ..._labelLines(plan.operationInformation),
        pw.SizedBox(height: 14),
        pw.NewPage(freeSpace: 100),
        _sectionHeader('3. Desenvolvimento do emprego da equipe'),
        ..._narrativeBlocks(plan.developmentNarrative),
        if (plan.teams.isNotEmpty) ...[
          pw.SizedBox(height: 4),
          ..._teams(plan.teams),
        ],
        pw.SizedBox(height: 14),
        pw.NewPage(freeSpace: 100),
        _sectionHeader('4. Recursos Utilizados'),
        ..._resources(plan.resources),
        pw.SizedBox(height: 14),
        pw.NewPage(freeSpace: 100),
        _sectionHeader('5. Conclusão'),
        ..._narrativeBlocks(plan.conclusion),
        pw.NewPage(),
        _sectionHeader('6. Anexo'),
        ...plan.triageGroups.expand(
          (group) => <pw.Widget>[
            // The heading and its first data row are kept together.
            // Do not force a page break before a group: use free space.
            ..._titledFields(group.title, group.fields),
            pw.SizedBox(height: 6),
          ],
        ),
        pw.SizedBox(height: 4),
        _annexCaption(
          1,
          'Formulário de buscas utilizado na triagem das informações.',
        ),
        if (plan.attachments.isNotEmpty) pw.NewPage(),
        // Each photograph keeps its caption on the same page; two usually
        // share a page, like in the institutional model.
        ...plan.attachments.asMap().entries.expand((entry) {
          final attachment = entry.value;
          final caption = attachment.caption.trim().isEmpty
              ? 'Registro fotográfico.'
              : attachment.caption.trim();
          final image = _attachmentContent(
            attachment,
            attachmentBytes[attachment.id],
          );
          final captionWidget = _annexCaption(entry.key + 2, caption);
          if (caption.length > _keepTogetherCharacters) {
            return <pw.Widget>[
              image,
              pw.SizedBox(height: 6),
              captionWidget,
              pw.SizedBox(height: 18),
            ];
          }
          return <pw.Widget>[
            pw.Inseparable(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [image, pw.SizedBox(height: 6), captionWidget],
              ),
            ),
            pw.SizedBox(height: 18),
          ];
        }),
        pw.SizedBox(height: 24),
        _signatureBlock(plan, crest),
      ],
    ),
  );

  // Add the contents page after laying out the body, so all section outlines
  // exist when the contents page is rendered. Insert it after the cover in the
  // physical PDF; page labels intentionally exclude the unnumbered cover.
  document.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: _pageMargin,
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          _institutionalHeader(plan, crest),
          pw.SizedBox(height: 18),
          _tableOfContents(context),
          pw.Spacer(),
          _institutionalFooter(plan, context),
        ],
      ),
    ),
    index: 1,
  );

  return document.save();
}

pw.Widget _cover(ReportPdfPlan plan, pw.ImageProvider crest) {
  final formLine = plan.formNumber == 'Não informado'
      ? null
      : 'Formulário de buscas - nº ${plan.formNumber}';
  final referenceLine = plan.externalReference == 'Não informado'
      ? null
      : 'Referência: ${plan.externalReference}';
  final oliveBold = pw.TextStyle(
    fontSize: 11,
    fontWeight: pw.FontWeight.bold,
    color: _olive,
  );

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.RichText(
        textAlign: pw.TextAlign.center,
        text: pw.TextSpan(
          children: [
            const pw.TextSpan(
              text: 'Nome: ',
              style: pw.TextStyle(fontSize: 11, color: _olive),
            ),
            pw.TextSpan(text: safePdfText(plan.coordinator), style: oliveBold),
          ],
        ),
      ),
      if (plan.coordinatorRole.isNotEmpty) ...[
        pw.SizedBox(height: 4),
        pw.Text(
          safePdfText(plan.coordinatorRole),
          textAlign: pw.TextAlign.center,
          style: oliveBold,
        ),
      ],
      pw.SizedBox(height: 30),
      pw.Text(
        safePdfText(plan.title),
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(
          fontSize: 14,
          lineSpacing: 6,
          fontWeight: pw.FontWeight.bold,
          color: _brandRed,
        ),
      ),
      if (referenceLine != null) ...[
        pw.SizedBox(height: 8),
        pw.Text(
          safePdfText(referenceLine),
          textAlign: pw.TextAlign.center,
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            color: _brandRed,
          ),
        ),
      ],
      pw.Spacer(),
      pw.Center(child: pw.Image(crest, width: 330, fit: pw.BoxFit.contain)),
      pw.Spacer(),
      pw.Text(
        'Relatório de ocorrência',
        textAlign: pw.TextAlign.center,
        style: const pw.TextStyle(fontSize: 10, color: _brandRed),
      ),
      if (formLine != null) ...[
        pw.SizedBox(height: 4),
        pw.Text(
          safePdfText(formLine),
          textAlign: pw.TextAlign.center,
          style: const pw.TextStyle(fontSize: 10, color: _brandRed),
        ),
      ],
      pw.SizedBox(height: 30),
      pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Image(crest, width: 46),
          pw.SizedBox(width: 14),
          pw.Column(
            children: [
              pw.Text(
                safePdfText(plan.branding.organization),
                style: oliveBold.copyWith(fontSize: 13),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                safePdfText(plan.location),
                style: oliveBold.copyWith(fontSize: 12),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                safePdfText(plan.monthYearLabel),
                style: oliveBold.copyWith(fontSize: 12),
              ),
            ],
          ),
          // Balances the crest so the text block stays centered.
          pw.SizedBox(width: 60),
        ],
      ),
    ],
  );
}

pw.Widget _tableOfContents(pw.Context context) {
  final sections = context.document.outline.outlines
      .where((outline) => outline.title != null && outline.anchor != null)
      .toList(growable: false);

  if (sections.isEmpty) {
    throw StateError('Nenhuma seção foi registrada para o sumário.');
  }

  final entryStyle = pw.TextStyle(
    fontSize: _bodySize,
    fontWeight: pw.FontWeight.bold,
    fontStyle: pw.FontStyle.italic,
  );

  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
    children: [
      pw.Center(
        child: pw.Text(
          'Sumário',
          style: pw.TextStyle(
            fontSize: 12,
            fontWeight: pw.FontWeight.bold,
            decoration: pw.TextDecoration.underline,
          ),
        ),
      ),
      pw.SizedBox(height: 22),
      ...sections.map((section) {
        final physicalPage = int.tryParse(section.page ?? '');
        if (physicalPage == null || physicalPage < 3) {
          throw StateError('Página inválida na seção do sumário.');
        }

        return pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 10),
          child: pw.Link(
            destination: section.anchor!,
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(safePdfText(section.title!), style: entryStyle),
                pw.SizedBox(width: 3),
                // Dot leader, as in the institutional model.
                pw.Expanded(
                  child: pw.Container(
                    margin: const pw.EdgeInsets.only(bottom: 3),
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(
                        bottom: pw.BorderSide(
                          width: 1,
                          style: pw.BorderStyle.dotted,
                        ),
                      ),
                    ),
                  ),
                ),
                pw.SizedBox(width: 3),
                // The cover is unnumbered, so page 3 in the PDF is page 2.
                pw.Text('${physicalPage - 1}', style: entryStyle),
              ],
            ),
          ),
        );
      }),
    ],
  );
}

pw.Widget _institutionalHeader(ReportPdfPlan plan, pw.ImageProvider crest) =>
    pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 18),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Image(crest, width: 44),
          pw.SizedBox(width: 12),
          pw.Column(
            children: [
              pw.Text(
                safePdfText(plan.branding.organization),
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  fontStyle: pw.FontStyle.italic,
                  color: _brandGreen,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                safePdfText('“${plan.branding.tagline}”'),
                style: pw.TextStyle(
                  fontSize: 7,
                  fontWeight: pw.FontWeight.bold,
                  fontStyle: pw.FontStyle.italic,
                  color: _brandOrange,
                ),
              ),
              pw.SizedBox(height: 3),
              pw.Text(
                safePdfText(plan.branding.registrationLine),
                style: pw.TextStyle(
                  fontSize: 7,
                  fontWeight: pw.FontWeight.bold,
                  fontStyle: pw.FontStyle.italic,
                ),
              ),
            ],
          ),
          pw.SizedBox(width: 30),
        ],
      ),
    );

pw.Widget _institutionalFooter(ReportPdfPlan plan, pw.Context context) {
  final page = context.pageNumber > 1
      ? context.pageNumber - 1
      : context.pageNumber;

  return pw.Padding(
    padding: const pw.EdgeInsets.only(top: 10),
    child: pw.Stack(
      alignment: pw.Alignment.center,
      children: [
        // Full-width box so the page number sits at the right margin.
        pw.SizedBox(width: double.infinity, height: 18),
        pw.Text(
          safePdfText(
            'E-MAIL: ${plan.branding.email}\n'
            'SITE: ${plan.branding.siteLine}',
          ),
          textAlign: pw.TextAlign.center,
          style: const pw.TextStyle(fontSize: 7, color: PdfColors.grey500),
        ),
        pw.Positioned(
          right: 0,
          child: pw.Text(
            '$page',
            style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
          ),
        ),
      ],
    ),
  );
}

pw.Widget _sectionHeader(String title) => pw.Header(
  level: 0,
  text: safePdfText(title),
  margin: const pw.EdgeInsets.only(bottom: 10),
  padding: pw.EdgeInsets.zero,
  decoration: const pw.BoxDecoration(),
  textStyle: pw.TextStyle(fontSize: _bodySize, fontWeight: pw.FontWeight.bold),
);

pw.Widget _subsectionTitle(String title) => pw.Container(
  width: double.infinity,
  padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 7),
  color: PdfColors.grey300,
  child: pw.Text(
    safePdfText(title),
    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold),
  ),
);

pw.Widget _fieldsTable(List<ReportPdfField> fields) => pw.Table(
  border: pw.TableBorder.all(color: PdfColors.grey500, width: 0.5),
  columnWidths: const <int, pw.TableColumnWidth>{
    0: pw.FixedColumnWidth(135),
    1: pw.FlexColumnWidth(),
  },
  children: fields
      .map(
        (field) => pw.TableRow(
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.all(4),
              color: PdfColors.grey200,
              child: pw.Text(
                safePdfText(field.label),
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.all(4),
              child: pw.Text(
                safePdfText(field.value),
                style: const pw.TextStyle(fontSize: 8.5),
              ),
            ),
          ],
        ),
      )
      .toList(growable: false),
);

// "Nome: valor" lines, bold label, as in the institutional model. Short
// groups stay on one page; long ones may flow line by line.
List<pw.Widget> _labelLines(List<ReportPdfField> fields) {
  final lines = _labelLineWidgets(fields);
  final characters = fields.fold<int>(
    0,
    (sum, field) => sum + field.label.length + field.value.length,
  );
  if (fields.length <= 8 && characters <= 600) {
    return <pw.Widget>[
      pw.Inseparable(
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: lines,
        ),
      ),
    ];
  }
  return lines;
}

List<pw.Widget> _labelLineWidgets(List<ReportPdfField> fields) => fields
    .expand(
      (field) => <pw.Widget>[
        pw.RichText(
          overflow: pw.TextOverflow.span,
          text: pw.TextSpan(
            style: _bodyStyle,
            children: [
              pw.TextSpan(
                text: safePdfText('${field.label}: '),
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.TextSpan(text: safePdfText(field.value)),
            ],
          ),
        ),
        pw.SizedBox(height: 5),
      ],
    )
    .toList(growable: false);

// One flowing, justified text per paragraph with a first-line indent. Lines
// wrap naturally; a long paragraph continues on the next page.
List<pw.Widget> _narrativeBlocks(String value) => pdfNarrativeParagraphs(value)
    .expand(
      (paragraph) => <pw.Widget>[
        pw.RichText(
          textAlign: pw.TextAlign.justify,
          // Lets a paragraph longer than the free space continue on the next
          // page instead of failing ("Widget won't fit") or jumping whole.
          overflow: pw.TextOverflow.span,
          text: pw.TextSpan(
            style: _bodyStyle,
            children: [
              pw.WidgetSpan(child: pw.SizedBox(width: _paragraphIndent)),
              pw.TextSpan(text: safePdfText(paragraph)),
            ],
          ),
        ),
        pw.SizedBox(height: 7),
      ],
    )
    .toList(growable: false);

pw.Widget _bulleted(pw.Widget child) => pw.Row(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    pw.Padding(
      padding: const pw.EdgeInsets.only(left: 18, right: 10, top: 1),
      child: pw.Text('►', style: const pw.TextStyle(fontSize: 9)),
    ),
    pw.Expanded(child: child),
  ],
);

// Above this size a block is allowed to flow across pages instead of being
// kept together (an inseparable block taller than a page cannot be laid out).
const _keepTogetherCharacters = 600;

List<pw.Widget> _teams(List<ReportPdfTeam> teams) => teams
    .expand((team) {
      final title = _bulleted(
        pw.Text(
          safePdfText(
            team.members.isEmpty
                ? '${team.name}:'
                : '${team.name} (${team.members.length} '
                      '${team.members.length == 1 ? 'voluntário' : 'voluntários'}):',
          ),
          style: _bodyStyle.copyWith(fontWeight: pw.FontWeight.bold),
        ),
      );
      final membersText = team.members.isEmpty
          ? 'Não informado.'
          : '${team.members.join(', ')}.';
      final members = pw.Text(
        safePdfText(membersText),
        style: _bodyStyle,
        overflow: pw.TextOverflow.span,
      );

      if (membersText.length <= _keepTogetherCharacters) {
        return <pw.Widget>[
          pw.Inseparable(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [title, pw.SizedBox(height: 3), members],
            ),
          ),
          pw.SizedBox(height: 10),
        ];
      }
      return <pw.Widget>[
        title,
        pw.SizedBox(height: 3),
        members,
        pw.SizedBox(height: 10),
      ];
    })
    .toList(growable: false);

List<pw.Widget> _resources(List<ReportPdfResource> resources) {
  if (resources.isEmpty) {
    return <pw.Widget>[pw.Text('Não informado.', style: _bodyStyle)];
  }

  return resources
      .map((resource) {
        final description = resource.description == 'Não informado'
            ? ''
            : resource.description;
        final purpose = resource.purpose == 'Não informado'
            ? ''
            : resource.purpose;
        final text = purpose.isEmpty
            ? description
            : description.isEmpty
            ? purpose
            : '$description ($purpose)';

        return pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 6),
          child: _bulleted(
            pw.Text(
              safePdfText('${text.isEmpty ? 'Não informado' : text};'),
              style: _bodyStyle,
            ),
          ),
        );
      })
      .toList(growable: false);
}

// A bare heading at the end of a page can separate from its table when
// MultiPage splits a Column. Keep the heading with exactly the first row while
// leaving the remaining rows free to flow onto later pages.
List<pw.Widget> _titledFields(String title, List<ReportPdfField> fields) {
  if (fields.isEmpty) return <pw.Widget>[_subsectionTitle(title)];

  return <pw.Widget>[
    pw.Inseparable(
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          _subsectionTitle(title),
          _fieldsTable(<ReportPdfField>[fields.first]),
        ],
      ),
    ),
    if (fields.length > 1) _fieldsTable(fields.skip(1).toList(growable: false)),
  ];
}

pw.Widget _annexCaption(int number, String title) {
  final text = title.trim();
  final ending = text.endsWith('.') ? '' : '.';
  return pw.Text(
    safePdfText('Anexo ${number.toString().padLeft(2, '0')} – $text$ending'),
    textAlign: pw.TextAlign.center,
    overflow: pw.TextOverflow.span,
    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
  );
}

pw.Widget _attachmentContent(ReportAttachment attachment, Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) {
    return pw.Container(
      height: 220,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.grey400),
      ),
      child: pw.Column(
        mainAxisAlignment: pw.MainAxisAlignment.center,
        children: [
          pw.Text(
            safePdfText(attachment.originalName),
            style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            'Arquivo de imagem indisponível neste dispositivo.',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
        ],
      ),
    );
  }

  return pw.Container(
    // Two photographs with captions fit on one A4 page.
    height: 300,
    alignment: pw.Alignment.center,
    child: pw.Image(pw.MemoryImage(bytes), fit: pw.BoxFit.contain),
  );
}

pw.Widget _signatureBlock(ReportPdfPlan plan, pw.ImageProvider crest) =>
    pw.Inseparable(
      child: pw.Column(
        children: [
          pw.SizedBox(height: 46),
          pw.Container(width: 230, height: 0.7, color: PdfColors.black),
          pw.SizedBox(height: 6),
          if (plan.coordinator != 'Não informado')
            pw.Text(
              safePdfText(plan.coordinator),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
          if (plan.coordinatorRole.isNotEmpty) ...[
            pw.SizedBox(height: 3),
            pw.Text(
              safePdfText(plan.coordinatorRole),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
            ),
          ],
          pw.SizedBox(height: 14),
          pw.Image(crest, width: 40),
        ],
      ),
    );
