// lib/core/media/unified_media_item.dart

import 'package:photo_manager/photo_manager.dart';
import '../api/jellyfin_models.dart';

enum MediaSource { server, local, windowsFile }

class UnifiedMediaItem {
  final MediaSource source;

  final JellyfinItem? serverItem;
  final AssetEntity? localItem;
  final String? windowsPath;

  // Date pré-calculée pour les fichiers Windows (évite statSync en build)
  final DateTime? _windowsDate;

  const UnifiedMediaItem.server(JellyfinItem item)
      : source = MediaSource.server,
        serverItem = item,
        localItem = null,
        windowsPath = null,
        _windowsDate = null;

  const UnifiedMediaItem.local(AssetEntity asset)
      : source = MediaSource.local,
        serverItem = null,
        localItem = asset,
        windowsPath = null,
        _windowsDate = null;

  // date est pré-calculée par windowsMediaFilesProvider (pas de I/O en build)
  const UnifiedMediaItem.windows(String path, {DateTime? date})
      : source = MediaSource.windowsFile,
        serverItem = null,
        localItem = null,
        windowsPath = path,
        _windowsDate = date;

  bool get isServer  => source == MediaSource.server;
  bool get isLocal   => source == MediaSource.local;
  bool get isWindows => source == MediaSource.windowsFile;

  String get id {
    if (isServer)  return serverItem!.id;
    if (isWindows) return windowsPath!;
    return localItem!.id;
  }

  String get name {
    if (isServer)  return serverItem!.name;
    if (isWindows) {
      final p = windowsPath!;
      return p.split('\\').last.split('/').last;
    }
    return localItem!.title ?? 'Photo';
  }

  // Aucun I/O synchrone ici — la date est pré-calculée par le provider
  DateTime? get dateTaken {
    if (isServer)  return serverItem!.dateTaken;
    if (isWindows) return _windowsDate;
    return localItem!.createDateTime;
  }

  bool get isVideo {
    if (isServer)  return serverItem!.isVideo;
    if (isWindows) {
      const videoExts = {
        '.mp4', '.mov', '.avi', '.mkv', '.wmv',
        '.webm', '.m4v', '.ts', '.mts', '.m2ts',
      };
      final p = windowsPath!;
      final dot = p.lastIndexOf('.');
      if (dot < 0) return false;
      return videoExts.contains(p.substring(dot).toLowerCase());
    }
    return localItem!.type == AssetType.video;
  }

  bool get isPhoto => !isVideo;
}
