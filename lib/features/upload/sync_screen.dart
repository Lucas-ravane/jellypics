// lib/features/upload/sync_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:dio/dio.dart';
import '../../core/api/jellyfin_providers.dart';
import '../../core/l10n/app_strings.dart';
import 'sync_service.dart';
import 'upload_service.dart';

const _kDiscordInvite = 'https://discord.gg/qNjScArZb';

class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  DateTime? _selectedDate;
  String? _targetPath;  // dossier de destination choisi via le picker
  bool _started = false;

  @override
  void initState() {
    super.initState();
    // Date par défaut : 30 jours en arrière
    _selectedDate = DateTime.now().subtract(const Duration(days: 30));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate ?? DateTime.now().subtract(const Duration(days: 30)),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      helpText: ref.read(stringsProvider).pickDateHelpText,
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  Future<void> _startSync() async {
    if (_selectedDate == null) return;
    setState(() => _started = true);
    ref.read(syncProvider.notifier).reset();
    await ref.read(syncProvider.notifier).syncSince(_selectedDate!);
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncProvider);
    final upload = ref.watch(uploadProvider);
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            backgroundColor: colors.surface,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: sync.isRunning ? null : () => Navigator.pop(context),
            ),
            title: Text(s.synchronization,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: !_started
                  ? _SetupView(
                      selectedDate: _selectedDate,
                      onPickDate: _pickDate,
                      onStart: _startSync,
                      colors: colors,
                      targetPath: _targetPath,
                      onPickFolder: () async {
                        final api = ref.read(jellyfinApiServiceProvider);
                        final path = await showModalBottomSheet<String>(
                          context: context,
                          isScrollControlled: true,
                          builder: (ctx) => _SyncFolderPicker(api: api),
                        );
                        if (path != null && mounted) setState(() => _targetPath = path);
                      },
                    )
                  : sync.isComplete && sync.nothingToSync
                  ? _NothingToSyncView(
                      onClose: () => Navigator.pop(context),
                      onRetry: () => setState(() { _started = false; }),
                      colors: colors,
                    )
                  : sync.isComplete
                  ? _ResultView(sync: sync, upload: upload, colors: colors, s: s,
                      onClose: () => Navigator.pop(context),
                      onRetry: () => setState(() => _started = false))
                      : _ProgressView(sync: sync, upload: upload, colors: colors, s: s),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Vue setup (choix de date)
// ---------------------------------------------------------------------------

class _SetupView extends ConsumerWidget {
  final DateTime? selectedDate;
  final VoidCallback onPickDate;
  final VoidCallback onStart;
  final ColorScheme colors;
  final String? targetPath;
  final VoidCallback onPickFolder;
  const _SetupView({required this.selectedDate, required this.onPickDate,
      required this.onStart, required this.colors,
      this.targetPath, required this.onPickFolder});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.primaryContainer.withOpacity(0.4),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(children: [
          Icon(Icons.sync_rounded, color: colors.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(
            s.syncExplanation,
            style: TextStyle(fontSize: 13, color: colors.onSurface.withOpacity(0.7)),
          )),
        ]),
      ),
      const SizedBox(height: 28),
      Text(s.importFrom,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
              color: colors.onSurface.withOpacity(0.6))),
      const SizedBox(height: 8),
      InkWell(
        onTap: onPickDate,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: colors.outline.withOpacity(0.5)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            Icon(Icons.calendar_today_outlined, color: colors.primary, size: 20),
            const SizedBox(width: 12),
            Text(
              selectedDate != null
                  ? '${selectedDate!.day.toString().padLeft(2, '0')}/'
                    '${selectedDate!.month.toString().padLeft(2, '0')}/'
                    '${selectedDate!.year}'
                  : s.pickDate,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500,
                  color: selectedDate != null ? colors.onSurface : colors.onSurface.withOpacity(0.4)),
            ),
            const Spacer(),
            Icon(Icons.edit_outlined, size: 16, color: colors.onSurface.withOpacity(0.4)),
          ]),
        ),
      ),
      const SizedBox(height: 20),
      Text(s.destinationFolder,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
              color: colors.onSurface.withOpacity(0.6))),
      const SizedBox(height: 8),
      InkWell(
        onTap: onPickFolder,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: colors.outline.withOpacity(0.5)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(children: [
            Icon(Icons.folder_outlined,
                color: targetPath != null ? colors.primary : colors.onSurface.withOpacity(0.4),
                size: 20),
            const SizedBox(width: 12),
            Expanded(child: Text(
              targetPath ?? s.defaultFolderHint,
              style: TextStyle(fontSize: 13,
                  color: targetPath != null
                      ? colors.onSurface
                      : colors.onSurface.withOpacity(0.45)),
              maxLines: 2, overflow: TextOverflow.ellipsis,
            )),
            const SizedBox(width: 8),
            Icon(Icons.edit_outlined, size: 16, color: colors.onSurface.withOpacity(0.4)),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Text(
        s.syncFoldersHint,
        style: TextStyle(fontSize: 12, color: colors.onSurface.withOpacity(0.45)),
      ),
      const SizedBox(height: 28),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: selectedDate != null ? onStart : null,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: Text(s.startSync),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Vue progression
// ---------------------------------------------------------------------------

class _ProgressView extends ConsumerWidget {
  final SyncState sync;
  final UploadState upload;
  final ColorScheme colors;
  final S s;
  const _ProgressView({required this.sync, required this.upload,
      required this.colors, required this.s});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Lit la progression fine depuis uploadProvider (mise à jour à chaque chunk)
    final uploadState = ref.watch(uploadProvider);
    final doneCount = uploadState.tasks.where((t) => t.isDone || t.isError).length;
    final total = uploadState.total > 0 ? uploadState.total : sync.total;
    final currentTask = uploadState.tasks.firstWhere(
      (t) => !t.isDone && !t.isError,
      orElse: () => uploadState.tasks.isNotEmpty ? uploadState.tasks.last : UploadTask(assetId: '', fileName: ''),
    );
    // Progression = (fichiers terminés + progression du fichier courant) / total
    final progress = total == 0 ? 0.0
        : (doneCount + currentTask.progress) / total;
    final pct = (progress * 100).toInt().clamp(0, 100);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(
          total == 0 ? s.uploadPreparing : s.uploading(doneCount, total),
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500,
              color: colors.onSurface),
        ),
        Text('$pct%',
            style: TextStyle(fontSize: 13, color: colors.onSurface.withOpacity(0.5))),
      ]),
      const SizedBox(height: 8),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: total > 0 ? progress : null,
          minHeight: 6,
          backgroundColor: colors.surfaceContainerHighest,
        ),
      ),
      const SizedBox(height: 6),
      Row(children: [
        Icon(Icons.info_outline, size: 12,
            color: colors.onSurface.withValues(alpha: 0.38)),
        const SizedBox(width: 4),
        Expanded(child: Text(
          s.largeFilesWarning,
          style: TextStyle(fontSize: 11,
              color: colors.onSurface.withValues(alpha: 0.38)),
        )),
      ]),
      const SizedBox(height: 14),
      ...upload.tasks.map((task) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 24, height: 24,
            child: task.isDone
                ? Icon(Icons.check_circle_rounded, color: colors.primary, size: 18)
                : task.isError
                    ? Icon(Icons.error_outline_rounded, color: colors.error, size: 18)
                    : SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(
                            value: task.progress > 0 ? task.progress : null,
                            strokeWidth: 2)),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(task.fileName, maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12,
                  color: task.isError ? colors.error : colors.onSurface))),
        ]),
      )),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Vue résultat
// ---------------------------------------------------------------------------

class _ResultView extends StatefulWidget {
  final SyncState sync;
  final UploadState upload;
  final ColorScheme colors;
  final S s;
  final VoidCallback onClose;
  final VoidCallback onRetry;
  const _ResultView({required this.sync, required this.upload,
      required this.colors, required this.s, required this.onClose,
      required this.onRetry});
  @override
  State<_ResultView> createState() => _ResultViewState();
}

class _ResultViewState extends State<_ResultView> {
  bool _trashChecked = true; // coché par défaut
  bool _trashing = false;

  Future<void> _handleClose(BuildContext context, WidgetRef ref) async {
    if (_trashChecked && widget.sync.succeededIds.isNotEmpty) {
      setState(() => _trashing = true);
      // Un seul appel batch → Android affiche UNE SEULE dialog système
      await ref.read(syncProvider.notifier).trashSucceeded();
      setState(() => _trashing = false);
    }
    if (context.mounted) widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    // Besoin du ref pour _handleClose
    return Consumer(builder: (context, ref, _) {
      final hasErrors = widget.sync.errors > 0;

      return Column(children: [
        const SizedBox(height: 20),
        Icon(
          hasErrors ? Icons.warning_amber_rounded : Icons.check_circle_outline_rounded,
          size: 64,
          color: hasErrors ? widget.colors.error : widget.colors.primary,
        ),
        const SizedBox(height: 16),
        Text(
          hasErrors
              ? widget.s.uploadPartial(widget.sync.done, widget.sync.errors)
              : widget.s.importSuccessCount(widget.sync.done),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),

        // Option corbeille (seulement si des fichiers ont réussi)
        if (widget.sync.done > 0) ...[
          const SizedBox(height: 16),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: widget.colors.outline.withOpacity(0.3)),
              borderRadius: BorderRadius.circular(10),
            ),
            child: CheckboxListTile(
              value: _trashChecked,
              onChanged: (v) => setState(() => _trashChecked = v ?? true),
              title: Text(widget.s.deleteAfterImport,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              subtitle: Text(
                widget.s.deleteFromDeviceSubtitle(widget.sync.done),
                style: TextStyle(fontSize: 12,
                    color: widget.colors.onSurface.withOpacity(0.55)),
              ),
              secondary: Icon(Icons.delete_outline_rounded,
                  color: _trashChecked
                      ? widget.colors.error
                      : widget.colors.onSurface.withOpacity(0.4)),
              controlAffinity: ListTileControlAffinity.trailing,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],

        if (hasErrors) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: widget.colors.errorContainer.withOpacity(0.4),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(children: [
              Text(
                widget.s.importErrorsInfo,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13,
                    color: widget.colors.onSurface.withOpacity(0.7)),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(_kDiscordInvite),
                    mode: LaunchMode.externalApplication),
                icon: const Text('💬', style: TextStyle(fontSize: 16)),
                label: Text(widget.s.joinDiscord),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                      color: const Color(0xFF5865F2).withOpacity(0.6)),
                  foregroundColor: const Color(0xFF5865F2),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          ...widget.upload.tasks.where((t) => t.isError).map((t) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(Icons.error_outline_rounded,
                  color: widget.colors.error, size: 16),
              const SizedBox(width: 8),
              Expanded(child: Text(
                '${t.fileName}: ${t.errorMessage ?? widget.s.unknownError}',
                style: TextStyle(fontSize: 11, color: widget.colors.error),
              )),
            ]),
          )),
        ],

        const SizedBox(height: 28),
        _trashing
            ? const CircularProgressIndicator()
            : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (hasErrors)
                  OutlinedButton(
                      onPressed: widget.onRetry,
                      child: Text(widget.s.retry)),
                if (hasErrors) const SizedBox(width: 12),
                FilledButton(
                  onPressed: () => _handleClose(context, ref),
                  child: Text(_trashChecked && widget.sync.done > 0
                      ? widget.s.trashAndClose
                      : widget.s.close),
                ),
              ]),
      ]);
    });
  }
}

// ---------------------------------------------------------------------------
// Sélecteur de dossier pour la sync (utilise le plugin JellyPics)
// ---------------------------------------------------------------------------

class _SyncFolderPicker extends ConsumerStatefulWidget {
  final dynamic api;
  const _SyncFolderPicker({required this.api});
  @override
  ConsumerState<_SyncFolderPicker> createState() => _SyncFolderPickerState();
}

class _SyncFolderPickerState extends ConsumerState<_SyncFolderPicker> {
  final List<({String name, String path})> _breadcrumb = [];
  late String _currentName;
  String? _currentPath;
  List<({String name, String path, bool hasChildren})>? _items;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _currentName = ref.read(stringsProvider).libraries;
    _loadLibraries();
  }

  Future<void> _loadLibraries() async {
    setState(() { _loading = true; _items = null; _error = null; });
    try {
      final baseUrl = widget.api.config.baseUrl as String;
      final token = widget.api.config.accessToken as String;
      final resp = await Dio().get('$baseUrl/Plugins/JellyPics/Libraries',
          options: Options(validateStatus: (s) => s != null,
              headers: {'X-Emby-Authorization': 'MediaBrowser Token="$token"'}));
      if (resp.statusCode == 200) {
        final libs = (resp.data as List).cast<Map<String, dynamic>>();
        final filtered = libs.where((lib) {
          final ct = ((lib['collectionType'] as String?) ?? '').toLowerCase();
          return ct == 'homevideos' || ct == 'photos' || ct.isEmpty;
        });
        final entries = <({String name, String path, bool hasChildren})>[];
        for (final lib in filtered) {
          for (final p in ((lib['paths'] as List?)?.cast<String>() ?? [])) {
            entries.add((name: lib['name'] as String? ?? p, path: p, hasChildren: true));
          }
        }
        setState(() { _items = entries; _loading = false; });
      } else {
        final s = ref.read(stringsProvider);
        setState(() { _error = s.pluginNotConfigured(resp.statusCode!); _loading = false; });
      }
    } catch (e) {
      final s = ref.read(stringsProvider);
      setState(() { _error = s.errorMsg(e.toString()); _loading = false; });
    }
  }

  Future<void> _loadSubfolders(String path, String name) async {
    setState(() { _loading = true; _items = null; _error = null; });
    _breadcrumb.add((name: _currentName, path: _currentPath ?? ''));
    _currentName = name; _currentPath = path;
    try {
      final baseUrl = widget.api.config.baseUrl as String;
      final token = widget.api.config.accessToken as String;
      final resp = await Dio().get('$baseUrl/Plugins/JellyPics/Folders',
          queryParameters: {'path': path},
          options: Options(validateStatus: (s) => s != null,
              headers: {'X-Emby-Authorization': 'MediaBrowser Token="$token"'}));
      if (resp.statusCode == 200) {
        final dirs = (resp.data as List).cast<Map<String, dynamic>>();
        setState(() {
          _items = dirs.map((d) => (
            name: d['name'] as String? ?? '',
            path: d['fullPath'] as String? ?? '',
            hasChildren: d['hasChildren'] as bool? ?? false,
          )).toList();
          _loading = false;
        });
      } else {
        final s = ref.read(stringsProvider);
        setState(() { _error = s.cannotListFolder; _loading = false; });
      }
    } catch (e) {
      final s = ref.read(stringsProvider);
      setState(() { _error = s.errorMsg(e.toString()); _loading = false; });
    }
  }

  void _goBack() {
    if (_breadcrumb.isEmpty) return;
    final prev = _breadcrumb.removeLast();
    _currentName = prev.name; _currentPath = prev.path.isEmpty ? null : prev.path;
    if (_currentPath == null) _loadLibraries();
    else _loadSubfolders(_currentPath!, _currentName);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);
    return DraggableScrollableSheet(
      initialChildSize: 0.6, maxChildSize: 0.9, minChildSize: 0.4, expand: false,
      builder: (ctx, sc) => Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
          child: Row(children: [
            if (_breadcrumb.isNotEmpty) IconButton(icon: const Icon(Icons.arrow_back), onPressed: _goBack),
            Expanded(child: Text(_currentName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            if (_currentPath != null)
              TextButton.icon(icon: const Icon(Icons.sync, size: 18), label: Text(s.syncHere),
                  onPressed: () => Navigator.pop(context, _currentPath)),
          ]),
        ),
        const Divider(height: 1),
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator())
          : _error != null ? Padding(padding: const EdgeInsets.all(20),
              child: Text(_error!, style: TextStyle(color: colors.error)))
          : (_items == null || _items!.isEmpty)
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.folder_open_outlined, size: 48, color: colors.onSurface.withOpacity(0.2)),
                  const SizedBox(height: 8),
                  Text(s.noSubfolders, style: TextStyle(color: colors.onSurface.withOpacity(0.4))),
                  if (_currentPath != null) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(icon: const Icon(Icons.sync), label: Text(s.syncInThisFolder),
                        onPressed: () => Navigator.pop(context, _currentPath)),
                  ],
                ]))
              : ListView.builder(controller: sc, itemCount: _items!.length,
                  itemBuilder: (_, i) {
                    final f = _items![i];
                    return ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(f.name),
                      trailing: f.hasChildren ? const Icon(Icons.chevron_right, size: 18) : null,
                      onTap: () => _loadSubfolders(f.path, f.name),
                    );
                  }),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Vue "rien à synchroniser"
// ---------------------------------------------------------------------------

class _NothingToSyncView extends ConsumerWidget {
  final VoidCallback onClose;
  final VoidCallback onRetry;
  final ColorScheme colors;
  const _NothingToSyncView({
    required this.onClose,
    required this.onRetry,
    required this.colors,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.check_circle_outline_rounded,
            size: 64, color: colors.primary.withOpacity(0.7)),
        const SizedBox(height: 16),
        Text(
          s.nothingToSync,
          style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: colors.onSurface),
        ),
        const SizedBox(height: 8),
        Text(
          s.nothingToSyncSubtitle,
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: 13, color: colors.onSurface.withOpacity(0.55)),
        ),
        const SizedBox(height: 28),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          OutlinedButton(
            onPressed: onRetry,
            child: Text(s.changePeriod),
          ),
          const SizedBox(width: 12),
          FilledButton(
            onPressed: onClose,
            child: Text(s.close),
          ),
        ]),
      ],
    );
  }
}
