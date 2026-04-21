// lib/features/local_media/local_media_provider.dart

import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../settings/excluded_folders_notifier.dart';

const _imageExts = {
  '.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp',
  '.heic', '.heif', '.tiff', '.tif', '.raw', '.dng',
};
const _videoExts = {
  '.mp4', '.mov', '.avi', '.mkv', '.wmv', '.flv',
  '.webm', '.m4v', '.3gp', '.ts', '.mts', '.m2ts',
};
const _mediaExts = {..._imageExts, ..._videoExts};

// ---------------------------------------------------------------------------
// Permission
// ---------------------------------------------------------------------------

final localMediaPermissionProvider = FutureProvider<PermissionState>(
    (ref) async => PhotoManager.requestPermissionExtend());

// ---------------------------------------------------------------------------
// Dossiers Windows cibles
// ---------------------------------------------------------------------------

List<String> getWindowsScanPaths() {
  if (!Platform.isWindows) return [];
  final userProfile = Platform.environment['USERPROFILE'];
  if (userProfile == null) return [];
  final candidates = [
    '$userProfile\\Pictures',
    '$userProfile\\Images',
    '$userProfile\\Downloads',
    '$userProfile\\Téléchargements',
    '$userProfile\\Desktop',
    '$userProfile\\Bureau',
    '$userProfile\\OneDrive\\Pictures',
    '$userProfile\\OneDrive\\Images',
  ];
  return candidates.where((p) => Directory(p).existsSync()).toList();
}

List<Directory> getWindowsScanDirectories() =>
    getWindowsScanPaths().map((p) => Directory(p)).toList();

// ---------------------------------------------------------------------------
// Windows : scan filesystem direct → liste de chemins fichiers
// ---------------------------------------------------------------------------

/// Scanne les dossiers cibles et retourne les chemins de tous les médias.
/// Retourne une liste de (chemin, date) pré-calculée — aucun I/O pendant le build.
Future<List<({String path, DateTime date})>> scanWindowsMediaFiles({
  Set<String>? excludedFolderPaths,
}) async {
  final dirs = getWindowsScanDirectories();
  final result = <({String path, DateTime date})>[];
  final seen = <String>{};

  for (final dir in dirs) {
    try {
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final path = entity.path;
        if (seen.contains(path)) continue;

        final dot = path.lastIndexOf('.');
        if (dot < 0) continue;
        final ext = path.substring(dot).toLowerCase();
        if (!_mediaExts.contains(ext)) continue;

        // Vérifie les exclusions
        if (excludedFolderPaths != null && excludedFolderPaths.isNotEmpty) {
          final parent = entity.parent.path;
          final isExcluded = excludedFolderPaths.any((ep) =>
              parent == ep ||
              parent.startsWith('$ep\\') ||
              parent.startsWith('$ep/'));
          if (isExcluded) continue;
        }

        // Récupère la date maintenant (I/O dans le provider, pas dans le build)
        DateTime date;
        try {
          final stat = await entity.stat();
          date = stat.modified;
        } catch (_) {
          date = DateTime(1970);
        }

        seen.add(path);
        result.add((path: path, date: date));
      }
    } catch (_) {}
  }

  // Tri par date décroissante (calculé une seule fois ici)
  result.sort((a, b) => b.date.compareTo(a.date));
  return result;
}

// ---------------------------------------------------------------------------
// Provider : fichiers Windows (liste de chemins — pas AssetEntity)
// ---------------------------------------------------------------------------

final windowsMediaFilesProvider =
    FutureProvider<List<({String path, DateTime date})>>((ref) async {
  if (!Platform.isWindows) return [];

  final excludedData = ref.watch(excludedFoldersProvider).valueOrNull as dynamic;
  final excludedIds = (excludedData?.excluded as Set<String>?) ?? <String>{};

  final excludedPaths = excludedIds
      .where((id) => id.startsWith('__win__'))
      .map((id) => id.substring('__win__'.length))
      .toSet();

  return scanWindowsMediaFiles(excludedFolderPaths: excludedPaths);
});

// ---------------------------------------------------------------------------
// Android : tous les assets (sans filtre)
// ---------------------------------------------------------------------------

final localAssetsProvider = FutureProvider<List<AssetEntity>>((ref) async {
  if (Platform.isWindows) return []; // Windows utilise windowsMediaFilesProvider
  final perm = await ref.watch(localMediaPermissionProvider.future);
  if (!perm.isAuth) return [];
  final albums = await PhotoManager.getAssetPathList(
      type: RequestType.common, onlyAll: true);
  if (albums.isEmpty) return [];
  final count = await albums.first.assetCountAsync;
  if (count == 0) return [];
  final assets = await albums.first.getAssetListRange(start: 0, end: count);
  return assets
      .where((a) => a.type == AssetType.image || a.type == AssetType.video)
      .toList();
});

// ---------------------------------------------------------------------------
// Android : assets filtrés
// ---------------------------------------------------------------------------

final localFilteredAssetsProvider = FutureProvider<List<AssetEntity>>((ref) async {
  if (Platform.isWindows) return []; // Windows utilise windowsMediaFilesProvider
  final perm = await ref.watch(localMediaPermissionProvider.future);
  if (!perm.isAuth) return [];

  final excludedData = ref.watch(excludedFoldersProvider).valueOrNull as dynamic;
  final excludedIds = (excludedData?.excluded as Set<String>?) ?? <String>{};

  const prefix = '__local__';
  final excludedAlbumIds = excludedIds
      .where((id) => id.startsWith(prefix))
      .map((id) => id.substring(prefix.length))
      .toSet();

  final allAlbums = await PhotoManager.getAssetPathList(
      type: RequestType.common, onlyAll: false);
  final allOnly = await PhotoManager.getAssetPathList(
      type: RequestType.common, onlyAll: true);
  if (allOnly.isEmpty) return [];

  if (excludedAlbumIds.isEmpty) {
    final count = await allOnly.first.assetCountAsync;
    if (count == 0) return [];
    final assets =
        await allOnly.first.getAssetListRange(start: 0, end: count);
    return assets
        .where((a) => a.type == AssetType.image || a.type == AssetType.video)
        .toList();
  }

  final excludedAssetIds = <String>{};
  for (final album in allAlbums) {
    if (!excludedAlbumIds.contains(album.id)) continue;
    final count = await album.assetCountAsync;
    if (count == 0) continue;
    final assets = await album.getAssetListRange(start: 0, end: count);
    for (final a in assets) excludedAssetIds.add(a.id);
  }

  final totalCount = await allOnly.first.assetCountAsync;
  if (totalCount == 0) return [];
  final allAssets =
      await allOnly.first.getAssetListRange(start: 0, end: totalCount);
  return allAssets
      .where((a) =>
          !excludedAssetIds.contains(a.id) &&
          (a.type == AssetType.image || a.type == AssetType.video))
      .toList();
});

// ---------------------------------------------------------------------------
// Toggle global "exclure tous les fichiers locaux"
// ---------------------------------------------------------------------------

const _kExcludeLocalKey = 'exclude_local_media';

final excludeLocalMediaProvider =
    StateNotifierProvider<_ExcludeLocalNotifier, bool>(
        (ref) => _ExcludeLocalNotifier());

class _ExcludeLocalNotifier extends StateNotifier<bool> {
  _ExcludeLocalNotifier() : super(false) { _load(); }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) state = prefs.getBool(_kExcludeLocalKey) ?? false;
  }

  Future<void> toggle() async {
    final prefs = await SharedPreferences.getInstance();
    state = !state;
    await prefs.setBool(_kExcludeLocalKey, state);
  }
}
