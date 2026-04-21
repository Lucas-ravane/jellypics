// lib/features/settings/excluded_folders_notifier.dart

import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/api/jellyfin_models.dart';
import '../../core/api/jellyfin_providers.dart';

const _kExcludedKey    = 'excluded_folder_ids';
const _kAncestorsKey   = 'excluded_folder_ancestors';

// ---------------------------------------------------------------------------
// Modèle
// ---------------------------------------------------------------------------

class _ExclusionData {
  final Set<String> excluded;
  final Map<String, List<String>> ancestorChains;
  const _ExclusionData({required this.excluded, required this.ancestorChains});

  Set<String> get partiallyExcluded =>
      ancestorChains.values.expand((ids) => ids).toSet();
  bool isExcluded(String id)          => excluded.contains(id);
  bool isPartiallyExcluded(String id) => partiallyExcluded.contains(id);
}

class FolderToggle {
  final JellyfinItem folder;
  final bool excluded;
  final bool partiallyExcluded;
  const FolderToggle({
    required this.folder,
    required this.excluded,
    this.partiallyExcluded = false,
  });
}

// ---------------------------------------------------------------------------
// Exclusions sauvegardées (SharedPreferences — rapide ~10 ms)
// ---------------------------------------------------------------------------

class ExcludedFoldersNotifier extends AsyncNotifier<_ExclusionData> {
  @override
  Future<_ExclusionData> build() async {
    final prefs = await SharedPreferences.getInstance();
    final rawExcluded = prefs.getString(_kExcludedKey);
    final excluded    = rawExcluded == null
        ? <String>{}
        : (jsonDecode(rawExcluded) as List).cast<String>().toSet();
    final rawAnc  = prefs.getString(_kAncestorsKey);
    final chains  = <String, List<String>>{};
    if (rawAnc != null) {
      (jsonDecode(rawAnc) as Map<String, dynamic>)
          .forEach((k, v) => chains[k] = (v as List).cast<String>());
    }
    return _ExclusionData(excluded: excluded, ancestorChains: chains);
  }

  Future<void> toggle(String folderId, List<String> ancestorIds) async {
    final cur = state.valueOrNull ??
        const _ExclusionData(excluded: {}, ancestorChains: {});
    final newExcluded = Set<String>.from(cur.excluded);
    final newChains   = Map<String, List<String>>.from(cur.ancestorChains);
    if (newExcluded.contains(folderId)) {
      newExcluded.remove(folderId);
      newChains.remove(folderId);
    } else {
      newExcluded.add(folderId);
      newChains[folderId] = ancestorIds;
    }
    final next = _ExclusionData(excluded: newExcluded, ancestorChains: newChains);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kExcludedKey, jsonEncode(newExcluded.toList()));
    await prefs.setString(_kAncestorsKey, jsonEncode(newChains));
    state = AsyncData(next);
  }
}

final excludedFoldersProvider =
    AsyncNotifierProvider<ExcludedFoldersNotifier, _ExclusionData>(
        ExcludedFoldersNotifier.new);

final excludedIdsProvider = Provider<Set<String>>(
    (ref) => ref.watch(excludedFoldersProvider).valueOrNull?.excluded ?? {});

final excludedCountProvider = Provider<int>((ref) =>
    ref.watch(excludedFoldersProvider).valueOrNull?.excluded.length ?? 0);

// ---------------------------------------------------------------------------
// Progression (pour _LoadingView)
// ---------------------------------------------------------------------------

// Classe publique pour éviter les problèmes de type cross-library
class ExclusionProgress {
  final int done;
  final int total;
  const ExclusionProgress({this.done = 0, this.total = 0});
  double get ratio => total == 0 ? 0 : (done / total).clamp(0.0, 1.0);
  String get label => total == 0 ? '' : '$done / $total dossiers analysés';
}

final exclusionProgressProvider =
    StateProvider<ExclusionProgress>((ref) => const ExclusionProgress());

// ---------------------------------------------------------------------------
// Ensemble étendu : IDs explicitement exclus + TOUS leurs descendants
//
// STRATÉGIE RAPIDE : utilise getAllDescendantFolderIds (1 appel API par dossier)
// au lieu de la récursion manuelle (N appels).
// ---------------------------------------------------------------------------

const _kExpandedCacheKey = 'expanded_exclusion_cache';
const _kExpandedCacheRootKey = 'expanded_exclusion_roots';

class ExpandedExclusionNotifier extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() async {
    // Attend les exclusions sauvegardées (SharedPreferences, ~10ms)
    final data = await ref.watch(excludedFoldersProvider.future);

    // Filtre : seuls les IDs cloud (pas __local__ ni __win__)
    final cloudExcluded = data.excluded
        .where((id) => !id.startsWith('__local__') && !id.startsWith('__win__'))
        .toSet();

    if (cloudExcluded.isEmpty) {
      ref.read(exclusionProgressProvider.notifier).state =
          const ExclusionProgress();
      return {};
    }

    // ── Cache : si les dossiers racines exclus n'ont pas changé,
    //    on retourne les descendants mis en cache (évite 18s de calcul) ──────
    final prefs = await SharedPreferences.getInstance();
    final cachedRoots = prefs.getString(_kExpandedCacheRootKey);
    final cachedExpanded = prefs.getString(_kExpandedCacheKey);
    final rootsKey = (cloudExcluded.toList()..sort()).join(',');

    if (cachedRoots == rootsKey && cachedExpanded != null) {
      final ids = jsonDecode(cachedExpanded) as List;
      return ids.cast<String>().toSet();
    }

    // ── Cache invalide ou absent → recalcul ───────────────────────────────
    final session = await ref.read(sessionProvider.future);
    if (!session.isAuthenticated) return {};

    final api = ref.read(jellyfinApiServiceProvider);
    if (!api.isConfigured) return {};

    final expanded = Set<String>.from(cloudExcluded);
    int done = 0;
    int failures = 0;
    final total = cloudExcluded.length;

    ref.read(exclusionProgressProvider.notifier).state =
        ExclusionProgress(done: 0, total: total);

    for (final folderId in cloudExcluded) {
      try {
        final descendantIds =
            await api.getAllDescendantFolderIds(parentId: folderId);
        expanded.addAll(descendantIds);
      } catch (_) {
        failures++;
      }
      done++;
      ref.read(exclusionProgressProvider.notifier).state =
          ExclusionProgress(done: done, total: total);
    }

    // Ne sauvegarde le cache que si TOUTES les requêtes ont réussi.
    // Un cache partiel ferait apparaître des images supposément exclues.
    if (failures == 0) {
      await prefs.setString(_kExpandedCacheRootKey, rootsKey);
      await prefs.setString(_kExpandedCacheKey, jsonEncode(expanded.toList()));
    } else {
      // Invalide le cache existant pour forcer un recalcul au prochain lancement
      await prefs.remove(_kExpandedCacheRootKey);
      await prefs.remove(_kExpandedCacheKey);
    }

    return expanded;
  }
}

final expandedExclusionProvider =
    AsyncNotifierProvider<ExpandedExclusionNotifier, Set<String>>(
        ExpandedExclusionNotifier.new);

// ---------------------------------------------------------------------------
// Timeline fetching
// ---------------------------------------------------------------------------

class TimelinePageResult {
  final List<JellyfinItem> items;
  final bool hasMore;
  final int totalCount;
  final int serverOffset;
  const TimelinePageResult({
    required this.items,
    required this.hasMore,
    required this.totalCount,
    required this.serverOffset,
  });
}

Future<TimelinePageResult> fetchTimelinePage({
  required Ref ref,
  required int startIndex,
  required int pageSize,
}) async {
  final api = ref.read(jellyfinApiServiceProvider);

  // Lit les exclusions (déjà chargées par loadInitial avant cet appel)
  final exclusionData = ref.read(excludedFoldersProvider).valueOrNull;
  final cloudExcluded = exclusionData?.excluded
      .where((id) => !id.startsWith('__local__') && !id.startsWith('__win__'))
      .toSet() ?? <String>{};

  if (cloudExcluded.isEmpty) {
    // Aucune exclusion cloud → chemin rapide, pas de filtrage
    final result = await api.getTimeline(startIndex: startIndex, limit: pageSize);
    return TimelinePageResult(
        items: result.items,
        hasMore: result.hasMore,
        totalCount: result.totalCount,
        serverOffset: result.items.length);
  }

  // Utilise l'expansion si déjà calculée, sinon les IDs racines seulement.
  final expanded = ref.read(expandedExclusionProvider).valueOrNull ?? cloudExcluded;

  // Boucle jusqu'à avoir assez d'items visibles (ou épuisement du serveur).
  // Un dossier exclu peut représenter la quasi-totalité de la bibliothèque,
  // donc une seule page serveur peut ne produire aucun item visible.
  // On consomme au maximum 20 pages (20 × pageSize items serveur) par appel.
  final collected = <JellyfinItem>[];
  int currentOffset = startIndex;
  int totalCount = 0;
  bool hasMore = true;

  while (collected.length < pageSize && hasMore) {
    final result = await api.getTimeline(startIndex: currentOffset, limit: pageSize);
    totalCount = result.totalCount;
    hasMore = result.hasMore;

    final filtered = result.items.where((item) {
      final pid = item.parentId;
      return pid == null || !expanded.contains(pid);
    });
    collected.addAll(filtered);
    currentOffset += result.items.length;

    if (result.items.isEmpty) break;
    // Garde-fou : ne pas dépasser 20 pages serveur d'un coup
    if (currentOffset - startIndex >= pageSize * 20) break;
  }

  return TimelinePageResult(
    items: collected,
    hasMore: hasMore,
    totalCount: totalCount,
    serverOffset: currentOffset - startIndex,
  );
}

// ---------------------------------------------------------------------------
// Dossiers racine avec état d'exclusion (pour FolderExclusionScreen)
// ---------------------------------------------------------------------------

final rootFoldersWithExclusionProvider =
    FutureProvider<List<FolderToggle>>((ref) async {
  final api  = ref.read(jellyfinApiServiceProvider);
  final data = await ref.watch(excludedFoldersProvider.future);
  final libs = await api.getLibraries();
  final folders = <JellyfinItem>[];
  for (final lib in libs) {
    final all        = await api.getAllFolderChildren(parentId: lib.id);
    final subFolders = all.where((i) => i.isFolder).toList();
    if (subFolders.isEmpty) {
      folders.add(JellyfinItem(
          id: lib.id, name: lib.name, type: JellyfinItemType.folder));
    } else {
      folders.addAll(subFolders);
    }
  }
  return folders
      .map((f) => FolderToggle(
            folder: f,
            excluded:          data.isExcluded(f.id),
            partiallyExcluded: data.isPartiallyExcluded(f.id),
          ))
      .toList()
    ..sort((a, b) => a.folder.name.compareTo(b.folder.name));
});
