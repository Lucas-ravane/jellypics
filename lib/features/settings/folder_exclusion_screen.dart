// lib/features/settings/folder_exclusion_screen.dart

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import '../../core/api/jellyfin_models.dart';
import '../../core/api/jellyfin_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../local_media/local_media_provider.dart' show getWindowsScanDirectories;
import 'excluded_folders_notifier.dart';

// ─── Provider albums locaux ─────────────────────────────────────────────────

const _kLocalPrefix = '__local__';

final _localAlbumsProvider = FutureProvider<List<AssetPathEntity>>((ref) async {
  if (Platform.isWindows) return []; // géré séparément par _windowsFoldersProvider
  final perm = await PhotoManager.requestPermissionExtend();
  if (!perm.isAuth) return [];
  return PhotoManager.getAssetPathList(
      type: RequestType.common, onlyAll: false);
});

// Windows : dossiers à afficher dans l'écran d'exclusion.
// Structure : [topLevelDir → subDirs contenant des médias]
class _WinFolder {
  final String path;
  final String name;
  final List<_WinFolder> children;
  const _WinFolder({required this.path, required this.name, this.children = const []});
}

final _windowsFoldersProvider = FutureProvider<List<_WinFolder>>((ref) async {
  if (!Platform.isWindows) return [];
  final rootDirs = getWindowsScanDirectories();
  final result = <_WinFolder>[];

  for (final rootDir in rootDirs) {
    // CORRECTION ICI : double backslash
    final rootName = rootDir.path.split('\\').last; 
    final children = <_WinFolder>[];

    // Sous-dossiers immédiats contenant des médias
    try {
      await for (final entity in rootDir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final hasMedia = await _dirHasMedia(entity);
        if (hasMedia) {
          children.add(_WinFolder(
            path: entity.path,
            // CORRECTION ICI : double backslash
            name: entity.path.split('\\').last, 
          ));
        }
      }
    } catch (_) {}

    result.add(_WinFolder(
      path: rootDir.path,
      name: rootName,
      children: children..sort((a, b) => a.name.compareTo(b.name)),
    ));
  }
  return result;
});

Future<bool> _dirHasMedia(Directory dir) async {
  const mediaExts = {
    '.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp', '.heic', '.heif',
    '.mp4', '.mov', '.avi', '.mkv', '.wmv', '.webm', '.m4v',
  };
  try {
    await for (final f in dir.list(recursive: true, followLinks: false)) {
      if (f is! File) continue;
      final ext = '.${f.path.split('.').last.toLowerCase()}';
      if (mediaExts.contains(ext)) return true;
    }
  } catch (_) {}
  return false;
}

// ─── Provider enfants dossier cloud (chargé à la demande seulement) ─────────

final _folderChildrenProvider =
    FutureProvider.family<List<JellyfinItem>, String>((ref, parentId) async {
  final api = ref.read(jellyfinApiServiceProvider);
  final all = await api.getAllFolderChildren(parentId: parentId);
  return all.where((i) => i.isFolder).toList();
});

// ─── Écran principal ────────────────────────────────────────────────────────

class FolderExclusionScreen extends ConsumerWidget {
  const FolderExclusionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libsAsync = ref.watch(librariesProvider);
    final colors = Theme.of(context).colorScheme;
    final s = ref.watch(stringsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.excludedFolders,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: libsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(s.errorColon(e.toString()))),
        data: (libs) => ListView(children: [
          // Info
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.primaryContainer.withOpacity(0.35),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                Icon(Icons.info_outline, color: colors.primary, size: 16),
                const SizedBox(width: 10),
                Expanded(child: Text(
                  s.exclusionInfoShort,
                  style: TextStyle(fontSize: 12,
                      color: colors.onSurface.withOpacity(0.7)),
                )),
              ]),
            ),
          ),

          // ── DOSSIERS CLOUD ──────────────────────────────────────────────
          _SectionLabel(
              icon: Icons.cloud_outlined, label: s.cloudFolders,
              color: colors.primary),

          ...libs.map((lib) => _CloudFolderRow(
            id: lib.id, name: lib.name, ancestorIds: const [], isRoot: true)),

          // ── DOSSIERS LOCAUX (avec parent virtuel "Stockage local") ──────
          _SectionLabel(
              icon: Icons.smartphone_rounded, label: s.localFolders,
              color: colors.secondary),

          if (Platform.isWindows)
            const _WindowsLocalFolders()
          else
            const _LocalStorageRoot(),

          const SizedBox(height: 32),
        ]),
      ),
    );
  }
}

// ─── Label de section ───────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _SectionLabel(
      {required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Row(children: [
      Icon(icon, size: 14, color: color.withOpacity(0.8)),
      const SizedBox(width: 6),
      Text(label,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
              letterSpacing: 0.9, color: color.withOpacity(0.8))),
    ]),
  );
}

// ─── Ligne dossier cloud ────────────────────────────────────────────────────

class _CloudFolderRow extends ConsumerWidget {
  final String id;
  final String name;
  final List<String> ancestorIds;
  final bool isRoot;
  const _CloudFolderRow({required this.id, required this.name,
      required this.ancestorIds, this.isRoot = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(excludedFoldersProvider).valueOrNull as dynamic;
    final excluded = data?.isExcluded(id) as bool? ?? false;
    final partial  = data?.isPartiallyExcluded(id) as bool? ?? false;
    final colors   = Theme.of(context).colorScheme;

    Color bg = excluded ? colors.errorContainer
        : partial ? colors.tertiaryContainer
        : isRoot ? colors.primaryContainer : colors.surfaceContainerHighest;
    Color fg = excluded ? colors.onErrorContainer
        : partial ? colors.onTertiaryContainer
        : isRoot ? colors.onPrimaryContainer : colors.onSurface.withOpacity(0.6);

    return Column(children: [
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        leading: CircleAvatar(radius: 18, backgroundColor: bg,
            child: Icon(Icons.folder_rounded, size: 18, color: fg)),
        title: Text(name,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        subtitle: excluded
            ? Text(ref.watch(stringsProvider).excluded,
                style: TextStyle(fontSize: 12, color: colors.error))
            : partial
                ? Text(ref.watch(stringsProvider).partiallyExcluded,
                    style: TextStyle(fontSize: 12, color: colors.tertiary))
                : null,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Switch(
            value: !excluded,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (_) => ref
                .read(excludedFoldersProvider.notifier)
                .toggle(id, ancestorIds),
          ),
          IconButton(
            icon: Icon(Icons.chevron_right,
                color: colors.onSurface.withOpacity(0.4)),
            onPressed: () => Navigator.push(context, MaterialPageRoute(
                builder: (_) => _CloudSubScreen(
                    parentId: id, parentName: name,
                    ancestorIds: [id, ...ancestorIds]))),
          ),
        ]),
      ),
      const Divider(height: 1, indent: 56),
    ]);
  }
}

// ─── Sous-dossiers cloud ────────────────────────────────────────────────────

class _CloudSubScreen extends ConsumerWidget {
  final String parentId;
  final String parentName;
  final List<String> ancestorIds;
  const _CloudSubScreen({required this.parentId, required this.parentName,
      required this.ancestorIds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foldersAsync = ref.watch(_folderChildrenProvider(parentId));
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(parentName,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18)),
          backgroundColor: colors.surface, elevation: 0),
      body: foldersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(ref.watch(stringsProvider).errorColon(e.toString()))),
        data: (folders) => folders.isEmpty
            ? Center(child: Text(ref.watch(stringsProvider).noSubfolders,
                style: TextStyle(color: colors.onSurface.withOpacity(0.5))))
            : ListView(children: [
                const SizedBox(height: 8),
                ...folders.map((f) => _CloudFolderRow(
                    id: f.id, name: f.name, ancestorIds: ancestorIds)),
                const SizedBox(height: 24),
              ]),
      ),
    );
  }
}

// ─── Racine "Stockage local" ─────────────────────────────────────────────────
// Parent virtuel avec un switch global + chevron pour voir les albums

class _LocalStorageRoot extends ConsumerStatefulWidget {
  const _LocalStorageRoot();
  @override
  ConsumerState<_LocalStorageRoot> createState() => _LocalStorageRootState();
}

class _LocalStorageRootState extends ConsumerState<_LocalStorageRoot> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final albumsAsync = ref.watch(_localAlbumsProvider);
    final data = ref.watch(excludedFoldersProvider).valueOrNull as dynamic;
    final excluded = (data?.excluded as Set<String>?) ?? <String>{};
    final colors = Theme.of(context).colorScheme;

    final albums = albumsAsync.valueOrNull ?? [];

    // Tous les albums locaux sont exclus ?
    final allLocalIds = albums.map((a) => '$_kLocalPrefix${a.id}').toSet();
    final allExcluded = allLocalIds.isNotEmpty &&
        allLocalIds.every((id) => excluded.contains(id));
    final anyExcluded = allLocalIds.any((id) => excluded.contains(id));

    final isPartial = anyExcluded && !allExcluded;

    Color bg = allExcluded ? colors.errorContainer
        : isPartial ? colors.tertiaryContainer
        : colors.primaryContainer;
    Color fg = allExcluded ? colors.onErrorContainer
        : isPartial ? colors.onTertiaryContainer
        : colors.onPrimaryContainer;

    return Column(children: [
      // ── Ligne racine ────────────────────────────────────────────────────
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        leading: CircleAvatar(radius: 18, backgroundColor: bg,
            child: Icon(Icons.smartphone_rounded, size: 18, color: fg)),
        title: Text(ref.watch(stringsProvider).localStorage,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
        subtitle: allExcluded
            ? Text(ref.watch(stringsProvider).allExcluded,
                style: TextStyle(fontSize: 12, color: colors.error))
            : isPartial
                ? Text(ref.watch(stringsProvider).partiallyExcluded,
                    style: TextStyle(fontSize: 12, color: colors.tertiary))
                : null,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          // Switch global : toggle tous les albums locaux en une fois
          Switch(
            value: !allExcluded,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: albums.isEmpty ? null : (_) async {
              final notifier = ref.read(excludedFoldersProvider.notifier);
              if (allExcluded) {
                // Réinclure tous
                for (final a in albums) {
                  await notifier.toggle('$_kLocalPrefix${a.id}', const []);
                }
              } else {
                // Exclure tous ceux qui ne le sont pas encore
                for (final a in albums) {
                  final fakeId = '$_kLocalPrefix${a.id}';
                  if (!excluded.contains(fakeId)) {
                    await notifier.toggle(fakeId, const []);
                  }
                }
              }
            },
          ),
          // Chevron expand/collapse
          IconButton(
            icon: Icon(
              _expanded ? Icons.expand_less : Icons.chevron_right,
              color: colors.onSurface.withOpacity(0.4)),
            onPressed: albums.isEmpty
                ? null
                : () => setState(() => _expanded = !_expanded),
          ),
        ]),
      ),
      const Divider(height: 1, indent: 56),

      // ── Albums enfants (si dépliés) ─────────────────────────────────────
      if (_expanded)
        albumsAsync.when(
          loading: () => const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator())),
          error: (_, __) => const SizedBox.shrink(),
          data: (albums) => Column(
            children: albums.map((a) => _LocalAlbumRow(album: a)).toList(),
          ),
        ),
    ]);
  }
}

// ─── Ligne album local ───────────────────────────────────────────────────────

class _LocalAlbumRow extends ConsumerWidget {
  final AssetPathEntity album;
  const _LocalAlbumRow({required this.album});

  String get _fakeId => '$_kLocalPrefix${album.id}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(excludedFoldersProvider).valueOrNull as dynamic;
    final excluded = data?.isExcluded(_fakeId) as bool? ?? false;
    final colors = Theme.of(context).colorScheme;
    return Column(children: [
      ListTile(
        contentPadding: const EdgeInsets.fromLTRB(40, 2, 16, 2),
        leading: CircleAvatar(radius: 16,
          backgroundColor: excluded
              ? colors.errorContainer : colors.surfaceContainerHighest,
          child: Icon(Icons.photo_library_outlined, size: 16,
              color: excluded
                  ? colors.onErrorContainer
                  : colors.onSurface.withOpacity(0.6))),
        title: Text(album.name,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400)),
        subtitle: excluded
            ? Text(ref.watch(stringsProvider).excluded,
                style: TextStyle(fontSize: 11, color: colors.error))
            : null,
        trailing: Switch(
          value: !excluded,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: (_) => ref
              .read(excludedFoldersProvider.notifier)
              .toggle(_fakeId, const []),
        ),
      ),
      const Divider(height: 1, indent: 72),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Windows : section dossiers locaux
// ---------------------------------------------------------------------------

const _kWinPrefix = '__win__';

class _WindowsLocalFolders extends ConsumerWidget {
  const _WindowsLocalFolders();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final foldersAsync = ref.watch(_windowsFoldersProvider);
    final colors = Theme.of(context).colorScheme;

    return foldersAsync.when(
      loading: () => const Padding(
          padding: EdgeInsets.all(20),
          child: Center(child: CircularProgressIndicator())),
      error: (e, _) => Padding(
          padding: const EdgeInsets.all(16),
          child: Text(ref.watch(stringsProvider).errorColon(e.toString()),
              style: TextStyle(color: colors.error, fontSize: 13))),
      data: (folders) {
        if (folders.isEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              ref.watch(stringsProvider).noMediaFoldersFound,
              style: TextStyle(
                  fontSize: 13, color: colors.onSurface.withOpacity(0.5)),
            ),
          );
        }
        return Column(
          children: folders.map((f) => _WinFolderRow(folder: f)).toList(),
        );
      },
    );
  }
}

class _WinFolderRow extends ConsumerStatefulWidget {
  final _WinFolder folder;
  const _WinFolderRow({required this.folder});
  @override
  ConsumerState<_WinFolderRow> createState() => _WinFolderRowState();
}

class _WinFolderRowState extends ConsumerState<_WinFolderRow> {
  bool _expanded = false;

  String get _id => '$_kWinPrefix${widget.folder.path}';

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(excludedFoldersProvider).valueOrNull as dynamic;
    final excluded = data?.isExcluded(_id) as bool? ?? false;
    final colors = Theme.of(context).colorScheme;

    final bg = excluded ? colors.errorContainer : colors.primaryContainer;
    final fg = excluded ? colors.onErrorContainer : colors.onPrimaryContainer;

    return Column(children: [
      ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        leading: CircleAvatar(
            radius: 18,
            backgroundColor: bg,
            child: Icon(Icons.folder_rounded, size: 18, color: fg)),
        title: Text(widget.folder.name,
            style: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w500)),
        subtitle: Text(
          widget.folder.path,
          style: TextStyle(
              fontSize: 11,
              color: colors.onSurface.withOpacity(0.4)),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Switch(
            value: !excluded,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: (_) => ref
                .read(excludedFoldersProvider.notifier)
                .toggle(_id, const []),
          ),
          if (widget.folder.children.isNotEmpty)
            IconButton(
              icon: Icon(
                  _expanded ? Icons.expand_less : Icons.chevron_right,
                  color: colors.onSurface.withOpacity(0.4)),
              onPressed: () =>
                  setState(() => _expanded = !_expanded),
            )
          else
            const SizedBox(width: 40),
        ]),
      ),
      const Divider(height: 1, indent: 56),

      // Sous-dossiers avec médias
      if (_expanded)
        ...widget.folder.children.map((child) => _WinSubFolderRow(
              folder: child,
              parentId: _id,
            )),
    ]);
  }
}

class _WinSubFolderRow extends ConsumerWidget {
  final _WinFolder folder;
  final String parentId;
  const _WinSubFolderRow(
      {required this.folder, required this.parentId});

  String get _id => '$_kWinPrefix${folder.path}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(excludedFoldersProvider).valueOrNull as dynamic;
    final excluded = data?.isExcluded(_id) as bool? ?? false;
    final colors = Theme.of(context).colorScheme;

    return Column(children: [
      ListTile(
        contentPadding:
            const EdgeInsets.only(left: 56, right: 16),
        leading: Icon(Icons.folder_outlined,
            color: excluded
                ? colors.error
                : colors.onSurface.withOpacity(0.5),
            size: 20),
        title: Text(folder.name,
            style:
                const TextStyle(fontSize: 13, fontWeight: FontWeight.w400)),
        trailing: Switch(
          value: !excluded,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: (_) => ref
              .read(excludedFoldersProvider.notifier)
              .toggle(_id, [parentId]),
        ),
      ),
      const Divider(height: 1, indent: 72),
    ]);
  }
}
