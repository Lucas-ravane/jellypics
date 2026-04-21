// lib/features/albums/albums_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../core/api/jellyfin_models.dart';
import '../../core/api/jellyfin_providers.dart';
import '../../core/l10n/app_strings.dart';
import 'pinned_folders_notifier.dart';

// ---------------------------------------------------------------------------
// Provider dossiers racine
// ---------------------------------------------------------------------------

final rootFoldersProvider = FutureProvider<List<JellyfinItem>>((ref) async {
  final api = ref.read(jellyfinApiServiceProvider);
  final libs = await api.getLibraries();
  return libs
      .map((lib) => JellyfinItem(
            id: lib.id,
            name: lib.name,
            type: JellyfinItemType.folder,
            hasPrimaryImage: false,
          ))
      .toList();
});

// ---------------------------------------------------------------------------
// Écran Albums
// ---------------------------------------------------------------------------

class AlbumsScreen extends ConsumerWidget {
  const AlbumsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foldersAsync = ref.watch(rootFoldersProvider);
    final pinnedAsync = ref.watch(pinnedFoldersProvider);
    final s = ref.watch(stringsProvider);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            snap: true,
            title: Text(s.albums,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 22)),
            backgroundColor: colors.surface,
            surfaceTintColor: Colors.transparent,
            actions: [
              IconButton(
                icon: Icon(Icons.headset_mic_outlined,
                    color: colors.onSurface.withOpacity(0.5)),
                tooltip: s.support,
                onPressed: () => context.push('/support'),
              ),
            ],
          ),
          foldersAsync.when(
            loading: () => const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator())),
            error: (e, _) =>
                SliverFillRemaining(child: Center(child: Text('$e'))),
            data: (folders) {
              final pinned = pinnedAsync.valueOrNull ?? [];
              final pinnedIds = pinned.map((p) => p.id).toSet();

              // Tri alphabétique par défaut
              final sorted = List<JellyfinItem>.from(folders)
                ..sort((a, b) => a.name.compareTo(b.name));

              final pinnedItems = pinned.map((p) {
                final rootMatch = folders.cast<JellyfinItem?>()
                    .firstWhere((f) => f?.id == p.id, orElse: () => null);
                return rootMatch ??
                    JellyfinItem(
                      id: p.id,
                      name: p.name,
                      type: JellyfinItemType.folder,
                    );
              }).toList();

              return SliverList(
                delegate: SliverChildListDelegate([
                  if (pinnedItems.isNotEmpty) ...[
                    _SectionLabel(label: s.pinnedFolders),
                    _AlbumsWrap(folders: pinnedItems, pinnedIds: pinnedIds),
                    const SizedBox(height: 8),
                  ],
                  if (pinnedItems.isNotEmpty)
                    _SectionLabel(label: s.allFolders),
                  _AlbumsWrap(folders: sorted, pinnedIds: pinnedIds),
                  const SizedBox(height: 80),
                ]),
              );
            },
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Section label
// ---------------------------------------------------------------------------

class _SectionLabel extends StatelessWidget {
  final String label;
  const _SectionLabel({required this.label});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
            color: Theme.of(context).colorScheme.onSurface.withOpacity(0.45),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// Grille Wrap
// ---------------------------------------------------------------------------

class _AlbumsWrap extends ConsumerWidget {
  final List<JellyfinItem> folders;
  final Set<String> pinnedIds;
  const _AlbumsWrap({required this.folders, required this.pinnedIds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(jellyfinApiServiceProvider);
    final width = MediaQuery.sizeOf(context).width;
    final cols = width > 900 ? 4 : width > 600 ? 3 : 2;
    final itemW = (width - 12.0 * (cols + 1)) / cols;
    final itemH = itemW / 0.85;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: folders.map((folder) {
          final thumbUrl = folder.hasPrimaryImage
              ? api.getThumbnailUrl(
                  itemId: folder.id, maxWidth: 400, maxHeight: 400)
              : null;
          return SizedBox(
            width: itemW,
            height: itemH,
            child: _AlbumCard(
              folder: folder,
              thumbUrl: thumbUrl,
              authHeader: api.config.authHeader,
              isPinned: pinnedIds.contains(folder.id),
              onTap: () => context.push(
                '/albums/${folder.id}?name=${Uri.encodeComponent(folder.name)}',
              ),
              onPinToggle: () => ref
                  .read(pinnedFoldersProvider.notifier)
                  .toggle(folder.id, folder.name),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Carte d'album
// ---------------------------------------------------------------------------

class _AlbumCard extends StatelessWidget {
  final JellyfinItem folder;
  final String? thumbUrl;
  final String authHeader;
  final bool isPinned;
  final VoidCallback onTap;
  final VoidCallback onPinToggle;

  const _AlbumCard({
    required this.folder,
    required this.thumbUrl,
    required this.authHeader,
    required this.isPinned,
    required this.onTap,
    required this.onPinToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onTap: onTap,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: thumbUrl != null
                      ? CachedNetworkImage(
                          imageUrl: thumbUrl!,
                          httpHeaders: {'X-Emby-Authorization': authHeader},
                          fit: BoxFit.cover,
                          placeholder: (_, __) => _Placeholder(colors),
                          errorWidget: (_, __, ___) => _Placeholder(colors),
                        )
                      : _Placeholder(colors),
                ),
              ),
              Positioned(
                top: 6,
                right: 6,
                child: _PinButton(
                    isPinned: isPinned, onTap: onPinToggle, colors: colors),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: onTap,
          child: Text(
            folder.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

class _PinButton extends StatelessWidget {
  final bool isPinned;
  final VoidCallback onTap;
  final ColorScheme colors;
  const _PinButton(
      {required this.isPinned, required this.onTap, required this.colors});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isPinned ? colors.primary : Colors.black.withOpacity(0.35),
            border: Border.all(
              color: isPinned
                  ? colors.primary
                  : Colors.white.withOpacity(0.4),
              width: 1,
            ),
          ),
          child: Center(
            child: Icon(
              isPinned ? Icons.push_pin : Icons.push_pin_outlined,
              size: 14,
              color: isPinned ? colors.onPrimary : Colors.white,
            ),
          ),
        ),
      );
}

class _Placeholder extends StatelessWidget {
  final ColorScheme colors;
  const _Placeholder(this.colors);
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: colors.surfaceContainerHighest,
        child: const Center(
            child:
                Icon(Icons.folder_outlined, color: Colors.white38, size: 40)),
      );
}
