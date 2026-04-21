// lib/features/albums/album_detail_screen.dart

import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:media_store_plus/media_store_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/api/jellyfin_models.dart';
import '../../core/api/jellyfin_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/media/unified_media_item.dart';
import '../viewer/viewer_screen.dart';
import '../timeline/widgets/media_thumbnail.dart';
import 'pinned_folders_notifier.dart';

// ---------------------------------------------------------------------------
// État
// ---------------------------------------------------------------------------

class AlbumDetailState {
  final List<JellyfinItem> folders;
  final List<JellyfinItem> items;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMoreItems;
  final int totalItemCount;
  final String? error;

  const AlbumDetailState({
    this.folders = const [],
    this.items = const [],
    this.isLoading = true,
    this.isLoadingMore = false,
    this.hasMoreItems = true,
    this.totalItemCount = 0,
    this.error,
  });

  AlbumDetailState copyWith({
    List<JellyfinItem>? folders,
    List<JellyfinItem>? items,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMoreItems,
    int? totalItemCount,
    String? error,
  }) =>
      AlbumDetailState(
        folders: folders ?? this.folders,
        items: items ?? this.items,
        isLoading: isLoading ?? this.isLoading,
        isLoadingMore: isLoadingMore ?? this.isLoadingMore,
        hasMoreItems: hasMoreItems ?? this.hasMoreItems,
        totalItemCount: totalItemCount ?? this.totalItemCount,
        error: error,
      );
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class AlbumDetailNotifier extends FamilyNotifier<AlbumDetailState, String> {
  static const int _pageSize = 200;

  @override
  AlbumDetailState build(String folderId) {
    Future.microtask(_load);
    return const AlbumDetailState();
  }

  Future<void> _load() async {
    final api = ref.read(jellyfinApiServiceProvider);
    try {
      // Utilise getAllFolderChildren avec pagination automatique
      // pour ne rater aucun dossier même dans les grandes arborescences
      final all = await api.getAllFolderChildren(parentId: arg);

      final folders = all.where((i) => i.isFolder).toList();
      final mediaItems = all.where((i) => !i.isFolder).toList();

      if (mediaItems.length < 500) {
        state = AlbumDetailState(
          folders: folders,
          items: mediaItems,
          isLoading: false,
          hasMoreItems: false,
          totalItemCount: mediaItems.length,
        );
      } else {
        // Beaucoup d'items — pagine séparément
        final itemsResult = await api.getAlbumItems(
          folderId: arg,
          limit: _pageSize,
          recursive: false,
        );
        state = AlbumDetailState(
          folders: folders,
          items: itemsResult.items.where((i) => !i.isFolder).toList(),
          isLoading: false,
          hasMoreItems: itemsResult.hasMore,
          totalItemCount: itemsResult.totalCount,
        );
      }
    } catch (e) {
      state = AlbumDetailState(isLoading: false, error: e.toString());
    }
  }

  Future<void> loadMore() async {
    if (state.isLoadingMore || !state.hasMoreItems) return;
    state = state.copyWith(isLoadingMore: true);
    try {
      final api = ref.read(jellyfinApiServiceProvider);
      final result = await api.getAlbumItems(
        folderId: arg,
        startIndex: state.items.length,
        limit: _pageSize,
        recursive: false,
      );
      state = state.copyWith(
        items: [
          ...state.items,
          ...result.items.where((i) => !i.isFolder)
        ],
        isLoadingMore: false,
        hasMoreItems: result.hasMore,
      );
    } catch (e) {
      state = state.copyWith(isLoadingMore: false, error: e.toString());
    }
  }
}

final albumDetailProvider =
    NotifierProvider.family<AlbumDetailNotifier, AlbumDetailState, String>(
        AlbumDetailNotifier.new);

// ---------------------------------------------------------------------------
// Écran
// ---------------------------------------------------------------------------

class AlbumDetailScreen extends ConsumerStatefulWidget {
  final String folderId;
  final String folderName;

  const AlbumDetailScreen(
      {super.key, required this.folderId, required this.folderName});

  @override
  ConsumerState<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends ConsumerState<AlbumDetailScreen> {
  final _scrollController = ScrollController();
  final Set<String> _selectedIds = {};

  bool get _isSelecting => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 600) {
      ref.read(albumDetailProvider(widget.folderId).notifier).loadMore();
    }
  }

  void _toggleItem(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _selectAll(List<JellyfinItem> items) {
    setState(() {
      _selectedIds.clear();
      _selectedIds.addAll(items.map((i) => i.id));
    });
  }

  void _clearSelection() {
    setState(() => _selectedIds.clear());
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  Future<void> _download(BuildContext context, List<JellyfinItem> allItems) async {
    final api = ref.read(jellyfinApiServiceProvider);
    final selected = allItems.where((i) => _selectedIds.contains(i.id)).toList();
    _clearSelection();

    final tmpDir = await getTemporaryDirectory();
    int saved = 0;

    for (final item in selected) {
      try {
        final ext = item.isVideo ? '.mp4' : '.jpg';
        final safeName = item.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
        final tmp = '${tmpDir.path}/$safeName$ext';
        await Dio().download(api.getDownloadUrl(item.id), tmp);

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
      } catch (_) {}
    }

    if (context.mounted) {
      final s = ref.read(stringsProvider);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(saved > 0
            ? s.savedNFilesInDownloads(saved)
            : s.noFilesDownloaded),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  Future<void> _share(BuildContext context, List<JellyfinItem> allItems) async {
    final api = ref.read(jellyfinApiServiceProvider);
    final selected = allItems.where((i) => _selectedIds.contains(i.id)).toList();
    _clearSelection();

    final tmpDir = await getTemporaryDirectory();
    final xFiles = <XFile>[];

    for (final item in selected) {
      try {
        final ext = item.isVideo ? '.mp4' : '.jpg';
        final filePath = '${tmpDir.path}/${item.id}$ext';
        await Dio().download(api.getDownloadUrl(item.id), filePath);
        xFiles.add(XFile(filePath));
      } catch (_) {}
    }

    if (xFiles.isNotEmpty && context.mounted) await Share.shareXFiles(xFiles);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(albumDetailProvider(widget.folderId));
    final api = ref.read(jellyfinApiServiceProvider);
    final s = ref.watch(stringsProvider);
    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount =
        width > 1200 ? 6 : width > 800 ? 5 : width > 600 ? 4 : 3;
    final colors = Theme.of(context).colorScheme;

    return PopScope(
      // Intercepte le retour arrière pour sortir du mode sélection d'abord
      canPop: !_isSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSelection();
      },
      child: Scaffold(
        body: CustomScrollView(
          controller: _scrollController,
          slivers: [
            // ── AppBar ──────────────────────────────────────────────────
            _isSelecting
                ? _SelectionAppBar(
                    count: _selectedIds.length,
                    total: state.items.length,
                    onSelectAll: () => _selectAll(state.items),
                    onClear: _clearSelection,
                  )
                : SliverAppBar(
                    floating: true,
                    snap: true,
                    leading: IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => context.pop(),
                    ),
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.folderName,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 18)),
                        if (!state.isLoading)
                          Text(
                            [
                              if (state.folders.isNotEmpty)
                                s.foldersCount(state.folders.length),
                              if (state.totalItemCount > 0)
                                s.filesCount(state.totalItemCount),
                            ].join(' · '),
                            style: TextStyle(
                                fontSize: 12,
                                color: colors.onSurface.withValues(alpha: 0.5)),
                          ),
                      ],
                    ),
                  ),

            // ── États ───────────────────────────────────────────────────
            if (state.isLoading)
              const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()))
            else if (state.error != null &&
                state.folders.isEmpty &&
                state.items.isEmpty)
              SliverFillRemaining(
                  child: Center(
                      child: Text(s.errorColon(state.error!),
                          style: TextStyle(color: colors.error))))
            else if (state.folders.isEmpty && state.items.isEmpty)
              SliverFillRemaining(
                child: Center(
                    child: Text(s.emptyFolder,
                        style: const TextStyle(color: Colors.grey))),
              )
            else ...[
              // ── Sous-dossiers ──────────────────────────────────────
              if (state.folders.isNotEmpty) ...[
                if (state.items.isNotEmpty)
                  _SectionHeader(s.foldersSection(state.folders.length)),
                _SubfoldersGrid(folders: state.folders, api: api),
              ],

              // ── Items ──────────────────────────────────────────────
              if (state.items.isNotEmpty) ...[
                if (state.folders.isNotEmpty)
                  _SectionHeader(s.filesSection(state.totalItemCount)),
                SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final item = state.items[index];
                      final isSelected = _selectedIds.contains(item.id);

                      return GestureDetector(
                        onLongPress: () {
                          if (!_isSelecting) _toggleItem(item.id);
                        },
                        onTap: () {
                          if (_isSelecting) {
                            _toggleItem(item.id);
                          } else {
                            context.push('/viewer',
                                extra: ViewerArgs(
                                    items: state.items
                                        .map((i) => UnifiedMediaItem.server(i))
                                        .toList(),
                                    initialIndex: index));
                          }
                        },
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            MediaThumbnail(item: item),
                            // Overlay de sélection
                            if (_isSelecting)
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 150),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? colors.primary.withValues(alpha: 0.35)
                                      : Colors.black.withValues(alpha: 0.08),
                                  border: isSelected
                                      ? Border.all(
                                          color: colors.primary, width: 2.5)
                                      : null,
                                ),
                              ),
                            if (_isSelecting)
                              Positioned(
                                top: 6,
                                left: 6,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isSelected
                                        ? colors.primary
                                        : Colors.black.withValues(alpha: 0.35),
                                    border: Border.all(
                                      color: isSelected
                                          ? colors.primary
                                          : Colors.white.withValues(alpha: 0.7),
                                      width: 1.5,
                                    ),
                                  ),
                                  child: isSelected
                                      ? Icon(Icons.check,
                                          size: 13, color: colors.onPrimary)
                                      : null,
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                    childCount: state.items.length,
                  ),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    mainAxisSpacing: 2,
                    crossAxisSpacing: 2,
                  ),
                ),
              ],

              if (state.isLoadingMore)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                ),

              // Espace pour la barre d'actions quand en mode sélection
              SliverToBoxAdapter(
                  child: SizedBox(height: _isSelecting ? 80 : 32)),
            ],
          ],
        ),

        // ── Barre d'actions de sélection ──────────────────────────────
        bottomNavigationBar: _isSelecting
            ? _ActionBar(
                count: _selectedIds.length,
                onDownload: () => _download(context, state.items),
                onShare: () => _share(context, state.items),
                onCancel: _clearSelection,
              )
            : null,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// AppBar de sélection
// ---------------------------------------------------------------------------

class _SelectionAppBar extends ConsumerWidget {
  final int count;
  final int total;
  final VoidCallback onSelectAll;
  final VoidCallback onClear;

  const _SelectionAppBar({
    required this.count,
    required this.total,
    required this.onSelectAll,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);
    final allSelected = count == total && total > 0;

    return SliverAppBar(
      floating: true,
      snap: true,
      backgroundColor: colors.primaryContainer,
      surfaceTintColor: Colors.transparent,
      leading: IconButton(
        icon: const Icon(Icons.close),
        onPressed: onClear,
      ),
      title: Text(s.selectedCount(count)),
      actions: [
        TextButton(
          onPressed: allSelected ? onClear : onSelectAll,
          child: Text(allSelected ? s.none : s.selectAll),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Barre d'actions bas de page
// ---------------------------------------------------------------------------

class _ActionBar extends ConsumerWidget {
  final int count;
  final VoidCallback onDownload;
  final VoidCallback onShare;
  final VoidCallback onCancel;

  const _ActionBar({
    required this.count,
    required this.onDownload,
    required this.onShare,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);

    return Container(
      color: colors.surface,
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).padding.bottom + 4,
          left: 4,
          right: 4,
          top: 4),
      child: Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
        _Btn(
          icon: Icons.download_outlined,
          label: s.download,
          onTap: onDownload,
        ),
        _Btn(
          icon: Icons.share_outlined,
          label: s.share,
          onTap: onShare,
        ),
        _Btn(
          icon: Icons.close,
          label: s.cancel,
          onTap: onCancel,
        ),
      ]),
    );
  }
}

class _Btn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _Btn({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: colors.onSurface,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 22),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 11)),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Widgets helper
// ---------------------------------------------------------------------------

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(title,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.5))),
      ),
    );
  }
}

class _SubfoldersGrid extends ConsumerWidget {
  final List<JellyfinItem> folders;
  final dynamic api;
  const _SubfoldersGrid({required this.folders, required this.api});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width > 900 ? 5 : width > 600 ? 4 : 3;
    final colors = Theme.of(context).colorScheme;
    final pinnedIds = ref.watch(pinnedFoldersProvider).valueOrNull
            ?.map((p) => p.id)
            .toSet() ??
        {};

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final folder = folders[index];
            final thumbUrl = folder.hasPrimaryImage
                ? api.getThumbnailUrl(
                    itemId: folder.id, maxWidth: 300, maxHeight: 300)
                : null;
            final isPinned = pinnedIds.contains(folder.id);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        onTap: () => context.push(
                          '/albums/${folder.id}?name=${Uri.encodeComponent(folder.name)}',
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: thumbUrl != null
                              ? CachedNetworkImage(
                                  imageUrl: thumbUrl,
                                  httpHeaders: {
                                    'X-Emby-Authorization':
                                        api.config.authHeader
                                  },
                                  fit: BoxFit.cover,
                                  width: double.infinity,
                                  placeholder: (_, __) => _FolderIcon(colors),
                                  errorWidget: (_, __, ___) =>
                                      _FolderIcon(colors),
                                )
                              : _FolderIcon(colors),
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: GestureDetector(
                          onTap: () => ref
                              .read(pinnedFoldersProvider.notifier)
                              .toggle(folder.id, folder.name),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isPinned
                                  ? colors.primary
                                  : Colors.black.withValues(alpha: 0.35),
                              border: Border.all(
                                color: isPinned
                                    ? colors.primary
                                    : Colors.white.withValues(alpha: 0.4),
                                width: 1,
                              ),
                            ),
                            child: Center(
                              child: Icon(
                                isPinned
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                                size: 13,
                                color:
                                    isPinned ? colors.onPrimary : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                GestureDetector(
                  onTap: () => context.push(
                    '/albums/${folder.id}?name=${Uri.encodeComponent(folder.name)}',
                  ),
                  child: Text(folder.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w500)),
                ),
              ],
            );
          },
          childCount: folders.length,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.0,
        ),
      ),
    );
  }
}

class _FolderIcon extends StatelessWidget {
  final ColorScheme colors;
  const _FolderIcon(this.colors);
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: colors.surfaceContainerHighest,
        child: const Center(
            child: Icon(Icons.folder_outlined,
                color: Colors.white38, size: 32)),
      );
}
