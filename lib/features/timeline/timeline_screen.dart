// lib/features/timeline/timeline_screen.dart

import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:dio/dio.dart';
import 'package:share_plus/share_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:media_store_plus/media_store_plus.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'timeline_notifier.dart';
import '../viewer/viewer_screen.dart';
import '../settings/excluded_folders_notifier.dart';
import '../upload/upload_screen.dart';
import '../upload/sync_screen.dart';
import '../local_media/local_media_provider.dart';
import '../../core/api/jellyfin_models.dart';
import '../../core/api/jellyfin_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/media/unified_media_item.dart';
import '../../shared/selection_notifier.dart';

enum _MediaFilter { all, photo, video }
final _filterProvider = StateProvider<_MediaFilter>((ref) => _MediaFilter.all);

// ---------------------------------------------------------------------------
// Écran principal
// ---------------------------------------------------------------------------

class TimelineScreen extends ConsumerStatefulWidget {
  const TimelineScreen({super.key});

  @override
  ConsumerState<TimelineScreen> createState() => _TimelineScreenState();
}

class _TimelineScreenState extends ConsumerState<TimelineScreen> {
  final _scrollController = ScrollController();
  // Date actuellement visible dans la timeline
  DateTime? _visibleDate;
  // Derniers groupes mergés (pour estimer la date visible au scroll)
  List<_UnifiedGroup> _lastGroups = [];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    // Déclenche le chargement à chaque montage de l'écran.
    // Couvre : démarrage, retour depuis Albums, rebuild par go_router.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(timelineProvider.notifier).loadInitialIfNeeded();
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    // Pagination silencieuse — pas de spinner
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 800) {
      ref.read(timelineProvider.notifier).loadMore();
    }

    // Mise à jour de la date visible
    _updateVisibleDate();
  }



  void _updateVisibleDate() {
    if (_lastGroups.isEmpty || !_scrollController.hasClients) return;
    final date = _computeVisibleDate(
      _scrollController.position.pixels,
      MediaQuery.sizeOf(context).width,
    );
    if (_visibleDate?.month != date.month || _visibleDate?.year != date.year) {
      setState(() => _visibleDate = date);
    }
  }

  /// Calcule le mois visible en tenant compte de la hauteur réelle de chaque groupe.
  /// Hauteur header fixe (48px) + hauteur grille selon nombre d'items et colonnes.
  DateTime _computeVisibleDate(double pixels, double viewportWidth) {
    if (_lastGroups.isEmpty) return DateTime.now();
    final cols = viewportWidth > 1200 ? 6
        : viewportWidth > 800 ? 5
        : viewportWidth > 600 ? 4
        : 3;
    final cellSize = viewportWidth / cols;
    const headerHeight = 48.0;

    double accumulated = 0;
    for (final group in _lastGroups) {
      final rows = (group.items.length / cols).ceil();
      final groupHeight = headerHeight + rows * cellSize;
      if (pixels < accumulated + groupHeight) return group.month;
      accumulated += groupHeight;
    }
    return _lastGroups.last.month;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(timelineProvider);
    final selection = ref.watch(selectionProvider);
    final excludeLocal = ref.watch(excludeLocalMediaProvider);
    final s = ref.watch(stringsProvider);

    ref.listen<TimelineState>(timelineProvider, (prev, next) {
      if (prev?.isLoading == false && next.isLoading) {
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
      }
    });

    // Construit la liste unifiée mergée par date
    // localFilteredAssetsProvider est NON-family : observe excludedFoldersProvider
    // directement et se recalcule automatiquement à chaque changement d'exclusion
    final filteredLocalAsync = ref.watch(localFilteredAssetsProvider);

    // Windows : lit les fichiers via windowsMediaFilesProvider (scan filesystem)
    // Android : lit les AssetEntity via localFilteredAssetsProvider
    final List<UnifiedMediaItem> localItems;
    if (Platform.isWindows && !excludeLocal) {
      final winAsync = ref.watch(windowsMediaFilesProvider);
      localItems = winAsync.valueOrNull
          ?.map((e) => UnifiedMediaItem.windows(e.path, date: e.date))
          .toList() ?? [];
    } else if (!excludeLocal && filteredLocalAsync.hasValue) {
      localItems = filteredLocalAsync.value!
          .map((a) => UnifiedMediaItem.local(a))
          .toList();
    } else {
      localItems = [];
    }

    final serverItems = state.groups
        .expand((g) => g.items)
        .map((i) => UnifiedMediaItem.server(i))
        .toList();

    // Couverture temporelle proactive : si les items locaux s'étendent plus
    // loin dans le passé que les items serveur déjà chargés, on déclenche
    // un loadMore pour combler l'écart, même si l'utilisateur n'a pas scrollé.
    // La boucle s'arrête naturellement quand hasMore=false ou que la couverture
    // serveur dépasse la date la plus ancienne des items locaux.
    if (localItems.isNotEmpty && state.hasMore && !state.isLoadingMore && !state.isLoading) {
      final localDates = localItems
          .map((i) => i.dateTaken)
          .whereType<DateTime>()
          .where((d) => d.isAfter(DateTime(1980)))
          .toList();
      if (localDates.isNotEmpty) {
        final oldestLocal = localDates.reduce((a, b) => a.isBefore(b) ? a : b);
        final serverOldest = state.oldestServerDate;
        if (serverOldest == null || serverOldest.isAfter(oldestLocal)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) ref.read(timelineProvider.notifier).loadMore();
          });
        }
      }
    }

    // Merge et tri chronologique décroissant
    final allItems = [...localItems, ...serverItems]
      ..sort((a, b) {
        final da = a.dateTaken ?? DateTime(1970);
        final db = b.dateTaken ?? DateTime(1970);
        final cmp = db.compareTo(da);
        // Tri stable : si même date, trie par ID pour éviter les interversions
        if (cmp != 0) return cmp;
        return a.id.compareTo(b.id);
      });

    // Groupe par mois
    final mergedGroups = _groupByMonth(allItems);
    // Met à jour les groupes pour le tracking de date au scroll
    // Mise à jour immédiate de _lastGroups (pas via postFrameCallback)
    // pour que _computeVisibleDate soit toujours synchronisé avec le rendu
    if (_lastGroups != mergedGroups) _lastGroups = mergedGroups;
    // Si pas de date visible définie encore, prend le premier groupe (le plus récent)
    if (_visibleDate == null && mergedGroups.isNotEmpty) {
      _visibleDate = mergedGroups.first.month;
    }

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          selection.isSelecting
              ? _SelectionAppBar(selection: selection, allItems: allItems)
              : _TimelineAppBar(
                  totalCount: state.totalCount + localItems.length,
                  visibleDate: _visibleDate ?? (mergedGroups.isNotEmpty ? mergedGroups.first.month : null)),

          if (state.isLoading)
            const SliverFillRemaining(child: _LoadingView())
          else if (state.error != null)
            SliverFillRemaining(child: _ErrorView(error: state.error!))
          else if (mergedGroups.isEmpty)
            SliverFillRemaining(
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.photo_library_outlined,
                      size: 56, color: Theme.of(context).colorScheme.onSurface.withOpacity(0.15)),
                  const SizedBox(height: 12),
                  Text(s.noFilesFound,
                      style: TextStyle(fontSize: 14,
                          color: Theme.of(context).colorScheme.onSurface.withOpacity(0.4))),
                  const SizedBox(height: 16),
                  FilledButton.tonal(
                    onPressed: () {
                      PhotoManager.clearFileCache();
                      ref.invalidate(localFilteredAssetsProvider);
                      ref.read(timelineProvider.notifier).refresh();
                    },
                    child: Text(s.refresh),
                  ),
                ]),
              ),
            )
          else ...[
            for (final group in mergedGroups) ...[
              _UnifiedMonthHeader(group: group),
              _UnifiedMediaGrid(group: group, allItems: allItems),
            ],
            // Pagination silencieuse (pas de spinner pendant le chargement)
            // Indicateur de fin uniquement quand tout est chargé
            if (!state.hasMore && mergedGroups.isNotEmpty)
              const SliverToBoxAdapter(child: _EndOfLibrary()),
            const SliverToBoxAdapter(child: SizedBox(height: 80)),
          ],
        ],
      ),
      bottomSheet: selection.isSelecting
          ? _SelectionActionBar(selection: selection)
          : null,
    );
  }

  // Groupe une liste de UnifiedMediaItem par mois
  static List<_UnifiedGroup> _groupByMonth(List<UnifiedMediaItem> items) {
    final map = <DateTime, List<UnifiedMediaItem>>{};
    for (final item in items) {
      final date = item.dateTaken ?? DateTime(1970);
      final key = DateTime(date.year, date.month);
      map.putIfAbsent(key, () => []).add(item);
    }
    return map.entries
        .map((e) => _UnifiedGroup(month: e.key, items: e.value))
        .toList()
      ..sort((a, b) => b.month.compareTo(a.month));
  }
}

class _UnifiedGroup {
  final DateTime month;
  final List<UnifiedMediaItem> items;
  const _UnifiedGroup({required this.month, required this.items});
}

// ---------------------------------------------------------------------------
// App Bar normale
// ---------------------------------------------------------------------------

class _TimelineAppBar extends ConsumerWidget {
  final int totalCount;
  final DateTime? visibleDate;
  const _TimelineAppBar({required this.totalCount, this.visibleDate});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final filter = ref.watch(_filterProvider);
    final excludedCount = ref.watch(excludedCountProvider);
    final s = ref.watch(stringsProvider);
    final isFiltered = filter != _MediaFilter.all || excludedCount > 0;

    return SliverAppBar(
      floating: true, snap: true,
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      // Ligne 1 : logo + titre à gauche, icônes à droite
      title: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.asset('assets/app_icon.png', width: 26, height: 26),
        ),
        const SizedBox(width: 8),
        const Text('JellyPics',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
      ]),
      actions: [
        _AppBarBtn(
          icon: Icons.cloud_upload_outlined,
          tooltip: s.uploadToServer,
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SyncScreen(),
                  fullscreenDialog: true)),
        ),
        _AppBarBtn(
          icon: Icons.refresh_rounded,
          tooltip: s.refresh,
          onPressed: () {
            // Vide le cache photo_manager
            PhotoManager.clearFileCache();
            // Invalide les providers locaux
            ref.invalidate(localAssetsProvider);
            ref.invalidate(localFilteredAssetsProvider);
            // refresh() force un rechargement même si _loading était true
            ref.read(timelineProvider.notifier).refresh();
          },
        ),
        _AppBarBtn(
          icon: Icons.tune_rounded,
          color: isFiltered ? colors.primary : null,
          tooltip: s.filters,
          onPressed: () => _showFilterSheet(context, ref, s),
        ),
        _AppBarBtn(
          icon: Icons.headset_mic_outlined,
          tooltip: s.support,
          onPressed: () => context.push('/support'),
        ),
      ],
      // Ligne 2 : date visible à gauche, compteur à droite
      bottom: visibleDate != null || totalCount > 0
          ? PreferredSize(
              preferredSize: const Size.fromHeight(26),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Row(
                  children: [
                    if (visibleDate != null)
                      Text(
                        monthLabel(visibleDate!, s.langCode),
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600,
                            color: colors.onSurface.withOpacity(0.6)),
                      ),
                    const Spacer(),
                    if (totalCount > 0)
                      Text(
                        '$totalCount ${s.elements}',
                        style: TextStyle(
                            fontSize: 12,
                            color: colors.onSurface.withOpacity(0.45)),
                      ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  void _showFilterSheet(BuildContext context, WidgetRef ref, S s) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final current = ref.watch(_filterProvider);
          final excludedCount = ref.watch(excludedCountProvider);
          final colors = Theme.of(ctx).colorScheme;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  Container(width: 36, height: 4,
                      decoration: BoxDecoration(
                          color: colors.onSurface.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(alignment: Alignment.centerLeft,
                      child: Text(s.mediaType,
                          style: TextStyle(fontSize: 11,
                              fontWeight: FontWeight.w600, letterSpacing: 0.8,
                              color: colors.onSurface.withOpacity(0.45)))),
                  ),
                  _FilterTile(label: s.showAll,
                      icon: Icons.photo_library_outlined,
                      selected: current == _MediaFilter.all,
                      onTap: () { ref.read(_filterProvider.notifier).state = _MediaFilter.all; Navigator.pop(ctx); }),
                  _FilterTile(label: s.photosOnly,
                      icon: Icons.photo_outlined,
                      selected: current == _MediaFilter.photo,
                      onTap: () { ref.read(_filterProvider.notifier).state = _MediaFilter.photo; Navigator.pop(ctx); }),
                  _FilterTile(label: s.videosOnly,
                      icon: Icons.videocam_outlined,
                      selected: current == _MediaFilter.video,
                      onTap: () { ref.read(_filterProvider.notifier).state = _MediaFilter.video; Navigator.pop(ctx); }),
                  const Divider(height: 24, indent: 16, endIndent: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Align(alignment: Alignment.centerLeft,
                      child: Text(s.folders.toUpperCase(),
                          style: TextStyle(fontSize: 11,
                              fontWeight: FontWeight.w600, letterSpacing: 0.8,
                              color: colors.onSurface.withOpacity(0.45)))),
                  ),
                  ListTile(
                    leading: Icon(Icons.folder_off_outlined,
                        color: excludedCount > 0 ? colors.error : colors.onSurface.withOpacity(0.6)),
                    title: Text(s.excludedFolders),
                    subtitle: Text(excludedCount == 0 ? s.allFoldersIncluded : s.excludedCount(excludedCount),
                        style: TextStyle(color: excludedCount > 0 ? colors.error : colors.onSurface.withOpacity(0.5), fontSize: 13)),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (excludedCount > 0) Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: colors.errorContainer, borderRadius: BorderRadius.circular(12)),
                        child: Text('$excludedCount', style: TextStyle(color: colors.onErrorContainer, fontSize: 12, fontWeight: FontWeight.w600))),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, color: colors.onSurface.withOpacity(0.4)),
                    ]),
                    onTap: () { Navigator.pop(ctx); context.push('/settings/folders'); },
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bouton compact dans le bottom de l'AppBar
// ---------------------------------------------------------------------------

class _AppBarBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final Color? color;
  const _AppBarBtn({required this.icon, required this.tooltip,
      required this.onPressed, this.color});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      icon: Icon(icon, size: 22,
          color: color ?? colors.onSurface.withOpacity(0.55)),
      tooltip: tooltip,
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
    );
  }
}

// ---------------------------------------------------------------------------
// App Bar de sélection
// ---------------------------------------------------------------------------

class _SelectionAppBar extends ConsumerWidget {
  final SelectionState selection;
  final List<UnifiedMediaItem> allItems;
  const _SelectionAppBar({required this.selection, required this.allItems});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);
    return SliverAppBar(
      floating: true, snap: true,
      backgroundColor: colors.primaryContainer,
      surfaceTintColor: Colors.transparent,
      leading: IconButton(icon: const Icon(Icons.close),
          onPressed: () => ref.read(selectionProvider.notifier).clear()),
      title: Text(s.selectedCount(selection.count)),
      actions: [
        TextButton(
          onPressed: () => ref.read(selectionProvider.notifier).selectAll(allItems),
          child: Text(s.selectAll),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Barre d'actions de sélection (bottom)
// ---------------------------------------------------------------------------

class _SelectionActionBar extends ConsumerWidget {
  final SelectionState selection;
  const _SelectionActionBar({required this.selection});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final s = ref.read(stringsProvider);
    final hasLocal = selection.selectedItems.any((i) => i.isLocal || i.isWindows);
    final hasServer = selection.selectedItems.any((i) => i.isServer);

    return Container(
      color: colors.surface,
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).padding.bottom + 4,
          left: 4, right: 4, top: 4),
      child: Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
        if (hasServer)
          _ActionBtn(icon: Icons.download_outlined, label: s.download,
              onTap: () => _downloadAll(context, ref)),
        _ActionBtn(icon: Icons.share_outlined, label: s.share,
            onTap: () => _shareAll(context, ref)),
        if (hasLocal)
          _ActionBtn(icon: Icons.cloud_upload_outlined, label: s.importSelected,
              onTap: () => _importToServer(context, ref)),
        _ActionBtn(icon: Icons.close, label: s.cancel,
            onTap: () => ref.read(selectionProvider.notifier).clear()),
      ]),
    );
  }

  Future<void> _importToServer(BuildContext context, WidgetRef ref) async {
    final items = ref.read(selectionProvider).selectedItems;
    // Récupère les AssetEntity pour Android, ou null pour Windows
    // (upload_service gère les deux via targetFolderId + chemin)
    final localAssets = items
        .where((i) => i.isLocal)
        .map((i) => i.localItem!)
        .toList();
    final windowsPaths = items
        .where((i) => i.isWindows)
        .map((i) => i.windowsPath!)
        .toList();
    final effectiveAssets = Platform.isWindows ? <AssetEntity>[] : localAssets;
    // Aucun fichier local à importer (ni Android ni Windows)
    if (localAssets.isEmpty && windowsPaths.isEmpty) return;

    // 1. Choix du dossier de destination via le plugin JellyPics
    if (!context.mounted) return;
    final api = ref.read(jellyfinApiServiceProvider);
    final targetPath = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FolderPickerSheet(api: api),
    );
    if (!context.mounted) return;

    // 2. Dialog confirmation avec option suppression
    final totalCount = effectiveAssets.length + windowsPaths.length;
    bool deleteAfter = false;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => _ImportConfirmDialog(
        count: totalCount,
        targetPath: targetPath,
        onConfirm: (delete) { deleteAfter = delete; Navigator.pop(ctx, true); },
        onCancel: () => Navigator.pop(ctx, false),
      ),
    );

    if (confirm != true || !context.mounted) return;
    ref.read(selectionProvider.notifier).clear();

    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => UploadScreen(
          assets: effectiveAssets,
          windowsPaths: windowsPaths,
          targetFolderId: targetPath,
          deleteAfterImport: deleteAfter),
      fullscreenDialog: true,
    ));
  }

  Future<void> _downloadAll(BuildContext context, WidgetRef ref) async {
    final api = ref.read(jellyfinApiServiceProvider);
    final items = ref.read(selectionProvider).selectedItems;
    ref.read(selectionProvider.notifier).clear();
    if (items.isEmpty) return;

    final tmpDir = await getTemporaryDirectory();
    int saved = 0;

    for (final item in items) {
      try {
        final ext = item.isVideo ? '.mp4' : '.jpg';
        final safeName = item.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');

        if (item.isLocal || item.isWindows) {
          // Fichier local : déjà sur l'appareil, rien à télécharger
          continue;
        } else {
          final tmp = '${tmpDir.path}/$safeName$ext';
          await Dio().download(api.getDownloadUrl(item.serverItem!.id), tmp);

          if (Platform.isAndroid) {
            final mediaStore = MediaStore();
            MediaStore.appFolder = 'JellyPics';
            await mediaStore.saveFile(
              tempFilePath: tmp,
              dirType: DirType.download,
              dirName: DirName.download,
            );
          } else {
            final dl = await getDownloadsDirectory();
            File(tmp).copySync('${dl?.path ?? tmpDir.path}/$safeName$ext');
          }
          saved++;
        }
      } catch (_) {}
    }

    if (context.mounted) {
      final s = ref.read(stringsProvider);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(saved > 0
            ? s.savedNFilesInDownloads(saved)
            : s.noFilesDownloaded),
        behavior: SnackBarBehavior.floating));
    }
  }

  Future<void> _shareAll(BuildContext context, WidgetRef ref) async {
    final api = ref.read(jellyfinApiServiceProvider);
    final items = ref.read(selectionProvider).selectedItems;
    ref.read(selectionProvider.notifier).clear();
    final tmpDir = await getTemporaryDirectory();
    final xFiles = <XFile>[];

    for (final item in items) {
      try {
        if (item.isWindows) {
          xFiles.add(XFile(item.windowsPath!));
        } else if (item.isLocal) {
          final file = await item.localItem!.originFile;
          if (file != null) xFiles.add(XFile(file.path));
        } else {
          final ext = item.isVideo ? '.mp4' : '.jpg';
          final filePath = '${tmpDir.path}/${item.id}$ext';
          await Dio().download(api.getDownloadUrl(item.serverItem!.id), filePath);
          xFiles.add(XFile(filePath));
        }
      } catch (_) {}
    }
    if (xFiles.isNotEmpty && context.mounted) await Share.shareXFiles(xFiles);
  }
}

// ---------------------------------------------------------------------------
// Sélecteur de dossier Jellyfin pour l'import
// ---------------------------------------------------------------------------

/// Sélecteur de dossier basé sur les endpoints filesystem du plugin JellyPics.
/// Charge les bibliothèques via GET /Plugins/JellyPics/Libraries,
/// puis navigue dans les sous-dossiers via GET /Plugins/JellyPics/Folders?path=...
class _FolderPickerSheet extends ConsumerStatefulWidget {
  final dynamic api; // JellyfinApiService
  const _FolderPickerSheet({required this.api});

  @override
  ConsumerState<_FolderPickerSheet> createState() => _FolderPickerSheetState();
}

class _FolderPickerSheetState extends ConsumerState<_FolderPickerSheet> {
  // Pile de navigation : chaque entrée = {name, path}
  final List<_FolderEntry> _breadcrumb = [];
  late String _currentName;
  String? _currentPath; // null = racine (liste des bibliothèques)
  List<_FolderEntry>? _items;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _currentName = ref.read(stringsProvider).libraries;
    _loadLibraries();
  }

  /// Charge la liste des bibliothèques photo/vidéo via le plugin
  Future<void> _loadLibraries() async {
    setState(() { _loading = true; _items = null; _error = null; });
    try {
      final baseUrl = widget.api.config.baseUrl as String;
      final token  = widget.api.config.accessToken as String;
      final resp = await Dio().get(
        '$baseUrl/Plugins/JellyPics/Libraries',
        options: Options(
          validateStatus: (s) => s != null,
          headers: {'X-Emby-Authorization': 'MediaBrowser Token="$token"'},
        ),
      );
      if (resp.statusCode == 200) {
        final libs = (resp.data as List).cast<Map<String, dynamic>>();
        // Filtre : uniquement les médiathèques photo/vidéo
        final photoLibs = libs.where((lib) {
          final ct = ((lib['collectionType'] as String?) ?? '').toLowerCase();
          return ct == 'homevideos' || ct == 'photos' || ct.isEmpty;
        }).toList();
        final entries = <_FolderEntry>[];
        for (final lib in photoLibs) {
          final paths = (lib['paths'] as List?)?.cast<String>() ?? [];
          for (final p in paths) {
            entries.add(_FolderEntry(name: lib['name'] as String? ?? p, path: p));
          }
        }
        setState(() { _items = entries; _loading = false; });
      } else {
        final s = ref.read(stringsProvider);
        setState(() {
          _error = s.pluginNotInstalled(resp.statusCode!);
          _loading = false;
        });
      }
    } catch (e) {
      final s = ref.read(stringsProvider);
      setState(() { _error = s.networkErrorMsg(e.toString()); _loading = false; });
    }
  }

  /// Charge les sous-dossiers d'un chemin physique via le plugin
  Future<void> _loadSubfolders(String path, String name) async {
    setState(() { _loading = true; _items = null; _error = null; });
    _breadcrumb.add(_FolderEntry(name: _currentName, path: _currentPath ?? ''));
    _currentName = name;
    _currentPath = path;
    try {
      final baseUrl = widget.api.config.baseUrl as String;
      final token  = widget.api.config.accessToken as String;
      final resp = await Dio().get(
        '$baseUrl/Plugins/JellyPics/Folders',
        queryParameters: {'path': path},
        options: Options(
          validateStatus: (s) => s != null,
          headers: {'X-Emby-Authorization': 'MediaBrowser Token="$token"'},
        ),
      );
      if (resp.statusCode == 200) {
        final dirs = (resp.data as List).cast<Map<String, dynamic>>();
        final entries = dirs.map((d) => _FolderEntry(
          name: d['name'] as String? ?? '',
          path: d['fullPath'] as String? ?? '',
          hasChildren: d['hasChildren'] as bool? ?? false,
        )).toList();
        setState(() { _items = entries; _loading = false; });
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
    _currentName = prev.name;
    _currentPath = prev.path.isEmpty ? null : prev.path;
    if (_currentPath == null) {
      _loadLibraries();
    } else {
      _loadSubfolders(_currentPath!, _currentName);
      // Restaure le nom de la page précédente
      _currentName = prev.name;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      minChildSize: 0.4,
      expand: false,
      builder: (ctx, scrollCtrl) => Column(children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
          child: Row(children: [
            if (_breadcrumb.isNotEmpty)
              IconButton(icon: const Icon(Icons.arrow_back), onPressed: _goBack),
            Expanded(child: Text(_currentName,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            if (_currentPath != null)
              TextButton.icon(
                icon: const Icon(Icons.cloud_upload_outlined, size: 18),
                label: Text(s.importHere),
                onPressed: () => Navigator.pop(context, _currentPath),
              ),
          ]),
        ),
        const Divider(height: 1),
        // Contenu
        Expanded(child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.error_outline, color: colors.error, size: 40),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center,
                        style: TextStyle(color: colors.error, fontSize: 13)),
                  ]),
                )
              : _items == null || _items!.isEmpty
                  ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.folder_open_outlined, size: 48,
                          color: colors.onSurface.withOpacity(0.2)),
                      const SizedBox(height: 8),
                      Text(s.noSubfolders,
                          style: TextStyle(color: colors.onSurface.withOpacity(0.4))),
                      if (_currentPath != null) ...[
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          icon: const Icon(Icons.cloud_upload_outlined),
                          label: Text(s.importInThisFolder),
                          onPressed: () => Navigator.pop(context, _currentPath),
                        ),
                      ],
                    ]))
                  : ListView.builder(
                      controller: scrollCtrl,
                      itemCount: _items!.length,
                      itemBuilder: (_, i) {
                        final f = _items![i];
                        return ListTile(
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(f.name),
                          trailing: f.hasChildren
                              ? const Icon(Icons.chevron_right, size: 18)
                              : null,
                          onTap: () => _loadSubfolders(f.path, f.name),
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}

class _FolderEntry {
  final String name;
  final String path;
  final bool hasChildren;
  const _FolderEntry({required this.name, required this.path, this.hasChildren = true});
}

// ---------------------------------------------------------------------------
// Header de mois (version unifiée)
// ---------------------------------------------------------------------------

class _UnifiedMonthHeader extends ConsumerWidget {
  final _UnifiedGroup group;
  const _UnifiedMonthHeader({required this.group});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final langCode = ref.watch(languageProvider).valueOrNull?.languageCode ?? 'fr';
    final colors = Theme.of(context).colorScheme;
    return SliverToBoxAdapter(
      child: Container(
        height: 40, color: colors.surface,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.centerLeft,
        child: Row(children: [
          Text(monthLabel(group.month, langCode),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.onSurface)),
          const SizedBox(width: 8),
          Text('${group.items.length}',
              style: TextStyle(fontSize: 13, color: colors.onSurface.withOpacity(0.45))),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Grille unifiée (serveur + local)
// ---------------------------------------------------------------------------

class _UnifiedMediaGrid extends ConsumerWidget {
  final _UnifiedGroup group;
  final List<UnifiedMediaItem> allItems;
  const _UnifiedMediaGrid({required this.group, required this.allItems});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(_filterProvider);
    final selection = ref.watch(selectionProvider);

    final filtered = group.items.where((item) {
      if (filter == _MediaFilter.photo) return item.isPhoto;
      if (filter == _MediaFilter.video) return item.isVideo;
      return true;
    }).toList();

    if (filtered.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());

    final width = MediaQuery.sizeOf(context).width;
    final cols = width > 1200 ? 6 : width > 800 ? 5 : width > 600 ? 4 : 3;

    return SliverGrid(
      delegate: SliverChildBuilderDelegate(
        (context, index) {
          final item = filtered[index];
          final isSelected = selection.isSelected(item.id);
          return GestureDetector(
            onTap: () {
              if (selection.isSelecting) {
                ref.read(selectionProvider.notifier).toggle(item);
              } else {
                final globalIdx = allItems.indexWhere((i) => i.id == item.id);
                context.push('/viewer', extra: ViewerArgs(
                    items: allItems, initialIndex: globalIdx < 0 ? 0 : globalIdx));
              }
            },
            onLongPress: () {
              if (!selection.isSelecting) ref.read(selectionProvider.notifier).startSelection(item);
            },
            child: Stack(fit: StackFit.expand, children: [
              item.isServer
                  ? _ServerThumb(item: item.serverItem!)
                  : item.isWindows
                      ? _WindowsThumb(filePath: item.windowsPath!)
                      : _LocalThumb(asset: item.localItem!),
              if (selection.isSelecting)
                Positioned.fill(child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  color: isSelected ? Colors.blue.withOpacity(0.35) : Colors.black.withOpacity(0.1),
                )),
              if (selection.isSelecting)
                Positioned(top: 6, left: 6,
                  child: AnimatedScale(scale: isSelected ? 1.0 : 0.85,
                    duration: const Duration(milliseconds: 150),
                    child: Container(width: 24, height: 24,
                      decoration: BoxDecoration(shape: BoxShape.circle,
                        color: isSelected ? Colors.blue : Colors.white.withOpacity(0.8),
                        border: Border.all(color: isSelected ? Colors.blue : Colors.grey, width: 2)),
                      child: isSelected ? const Icon(Icons.check, color: Colors.white, size: 14) : null,
                    ),
                  ),
                ),
              Positioned(bottom: 6, left: 6,
                child: Container(padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: Colors.black.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(5)),
                  child: Icon(item.isServer ? Icons.cloud_rounded : Icons.smartphone_rounded,
                      color: Colors.white, size: 13),
                ),
              ),
            ]),
          );
        },
        childCount: filtered.length,

      ),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols, mainAxisSpacing: 2, crossAxisSpacing: 2),
    );
  }
}

// ---------------------------------------------------------------------------
// Thumbnail serveur inline
// ---------------------------------------------------------------------------

class _ServerThumb extends ConsumerWidget {
  final JellyfinItem item;
  const _ServerThumb({required this.item});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(jellyfinApiServiceProvider);
    final thumbUrl = api.getThumbnailUrl(itemId: item.id, maxWidth: 300, maxHeight: 300, quality: 85);
    return Stack(fit: StackFit.expand, children: [
      CachedNetworkImage(
        imageUrl: thumbUrl,
        httpHeaders: {'X-Emby-Authorization': api.config.authHeader},
        fit: BoxFit.cover,
        placeholder: (_, __) => ColoredBox(color: Theme.of(context).colorScheme.surfaceContainerHighest),
        errorWidget: (_, __, ___) => ColoredBox(
            color: Theme.of(context).colorScheme.errorContainer,
            child: const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white38))),
      ),
      if (item.isVideo)
        Positioned(bottom: 4, right: 4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(color: Colors.black.withOpacity(0.65), borderRadius: BorderRadius.circular(4)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 12),
              if (item.duration != null) ...[
                const SizedBox(width: 2),
                Text('${item.duration!.inMinutes}:${(item.duration!.inSeconds % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Widgets filter / états
// ---------------------------------------------------------------------------

class _FilterTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _FilterTile({required this.label, required this.icon, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: Icon(icon, color: selected ? colors.primary : colors.onSurface.withOpacity(0.6)),
      title: Text(label),
      trailing: selected ? Icon(Icons.check_rounded, color: colors.primary) : null,
      onTap: onTap,
    );
  }
}

class _LoadingView extends ConsumerStatefulWidget {
  const _LoadingView();
  @override
  ConsumerState<_LoadingView> createState() => _LoadingViewState();
}

class _LoadingViewState extends ConsumerState<_LoadingView> {
  Timer? _timer;
  int _elapsed = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1),
        (_) { if (mounted) setState(() => _elapsed++); });
  }

  @override
  void dispose() { _timer?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final excludedCount = ref.watch(excludedCountProvider);
    final exclusionAsync = ref.watch(expandedExclusionProvider);
    final progress = ref.watch(exclusionProgressProvider);
    final isComputing = exclusionAsync.isLoading && excludedCount > 0 && progress.total > 0;
    final colors = Theme.of(context).colorScheme;

    final pct = isComputing && progress.total > 0
        ? (progress.ratio * 100).toInt()
        : null;

    // Estimation temps restant (basée sur la progression)
    String? eta;
    final s = ref.watch(stringsProvider);

    if (isComputing && pct != null && pct > 5 && _elapsed > 2) {
      final totalEstimated = _elapsed * 100 ~/ pct;
      final remaining = totalEstimated - _elapsed;
      if (remaining > 0) {
        eta = remaining < 60
            ? s.etaSeconds(remaining)
            : s.etaMinutes(remaining ~/ 60, remaining % 60);
      }
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(
            value: pct != null ? pct / 100 : null,
            strokeWidth: 3,
          ),
          const SizedBox(height: 16),
          Text(
            isComputing
                ? pct != null
                    ? s.analyzingExcludedFoldersPct(pct)
                    : s.analyzingExcludedFolders
                : s.loadingLibrary,
            style: TextStyle(
                fontWeight: FontWeight.w500,
                color: colors.onSurface.withOpacity(0.7)),
          ),
          if (isComputing && progress.total > 0) ...[
            const SizedBox(height: 6),
            Text(progress.label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12,
                    color: colors.onSurface.withOpacity(0.45))),
          ],
          if (eta != null) ...[
            const SizedBox(height: 4),
            Text(eta,
                style: TextStyle(fontSize: 12, color: colors.primary)),
          ],
          if (!isComputing && _elapsed > 10) ...[
            const SizedBox(height: 8),
            Text(s.loadingInProgress(_elapsed),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12,
                    color: colors.onSurface.withOpacity(0.35))),
          ],
        ]),
      ),
    );
  }
}

class _ErrorView extends ConsumerWidget {
  final String error;
  const _ErrorView({required this.error});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Center(
      child: Padding(padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.cloud_off_rounded, size: 48, color: Theme.of(context).colorScheme.error.withOpacity(0.6)),
          const SizedBox(height: 16),
          Text(s.cannotLoadLibrary, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(error, style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(0.5), fontSize: 12), textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}

class _EndOfLibrary extends ConsumerWidget {
  const _EndOfLibrary();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(stringsProvider);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(child: Text(s.allMediaLoaded,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withOpacity(0.35), fontSize: 13))),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _ActionBtn({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }
}

// ---------------------------------------------------------------------------
// Thumbnail pour asset local (photo du téléphone)
// ---------------------------------------------------------------------------


// Thumbnail Windows : charge directement depuis le chemin fichier
class _WindowsThumb extends StatelessWidget {
  final String filePath;
  const _WindowsThumb({required this.filePath});

  bool get _isVideo {
    final ext = filePath.split('.').last.toLowerCase();
    return {'mp4','mov','avi','mkv','wmv','webm','m4v','ts','mts'}.contains(ext);
  }

  @override
  Widget build(BuildContext context) {
    if (_isVideo) {
      return ColoredBox(
        color: Colors.black87,
        child: Center(child: Icon(Icons.play_circle_outline_rounded,
            color: Colors.white54, size: 36)),
      );
    }
    return Image.file(
      File(filePath),
      fit: BoxFit.cover,
      cacheWidth: 300,
      errorBuilder: (_, __, ___) => ColoredBox(
        color: Theme.of(context).colorScheme.errorContainer,
        child: const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white38)),
      ),
    );
  }
}

class _LocalThumb extends StatelessWidget {
  final AssetEntity asset;
  const _LocalThumb({required this.asset});

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      // Sur Windows, photo_manager ne génère pas de thumbnails natifs →
      // on charge directement le fichier via son chemin (l'id EST le chemin)
      Platform.isWindows
          ? _WindowsThumb(filePath: asset.id)
          : AssetEntityImage(
              asset,
              isOriginal: false,
              thumbnailSize: const ThumbnailSize(300, 300),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => ColoredBox(
                color: Theme.of(context).colorScheme.errorContainer,
                child: const Center(child: Icon(Icons.broken_image_outlined, color: Colors.white38)),
              ),
            ),
      if (asset.type == AssetType.video)
        Positioned(
          bottom: 4, right: 4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.65),
                borderRadius: BorderRadius.circular(4)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 12),
              if (asset.videoDuration.inSeconds > 0) ...[
                const SizedBox(width: 2),
                Text(_fmt(asset.videoDuration),
                    style: const TextStyle(
                        color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        ),
    ]);
  }

  static String _fmt(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }
}



// ---------------------------------------------------------------------------
// Dialog confirmation import avec option suppression
// ---------------------------------------------------------------------------

class _ImportConfirmDialog extends ConsumerStatefulWidget {
  final int count;
  final String? targetPath;
  final void Function(bool deleteAfter) onConfirm;
  final VoidCallback onCancel;
  const _ImportConfirmDialog({
    required this.count, this.targetPath, required this.onConfirm, required this.onCancel});
  @override
  ConsumerState<_ImportConfirmDialog> createState() => _ImportConfirmDialogState();
}

class _ImportConfirmDialogState extends ConsumerState<_ImportConfirmDialog> {
  bool _deleteAfter = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);
    return AlertDialog(
      title: Text(s.uploadToServer),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(s.importFileCount(widget.count)),
        if (widget.targetPath != null) ...[
          const SizedBox(height: 4),
          Text('→ ${widget.targetPath}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ] else ...[
          const SizedBox(height: 4),
          Text('→ ${s.defaultFolderPlugin}',
              style: const TextStyle(fontSize: 12)),
        ],
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: colors.outline.withOpacity(0.3)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: CheckboxListTile(
            value: _deleteAfter,
            onChanged: (v) => setState(() => _deleteAfter = v ?? false),
            title: Text(s.deleteAfterImport,
                style: const TextStyle(fontSize: 13)),
            subtitle: Text(s.afterSuccessfulImport,
                style: const TextStyle(fontSize: 11)),
            secondary: Icon(Icons.delete_forever_outlined,
                color: _deleteAfter ? colors.error : colors.onSurface.withOpacity(0.4),
                size: 20),
            controlAffinity: ListTileControlAffinity.trailing,
            dense: true,
          ),
        ),
      ]),
      actions: [
        TextButton(onPressed: widget.onCancel, child: Text(s.cancel)),
        FilledButton(
          onPressed: () => widget.onConfirm(_deleteAfter),
          child: Text(s.import),
        ),
      ],
    );
  }
}
