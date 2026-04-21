// lib/features/upload/sync_service.dart

import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../local_media/local_media_provider.dart';
import 'upload_service.dart';

class SyncState {
  final bool isRunning;
  final int total;
  final int done;
  final int errors;
  final bool isComplete;
  final bool nothingToSync; // aucun fichier trouvé dans la plage de dates
  final String? errorMessage;
  final List<String> succeededIds;

  const SyncState({
    this.isRunning = false,
    this.total = 0,
    this.done = 0,
    this.errors = 0,
    this.isComplete = false,
    this.nothingToSync = false,
    this.errorMessage,
    this.succeededIds = const [],
  });

  double get progress => total == 0 ? 0 : done / total;
}

class SyncNotifier extends Notifier<SyncState> {
  @override
  SyncState build() => const SyncState();

  Future<void> syncSince(DateTime since, {String? targetPath}) async {
    state = const SyncState(isRunning: true);

    if (Platform.isWindows) {
      await _syncWindows(since, targetPath: targetPath);
      return;
    }

    // ── Android ────────────────────────────────────────────────────────────
    final perm = await PhotoManager.requestPermissionExtend();
    if (!perm.isAuth) {
      state = const SyncState(errorMessage: 'Permission galerie refusée');
      return;
    }

    // S'assure que les exclusions sont chargées avant de lire les assets filtrés
    // (localFilteredAssetsProvider dépend de excludedFoldersProvider)
    final filteredAssets = await ref.read(localFilteredAssetsProvider.future);

    // Filtre par date. Utilise modifiedDateSecond comme fallback si createDateTime
    // est aberrant (cas des fichiers restaurés depuis un backup).
    final toSync = filteredAssets.where((a) {
      // Pour les fichiers dont la date de création est très récente (restauration
      // de backup), utilise la date de modification comme heuristique.
      final created = a.createDateTime;
      final modSec = a.modifiedDateSecond;
      final modified = (modSec != null && modSec > 0)
          ? DateTime.fromMillisecondsSinceEpoch(modSec * 1000)
          : created;
      // Prend la plus ancienne des deux dates valides comme "date réelle"
      final effectiveDate = (modified.isBefore(created) &&
              modified.isAfter(DateTime(1980)))
          ? modified
          : created;
      return effectiveDate.isAfter(since);
    }).toList();

    if (toSync.isEmpty) {
      state = const SyncState(isComplete: true, nothingToSync: true);
      return;
    }

    state = SyncState(isRunning: true, total: toSync.length);
    await ref.read(uploadProvider.notifier).uploadAssets(
          toSync,
          targetFolderId: targetPath,
        );

    final uploadState = ref.read(uploadProvider);
    final succeeded = uploadState.tasks.where((t) => t.isDone).toList();
    final failed = uploadState.tasks.where((t) => t.isError).length;

    final succeededIds = <String>[];
    for (final task in succeeded) {
      final asset = toSync.firstWhere(
          (a) => a.id == task.assetId,
          orElse: () => toSync.first);
      succeededIds.add(asset.id);
    }

    state = SyncState(
      isRunning: false,
      total: toSync.length,
      done: succeeded.length,
      errors: failed,
      isComplete: true,
      succeededIds: succeededIds,
    );
  }

  Future<void> _syncWindows(DateTime since, {String? targetPath}) async {
    // Scanne les dossiers Windows et filtre par date
    final allFiles = await ref.read(windowsMediaFilesProvider.future);
    final toSync = allFiles
        .where((f) => f.date.isAfter(since))
        .map((f) => f.path)
        .toList();

    if (toSync.isEmpty) {
      state = const SyncState(isComplete: true, nothingToSync: true);
      return;
    }

    state = SyncState(isRunning: true, total: toSync.length);
    await ref.read(uploadProvider.notifier).uploadAssets(
          [],
          windowsPaths: toSync,
          targetFolderId: targetPath,
        );

    final uploadState = ref.read(uploadProvider);
    final succeeded = uploadState.tasks.where((t) => t.isDone).length;
    final failed = uploadState.tasks.where((t) => t.isError).length;

    state = SyncState(
      isRunning: false,
      total: toSync.length,
      done: succeeded,
      errors: failed,
      isComplete: true,
    );
  }

  void reset() => state = const SyncState();

  Future<void> trashSucceeded() async {
    if (!Platform.isAndroid) return;
    final ids = state.succeededIds;
    if (ids.isEmpty) return;
    await PhotoManager.editor.deleteWithIds(ids);
  }
}

final syncProvider =
    NotifierProvider<SyncNotifier, SyncState>(SyncNotifier.new);
