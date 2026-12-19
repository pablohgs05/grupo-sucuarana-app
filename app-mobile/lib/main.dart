import 'dart:async';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'attachment_storage.dart';
import 'demo_report.dart';
import 'report_form_page.dart';
import 'report_model.dart';
import 'report_pdf.dart';
import 'report_pdf_preview_page.dart';
import 'report_store.dart';
import 'security/app_lock.dart';
import 'security/local_vault.dart';
import 'report_sync.dart';

export 'report_form_page.dart';

// The demonstration backend still exposes report endpoints without
// authentication. Sync must never appear in production or field-test APKs.
// Fake-data integration runs can explicitly opt in to a debug build.
const bool _developmentSyncEnabled =
    !kReleaseMode && bool.fromEnvironment('ENABLE_EXPERIMENTAL_SYNC');

void main() => runApp(const GrupoSucuaranaApp());

final _deviceAuthenticator = LocalDeviceAuthenticator();

class GrupoSucuaranaApp extends StatelessWidget {
  const GrupoSucuaranaApp({
    super.key,
    this.reportRepository,
    this.attachmentStorage,
    this.deviceAuthenticator,
  });

  final ReportRepository? reportRepository;
  final AttachmentStorage? attachmentStorage;

  /// Locks the app behind the phone's PIN/fingerprint. On by default on
  /// Android; off elsewhere (tests, desktop) unless one is given.
  final DeviceAuthenticator? deviceAuthenticator;

  @override
  Widget build(BuildContext context) {
    final authenticator = deviceAuthenticator ??
        (!kIsWeb && Platform.isAndroid ? _deviceAuthenticator : null);
    final app = _buildApp();
    if (authenticator == null) return app;
    return AppLockGate(authenticator: authenticator, child: app);
  }

  Widget _buildApp() => MaterialApp(
    title: 'Suçuarana Relatórios',
    builder: (context, child) =>
        AppLockOverlay(child: child ?? const SizedBox.shrink()),
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.green),
      useMaterial3: true,
    ),
    home: HomePage(
      reportRepository: reportRepository,
      attachmentStorage: attachmentStorage,
    ),
  );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.reportRepository, this.attachmentStorage});

  final ReportRepository? reportRepository;
  final AttachmentStorage? attachmentStorage;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final ReportRepository _store;
  late final AttachmentStorage _attachments;
  final _syncService = ReportSync();
  bool _syncing = false;
  bool _deleting = false;
  List<Report> _reports = [];
  bool _loading = true;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _store = widget.reportRepository ?? ReportStore();
    _attachments = widget.attachmentStorage ?? LocalAttachmentStorage();
    // PDFs left in the cache by an earlier share hold personal data.
    if (widget.reportRepository == null) {
      clearSharedReportPdfs(olderThan: sharedPdfGracePeriod);
    }
    _reload();
    // Photos saved before encryption existed get encrypted (and lose their
    // metadata) in the background.
    final attachments = _attachments;
    if (widget.attachmentStorage == null &&
        attachments is LocalAttachmentStorage) {
      attachments.encryptExistingFiles().catchError((Object _) => 0);
    }
  }

  Future<void> _reload() async {
    try {
      final reports = await _store.load();
      final sortedReports = [...reports]
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

      if (!mounted) return;
      setState(() {
        _reports = sortedReports;
        _loading = false;
        _loadError = null;
      });
      final store = _store;
      if (store is ReportStore && store.lastLoadDamagedCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${store.lastLoadDamagedCount} relatório(s) não puderam ser '
              'lidos e foram mantidos sem alteração.',
            ),
          ),
        );
      }
    } on VaultKeyUnavailable {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'A chave que protege os relatórios deste aparelho não '
            'foi encontrada. Não desinstale nem limpe os dados do app: '
            'procure quem cuida do aplicativo.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Não foi possível carregar os relatórios salvos.';
      });
    }
  }

  void _retryLoad() {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    _reload();
  }

  Future<void> _edit([Report? report]) async {
    if (_syncing) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            ReportFormPage(report: report, reportRepository: _store),
      ),
    );
    if (mounted) await _reload();
  }

  Future<void> _delete(Report report) async {
    if (_syncing || _deleting) return;
    _deleting = true;
    try {
      await _confirmAndDelete(report);
    } finally {
      _deleting = false;
    }
  }

  Future<void> _confirmAndDelete(Report report) async {
    final title = report.title.isEmpty ? 'Relatório sem título' : report.title;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Apagar relatório?'),
        content: Text(
          '"$title" e as fotos guardadas nele serão apagados deste aparelho. '
          'Não dá para desfazer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey('confirm-delete-report'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await _store.delete(report.id);
    } catch (_) {
      if (mounted) _message('Não foi possível apagar o relatório.');
      return;
    }
    try {
      await _attachments.deleteReport(report.id);
    } catch (_) {
      // The report is gone; leftover files stay in private app storage.
    }
    // Also drop this report's shared PDF copy; never blocks the UI.
    unawaited(clearSharedReportPdfs(onlyFilename: reportPdfFilename(report)));
    if (!mounted) return;
    _message('Relatório apagado.');
    await _reload();
  }

  Future<void> _preview(Report report) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => ReportPdfPreviewPage(report: report)),
    );
  }

  Future<void> _previewDemo() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReportPdfPreviewPage(
          report: buildDemoReport(),
          bytesBuilder: buildDemoReportPdfBytes,
        ),
      ),
    );
  }

  Future<void> _sync() async {
    if (!_developmentSyncEnabled || _syncing) return;
    setState(() => _syncing = true);
    try {
      // Re-read persisted state before uploading to avoid stale home snapshots.
      final pending = reportsEligibleForSync(await _store.load());
      var synced = 0;
      for (final report in pending) {
        try {
          await _syncService.send(report);
          final updated = report.copyWith(syncStatus: SyncStatus.synced);
          // Persist each successful upload without replacing the whole database.
          await _store.upsert(updated);
          final index = _reports.indexWhere((item) => item.id == report.id);
          if (index >= 0 && mounted) {
            setState(() {
              _reports = [..._reports]..[index] = updated;
            });
          }
          synced++;
        } on DioException catch (error) {
          if (mounted) {
            _message(
              'Não foi possível sincronizar. API indisponível '
              '(${error.response?.statusCode ?? 'sem conexão'}).',
            );
          }
          break;
        } catch (_) {
          if (mounted) _message('Não foi possível sincronizar este relatório.');
          break;
        }
      }
      if (mounted && synced > 0) {
        _message('$synced relatório(s) sincronizado(s) com a API.');
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Suçuarana Relatórios'),
      actions: [
        IconButton(
          onPressed: _previewDemo,
          tooltip: 'Relatório de exemplo',
          icon: const Icon(Icons.menu_book_outlined),
        ),
        if (_developmentSyncEnabled && _reports.any(isReportSyncEligible))
          IconButton(
            onPressed: _syncing ? null : _sync,
            tooltip: _syncing ? 'Sincronizando' : 'Sincronizar',
            icon: const Icon(Icons.cloud_upload_outlined),
          ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _syncing ? null : _edit,
      icon: const Icon(Icons.add),
      label: const Text('Novo relatório'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _loadError != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.error_outline, size: 56),
                  const SizedBox(height: 12),
                  Text(_loadError!, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: _retryLoad,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              ),
            ),
          )
        : _reports.isEmpty
        ? _EmptyState(onCreate: _edit, onDemo: _previewDemo)
        : ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Text(
                'Relatórios de operação',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                '${_reports.length} relatório(s) salvo(s) '
                'no dispositivo',
              ),
              const SizedBox(height: 12),
              _HomeSummary(reports: _reports),
              const SizedBox(height: 12),
              ..._reports.map(
                (report) => Card(
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    onTap: _syncing ? null : () => _edit(report),
                    leading: CircleAvatar(
                      child: Icon(
                        report.syncStatus == SyncStatus.synced
                            ? Icons.cloud_done
                            : Icons.cloud_off,
                      ),
                    ),
                    title: Text(
                      report.title.isEmpty
                          ? 'Relatório sem título'
                          : report.title,
                    ),
                    subtitle: Text(_reportSubtitle(report)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (report.lifecycle != ReportLifecycle.draft)
                          IconButton(
                            key: ValueKey('preview-report-${report.id}'),
                            onPressed: () => _preview(report),
                            tooltip: 'Visualizar PDF',
                            icon: const Icon(Icons.picture_as_pdf_outlined),
                          ),
                        IconButton(
                          key: ValueKey('delete-report-${report.id}'),
                          onPressed: _syncing ? null : () => _delete(report),
                          tooltip: 'Apagar relatório',
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
  );

  String _reportSubtitle(Report report) {
    final lifecycle = report.lifecycle == ReportLifecycle.draft
        ? 'Rascunho • '
        : '';
    final location = report.location.isEmpty
        ? 'Local não informado'
        : report.location;
    return '$lifecycle$location • ${_date(report.updatedAt)}';
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class _HomeSummary extends StatelessWidget {
  const _HomeSummary({required this.reports});

  final List<Report> reports;

  @override
  Widget build(BuildContext context) {
    final drafts = reports
        .where((report) => report.lifecycle == ReportLifecycle.draft)
        .length;
    final ready = reports
        .where((report) => report.lifecycle == ReportLifecycle.readyForReview)
        .length;
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.folder_copy_outlined,
                  color: colors.onPrimaryContainer,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Seu trabalho neste dispositivo',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '$drafts rascunho(s) • $ready pronto(s) para revisão',
              style: TextStyle(color: colors.onPrimaryContainer),
            ),
            const SizedBox(height: 4),
            Text(
              'Os relatórios ficam salvos aqui, mesmo sem internet.',
              style: TextStyle(color: colors.onPrimaryContainer),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onCreate, required this.onDemo});

  final VoidCallback onCreate;
  final VoidCallback onDemo;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.assignment_outlined, size: 72),
          const SizedBox(height: 16),
          Text(
            'Nenhum relatório ainda',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Crie um relatório. Ele ficará salvo offline neste dispositivo.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add),
            label: const Text('Criar relatório'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onDemo,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Ver relatório de exemplo'),
          ),
        ],
      ),
    ),
  );
}

String _date(DateTime date) =>
    '${date.day.toString().padLeft(2, '0')}/'
    '${date.month.toString().padLeft(2, '0')}/'
    '${date.year}';
