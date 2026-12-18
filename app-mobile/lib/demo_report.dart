import 'dart:convert';
import 'dart:typed_data';

import 'operational_report.dart';
import 'report_attachment.dart';
import 'report_model.dart';
import 'report_pdf.dart';
import 'search_triage.dart';

/// A read-only demonstration. Never inserted into the report repository.
Report buildDemoReport() => Report(
      id: 'demonstracao-ficticia',
      identification: Identification(
        title: 'DEMONSTRAÇÃO — Relatório de treinamento fictício',
        date: DateTime.utc(2026, 1, 15),
        coordinator: 'Responsável fictício',
        coordinatorRole: 'Coordenação de treinamento',
      ),
      searchTriage: SearchTriage.empty.copyWith(
        metadata: const TriageMetadata(
          formNumber: 'EXEMPLO-001',
          factDate: '15/01/2026',
          factTime: '08:00',
          noticeDate: '15/01/2026',
          noticeTime: '08:30',
        ),
        person: const PersonIdentification(
          name: 'Pessoa fictícia',
          nickname: '',
          address: 'Endereço simulado',
          contacts: <String>[],
          additionalAddresses: <String>[],
          referenceContact: 'Contato simulado',
        ),
        previousActions: const PreviousActions(
          description: 'Treinamento com cenário totalmente fictício.',
        ),
      ),
      operation: const Operation(
        location: 'Área de treinamento simulada',
        start: '09:00',
        end: '13:00',
      ),
      operationalContent: const OperationalReportContent(
        generalInformation: OperationalGeneralInformation(
          externalReference: 'DEMONSTRAÇÃO — SEM VALIDADE OPERACIONAL',
          documentRg: '',
          documentCpf: '',
          phone: '',
          contactMadeBy: 'Contato simulado',
        ),
        occurrenceNarrative:
            'Este documento apresenta um exercício fictício de preenchimento '
            'e emissão de relatório. Não representa uma ocorrência real.',
        developmentNarrative:
            'A equipe simulada registrou a preparação, a execução do exercício '
            'e a revisão das informações. O exemplo demonstra como a narrativa '
            'e os anexos são apresentados no PDF institucional.',
        teams: <OperationalTeam>[
          OperationalTeam(
            name: 'Equipe de treinamento',
            members: <String>['Integrante A (fictício)', 'Integrante B (fictício)'],
          ),
        ],
        resources: <OperationalResource>[
          OperationalResource(
            description: 'Material de treinamento',
            purpose: 'Demonstração do preenchimento dos recursos',
          ),
        ],
        conclusion: 'Exercício encerrado. Documento fictício, sem validade '
            'operacional e não vinculado a uma ocorrência real.',
      ),
      attachmentItems: const <ReportAttachment>[
        ReportAttachment(
          id: 'demo-illustration',
          localPath: 'demo-illustration.png',
          originalName: 'demo-illustration.png',
          caption: 'Imagem geométrica ilustrativa, não é foto de campo.',
          managedLocalFile: false,
        ),
      ],
      createdAt: DateTime.utc(2026, 1, 15, 8),
      updatedAt: DateTime.utc(2026, 1, 15, 13),
      lifecycle: ReportLifecycle.finalized,
      lastEditedStep: 16,
      lastEditedSection: 'conclusionAndAttachments',
      syncStatus: SyncStatus.pending,
    );

Future<Uint8List> buildDemoReportPdfBytes(Report report) => buildReportPdfBytes(
      report,
      attachmentBytesLoader: (attachment) async =>
          attachment.id == 'demo-illustration'
              ? base64Decode(_illustrationPng)
              : null,
    );

// Synthetic geometric test image; no real people, places or operations.
const _illustrationPng =
    'iVBORw0KGgoAAAANSUhEUgAAAFAAAAAyCAIAAABET8urAAABz0lEQVR42t3aL1LDQBTH8Q3zFAYVu7kBAl2D4RDBcIKaXiOYngDTS2BiqhHcYDUqpjaIDSH/u919+/btRnSgw3T4zPc3mSaTTFalOpyK91eR/HE8i/0ua9u2fydZ9vHc/5jJqhRCqMMpWXOv3e/+wUNzOuxBWK0dgSfs6M3jsNNJL5pjZS+F3QJHzN6kXgF/P30KIR6ef/SvTZ0zxz6+3Xf/+cele+frZf5nsP0pTZ1rs37lye6pQ+3aAVc/TiN5sm+imoIX2RzM8w1jglkt3CKsJZhDaruw9uCAqV3CuoKJT2YoVFcw2cIdN4wM9rpwxLDIYB+pccPigxFT+wjrC+x4MvNK9QW2XrinDROBb1o4QVgisElqmrB04I3UlGGpwZPUQaj6uCP+6t/UeVEU3V0kpYi1pIUnYZVSQS4zgZ6qq4a6kQKU2vmA6a+ugThs8KtrCBI24I0UCBg2SGpgQiW7kQKhNhxq4cAkLNnCgVVYgtTAMKzX1MCcin4yA24b9r1wYB4WfeEQRVjE1BBRWJTUECnV+mS2+oyHEKtP/rA9TJ65WgEbPA7D3LzGnoGjpRqyx+DYNmyx8D9wEmFNUmeyKhMLu506k1KmrZ2YfwG5146czOJfBwAAAABJRU5ErkJggg==';
