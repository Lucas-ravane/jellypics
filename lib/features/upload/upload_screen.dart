// lib/features/upload/upload_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/l10n/app_strings.dart';
import 'upload_service.dart';

class UploadScreen extends ConsumerStatefulWidget {
  final List<AssetEntity> assets;
  final List<String> windowsPaths; // chemins fichiers Windows
  final String? targetFolderId;
  final bool deleteAfterImport;
  const UploadScreen({
    super.key,
    required this.assets,
    this.windowsPaths = const [],
    this.targetFolderId,
    this.deleteAfterImport = false,
  });

  @override
  ConsumerState<UploadScreen> createState() => _UploadScreenState();
}

class _UploadScreenState extends ConsumerState<UploadScreen> {
  bool _started = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final hasFiles = widget.assets.isNotEmpty || widget.windowsPaths.isNotEmpty;
      if (!hasFiles) return;
      _startUpload();
    });
  }

  Future<void> _startUpload() async {
    setState(() => _started = true);
    await ref.read(uploadProvider.notifier)
        .uploadAssets(widget.assets, windowsPaths: widget.windowsPaths, targetFolderId: widget.targetFolderId);

    // Suppression définitive des fichiers importés avec succès
    if (widget.deleteAfterImport) {
      final uploadState = ref.read(uploadProvider);
      final succeededIds = uploadState.tasks
          .where((t) => t.isDone)
          .map((t) => t.assetId)
          .toList();
      if (succeededIds.isNotEmpty) {
        try {
          await PhotoManager.editor.deleteWithIds(succeededIds);
        } catch (_) {}
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final uploadState = ref.watch(uploadProvider);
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
              icon: const Icon(Icons.close),
              onPressed: uploadState.isRunning
                  ? null
                  : () => Navigator.of(context).pop(),
            ),
            title: Text(s.uploadToServer,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 20)),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: widget.assets.isEmpty && widget.windowsPaths.isEmpty && !_started
                  ? _EmptyInfo(s: s, onClose: () => Navigator.of(context).pop())
                  : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Barre de progression globale
                  if (_started) ...[
                    _OverallProgress(state: uploadState, colors: colors, s: s),
                    const SizedBox(height: 20),
                  ],

                  // Liste des fichiers
                  ...uploadState.tasks.map((task) => _TaskTile(
                        task: task, colors: colors)),

                  if (uploadState.isComplete) ...[
                    const SizedBox(height: 24),
                    _CompletionCard(
                        state: uploadState, colors: colors, s: s,
                        onClose: () => Navigator.of(context).pop()),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Info : pas de photos locales sélectionnées
// ---------------------------------------------------------------------------

class _EmptyInfo extends StatelessWidget {
  final S s;
  final VoidCallback onClose;
  const _EmptyInfo({required this.s, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(children: [
        Icon(Icons.smartphone_rounded, size: 64,
            color: colors.onSurface.withOpacity(0.2)),
        const SizedBox(height: 24),
        Text(s.noLocalPhotosSelected,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Text(
          s.uploadExplanation,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: colors.onSurface.withOpacity(0.55)),
        ),
        const SizedBox(height: 32),
        FilledButton(onPressed: onClose, child: Text(s.close)),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Progression globale
// ---------------------------------------------------------------------------

class _OverallProgress extends StatelessWidget {
  final UploadState state;
  final ColorScheme colors;
  final S s;
  const _OverallProgress(
      {required this.state, required this.colors, required this.s});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              state.isRunning
                  ? s.uploading(state.done, state.total)
                  : state.isComplete
                      ? s.uploadDone
                      : s.uploadPreparing,
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: colors.onSurface),
            ),
            Text(
              '${(state.overallProgress * 100).toInt()}%',
              style: TextStyle(
                  fontSize: 13, color: colors.onSurface.withOpacity(0.5)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: state.overallProgress,
            backgroundColor: colors.surfaceContainerHighest,
            color: state.isComplete ? colors.primary : colors.secondary,
            minHeight: 6,
          ),
        ),
        if (state.isRunning) ...[
          const SizedBox(height: 8),
          Row(children: [
            Icon(Icons.info_outline, size: 13,
                color: colors.onSurface.withValues(alpha: 0.4)),
            const SizedBox(width: 4),
            Expanded(child: Text(
              s.largeFilesWarning,
              style: TextStyle(fontSize: 11, color: colors.onSurface.withValues(alpha: 0.4)),
            )),
          ]),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Tuile d'un fichier
// ---------------------------------------------------------------------------

class _TaskTile extends StatelessWidget {
  final UploadTask task;
  final ColorScheme colors;
  const _TaskTile({required this.task, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          // Icône état
          SizedBox(
            width: 28,
            height: 28,
            child: task.isDone
                ? Icon(Icons.check_circle_rounded,
                    color: colors.primary, size: 20)
                : task.isError
                    ? Icon(Icons.error_outline_rounded,
                        color: colors.error, size: 20)
                    : task.progress > 0
                        ? SizedBox(
                            width: 18, height: 18,
                            child: CircularProgressIndicator(
                              value: task.progress,
                              strokeWidth: 2,
                            ))
                        : Icon(Icons.schedule_rounded,
                            color: colors.onSurface.withOpacity(0.3),
                            size: 20),
          ),
          const SizedBox(width: 10),
          // Nom du fichier
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(task.fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        color: task.isError
                            ? colors.error
                            : colors.onSurface)),
                if (task.isError && task.errorMessage != null)
                  Text(task.errorMessage!,
                      style: TextStyle(
                          fontSize: 11,
                          color: colors.error.withOpacity(0.7))),
                if (!task.isDone && !task.isError && task.progress > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: LinearProgressIndicator(
                      value: task.progress,
                      minHeight: 2,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Card de complétion
// ---------------------------------------------------------------------------

class _CompletionCard extends StatelessWidget {
  final UploadState state;
  final ColorScheme colors;
  final S s;
  final VoidCallback onClose;
  const _CompletionCard(
      {required this.state, required this.colors,
       required this.s, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final errors = state.tasks.where((t) => t.isError).length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: errors == 0
            ? colors.primaryContainer.withOpacity(0.4)
            : colors.errorContainer.withOpacity(0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(
            errors == 0
                ? '✅ ${s.uploadSuccess(state.done)}'
                : '⚠️ ${s.uploadPartial(state.done, errors)}',
            style: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(s.uploadRefreshNote,
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 12,
                  color: colors.onSurface.withOpacity(0.5))),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: onClose,
            child: Text(s.close),
          ),
        ],
      ),
    );
  }
}
