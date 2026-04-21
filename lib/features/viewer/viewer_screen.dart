// lib/features/viewer/viewer_screen.dart

import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:photo_manager_image_provider/photo_manager_image_provider.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:dio/dio.dart';
import 'package:media_store_plus/media_store_plus.dart';
import '../../core/api/jellyfin_models.dart';
import '../../core/api/jellyfin_providers.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/media/unified_media_item.dart';

// ---------------------------------------------------------------------------
// Args
// ---------------------------------------------------------------------------

class ViewerArgs {
  final List<UnifiedMediaItem> items;
  final int initialIndex;
  const ViewerArgs({required this.items, required this.initialIndex});
}

enum SlideshowSpeed { slow, medium, fast }
extension SlideshowSpeedExt on SlideshowSpeed {
  Duration get duration => switch (this) {
        SlideshowSpeed.slow   => const Duration(seconds: 5),
        SlideshowSpeed.medium => const Duration(seconds: 3),
        SlideshowSpeed.fast   => const Duration(seconds: 1),
      };
  String label(S s) => switch (this) {
        SlideshowSpeed.slow   => s.slideshowSlow,
        SlideshowSpeed.medium => s.slideshowMedium,
        SlideshowSpeed.fast   => s.slideshowFast,
      };
}

// ---------------------------------------------------------------------------
// Viewer screen
// ---------------------------------------------------------------------------

class ViewerScreen extends ConsumerStatefulWidget {
  final ViewerArgs args;
  const ViewerScreen({super.key, required this.args});
  @override
  ConsumerState<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends ConsumerState<ViewerScreen> {
  late final PageController _pageController;
  late int _currentIndex;
  bool _showBars = true;
  Timer? _slideshowTimer;
  bool _isSlideshowActive = false;
  SlideshowSpeed _slideshowSpeed = SlideshowSpeed.medium;
  bool _isDownloading = false;
  double _downloadProgress = 0;
  bool _isSharing = false;
  int? _videoQuality;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.args.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (Platform.isAndroid) MediaStore.ensureInitialized();
  }

  @override
  void dispose() {
    _slideshowTimer?.cancel();
    _pageController.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  UnifiedMediaItem get _current => widget.args.items[_currentIndex];

  void _toggleBars() {
    if (_isSlideshowActive) return;
    setState(() => _showBars = !_showBars);
  }

  void _toggleSlideshow() => _isSlideshowActive ? _stopSlideshow() : _startSlideshow();
  void _startSlideshow() {
    setState(() { _isSlideshowActive = true; _showBars = false; });
    // Déclenche immédiatement le timer pour la page courante déjà chargée
    _onPageLoaded();
  }
  void _stopSlideshow() {
    _slideshowTimer?.cancel();
    setState(() { _isSlideshowActive = false; _showBars = true; });
  }
  /// Appelé par une page quand son contenu est chargé (photo prête ou vidéo prête)
  void _onPageLoaded() {
    if (!_isSlideshowActive || !mounted) return;
    _slideshowTimer?.cancel();
    _slideshowTimer = Timer(_slideshowSpeed.duration, () {
      if (!mounted || !_isSlideshowActive) return;
      final next = _currentIndex + 1;
      if (next >= widget.args.items.length) { _stopSlideshow(); return; }
      _pageController.animateToPage(next,
          duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    });
  }

  void _showSlideshowSettings() {
    final s = ref.read(stringsProvider);
    showModalBottomSheet(context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 12),
          Text(s.slideshowSpeed, style: const TextStyle(fontWeight: FontWeight.w600)),
          ...SlideshowSpeed.values.map((speed) => RadioListTile<SlideshowSpeed>(
            title: Text(speed.label(ref.read(stringsProvider))),
            value: speed, groupValue: _slideshowSpeed,
            onChanged: (v) { setLocal(() {}); setState(() => _slideshowSpeed = v!); },
          )),
          const SizedBox(height: 8),
        ])),
      ),
    );
  }

  void _showQualityPicker() {
    if (!_current.isVideo) return;
    final s = ref.read(stringsProvider);
    // Vérifie si la vidéo est HDR (via les metadata Jellyfin)
    final mediaStreams = _current.serverItem?.mediaStreams ?? [];
    final isHdr = mediaStreams.any((ms) =>
        (ms['ColorTransfer'] ?? '').toString().toLowerCase().contains('smpte2084') ||
        (ms['ColorTransfer'] ?? '').toString().toLowerCase().contains('arib-std-b67') ||
        (ms['ColorPrimaries'] ?? '').toString().toLowerCase().contains('bt2020'));

    showModalBottomSheet(context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) {
        if (isHdr) {
          return SafeArea(child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 8),
              Icon(Icons.hdr_on_rounded,
                  size: 40, color: Theme.of(ctx).colorScheme.primary),
              const SizedBox(height: 12),
              Text(s.hdrVideo,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(
                s.hdrNotAvailable,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13,
                    color: Theme.of(ctx).colorScheme.onSurface.withOpacity(0.6)),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () {
                  setState(() => _videoQuality = null);
                  Navigator.pop(ctx);
                },
                child: Text(s.playOriginal),
              ),
              const SizedBox(height: 12),
            ]),
          ));
        }

        final qualities = [null, 720, 1080, 2160];
        final labels = ['Original', '720p', '1080p', '4K'];
        return SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 12),
          Text(s.videoQuality,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          ...List.generate(qualities.length, (i) => ListTile(
            title: Text(labels[i]),
            trailing: _videoQuality == qualities[i]
                ? Icon(Icons.check_rounded,
                    color: Theme.of(ctx).colorScheme.primary)
                : null,
            onTap: () {
              setState(() => _videoQuality = qualities[i]);
              Navigator.pop(ctx);
            },
          )),
          const SizedBox(height: 8),
        ]));
      },
    );
  }

  // ── Download — sauvegarde dans la galerie via MediaStore ─────────────────

  Future<void> _download() async {
    if (_isDownloading) return;
    setState(() { _isDownloading = true; _downloadProgress = 0; });
    final s = ref.read(stringsProvider);
    try {
      if (_current.isLocal || _current.isWindows) {
        // Fichier déjà sur l'appareil — pas besoin de télécharger
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(s.fileAlreadyOnDevice),
          behavior: SnackBarBehavior.floating));
        return;
      }

      final api = ref.read(jellyfinApiServiceProvider);
      final isVideo = _current.isVideo;
      final ext = isVideo ? '.mp4' : '.jpg';
      final safeName = _current.name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
      final tmpDir = await getTemporaryDirectory();
      final tmpPath = '${tmpDir.path}/$safeName$ext';

      await Dio().download(api.getDownloadUrl(_current.serverItem!.id), tmpPath,
          onReceiveProgress: (recv, total) {
            if (total > 0 && mounted) setState(() => _downloadProgress = recv / total);
          });

      if (!mounted) return;

      if (Platform.isAndroid) {
        // MediaStore = seule façon fiable de sauvegarder dans la galerie sur Android 10+
        final mediaStore = MediaStore();
        MediaStore.appFolder = 'JellyPics';
        await mediaStore.saveFile(
          tempFilePath: tmpPath,
          dirType: DirType.download,
          dirName: DirName.download,
        );
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(s.savedToDownloadsNamed(safeName, ext)),
          behavior: SnackBarBehavior.floating));
      } else {
        // Windows → dossier Téléchargements classique
        final dl = await getDownloadsDirectory();
        File(tmpPath).copySync('${dl?.path ?? tmpDir.path}/$safeName$ext');
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(s.savedToDownloads),
          behavior: SnackBarBehavior.floating));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(s.downloadErrorMsg(e.toString())),
        backgroundColor: Theme.of(context).colorScheme.error,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 8)));
    } finally {
      if (mounted) setState(() { _isDownloading = false; _downloadProgress = 0; });
    }
  }

  Future<void> _share() async {
    if (_isSharing) return;
    setState(() => _isSharing = true);
    try {
      if (_current.isWindows) {
        await Share.shareXFiles([XFile(_current.windowsPath!)]);
      } else if (_current.isLocal) {
        final file = await _current.localItem!.originFile;
        if (file == null) return;
        await Share.shareXFiles([XFile(file.path)]);
      } else {
        final api = ref.read(jellyfinApiServiceProvider);
        final tmpDir = await getTemporaryDirectory();
        final ext = _current.isVideo ? '.mp4' : '.jpg';
        final filePath = '${tmpDir.path}/${_current.id}$ext';
        await Dio().download(api.getDownloadUrl(_current.serverItem!.id), filePath);
        await Share.shareXFiles([XFile(filePath)], subject: _current.name);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(ref.read(stringsProvider).shareErrorMsg(e.toString()))));
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.read(jellyfinApiServiceProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        PageView.builder(
          controller: _pageController,
          itemCount: widget.args.items.length,
          onPageChanged: (i) => setState(() { _currentIndex = i; _videoQuality = null; }),
          itemBuilder: (context, index) {
            final item = widget.args.items[index];
            if (item.isWindows) {
                return _WindowsMediaPage(path: item.windowsPath!,
                    onTap: _toggleBars, onLoaded: _onPageLoaded);
            }
            if (item.isLocal) {
              return _LocalMediaPage(asset: item.localItem!, onTap: _toggleBars,
                  onLoaded: _onPageLoaded);
            } else if (item.isVideo) {
              return _VideoPage(
                  key: ValueKey('${item.id}_${_videoQuality ?? 'orig'}'),
                  item: item.serverItem!, api: api,
                  onTap: _toggleBars, quality: _videoQuality,
                  onLoaded: _onPageLoaded);
            } else {
              return _PhotoPage(item: item.serverItem!, api: api, onTap: _toggleBars,
                  onLoaded: _onPageLoaded);
            }
          },
        ),

        // ── Barre du haut ─────────────────────────────────────────
        Positioned(top: 0, left: 0, right: 0,
          child: AnimatedOpacity(
            opacity: _showBars ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 200),
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(
                begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [Colors.black54, Colors.transparent])),
              child: SafeArea(child: Row(children: [
                IconButton(icon: const Icon(Icons.arrow_back, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop()),
                const Spacer(),
                Text('${_currentIndex + 1} / ${widget.args.items.length}',
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
                if (_current.isVideo && !_current.isLocal && !_current.isWindows)
                  TextButton(onPressed: _showQualityPicker,
                    child: Text(
                      _videoQuality == null ? 'Original'
                          : _videoQuality == 2160 ? '4K' : '${_videoQuality}p',
                      style: const TextStyle(color: Colors.white70, fontSize: 12))),
                IconButton(
                  icon: Icon(_isSlideshowActive ? Icons.stop_rounded : Icons.slideshow_rounded,
                      color: Colors.white),
                  onPressed: _toggleSlideshow),
                if (!_isSlideshowActive)
                  IconButton(icon: const Icon(Icons.speed_rounded, color: Colors.white70, size: 20),
                      onPressed: _showSlideshowSettings),
                _isDownloading
                    ? Padding(padding: const EdgeInsets.all(8),
                        child: SizedBox(width: 24, height: 24,
                          child: CircularProgressIndicator(
                              value: _downloadProgress > 0 ? _downloadProgress : null,
                              color: Colors.white, strokeWidth: 2)))
                    : IconButton(icon: const Icon(Icons.download_outlined, color: Colors.white),
                        onPressed: _download),
                _isSharing
                    ? const Padding(padding: EdgeInsets.all(8),
                        child: SizedBox(width: 24, height: 24,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2)))
                    : IconButton(icon: const Icon(Icons.share_outlined, color: Colors.white),
                        onPressed: _share),
              ])),
            ),
          ),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Page photo serveur
// ---------------------------------------------------------------------------

class _PhotoPage extends StatelessWidget {
  final JellyfinItem item;
  final dynamic api;
  final VoidCallback onTap;
  final VoidCallback? onLoaded;
  const _PhotoPage({required this.item, required this.api, required this.onTap, this.onLoaded});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: InteractiveViewer(
        minScale: 0.8, maxScale: 8.0,
        child: Center(child: CachedNetworkImage(
          imageUrl: api.getThumbnailUrl(itemId: item.id, quality: 95),
          httpHeaders: {'X-Emby-Authorization': api.config.authHeader},
          fit: BoxFit.contain,
          imageBuilder: (ctx, imageProvider) {
            onLoaded?.call();
            return Image(image: imageProvider, fit: BoxFit.contain);
          },
          placeholder: (_, __) => const Center(child: CircularProgressIndicator(color: Colors.white54)),
          errorWidget: (_, __, ___) {
            onLoaded?.call(); // on avance même en cas d'erreur
            return const Center(
                child: Icon(Icons.broken_image_outlined, color: Colors.white38, size: 48));
          },
        )),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Page média local (photo ET vidéo)
// ---------------------------------------------------------------------------

class _LocalMediaPage extends StatefulWidget {
  final AssetEntity asset;
  final VoidCallback onTap;
  final VoidCallback? onLoaded;
  const _LocalMediaPage({required this.asset, required this.onTap, this.onLoaded});
  @override
  State<_LocalMediaPage> createState() => _LocalMediaPageState();
}

class _LocalMediaPageState extends State<_LocalMediaPage> {
  Player? _player;
  VideoController? _controller;
  bool _ready = false;

  bool get _isVideo => widget.asset.type == AssetType.video;

  @override
  void initState() {
    super.initState();
    if (_isVideo) _initLocalVideo();
  }

  Future<void> _initLocalVideo() async {
    // Sur Windows : asset.id = chemin fichier absolu
    final filePath = Platform.isWindows
        ? widget.asset.id
        : (await widget.asset.originFile)?.path;
    if (filePath == null || filePath.isEmpty || !mounted) return;
    _player = Player(configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn));
    _controller = VideoController(_player!,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: true,
          androidAttachSurfaceAfterVideoParameters: false,
        ));
    await _player!.open(Media(filePath));
    if (mounted) {
      setState(() => _ready = true);
      widget.onLoaded?.call();
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isVideo) {
      if (!_ready || _controller == null) {
        return const Center(child: CircularProgressIndicator(color: Colors.white54));
      }
      return GestureDetector(
        onTap: widget.onTap,
        child: Video(controller: _controller!, controls: AdaptiveVideoControls),
      );
    }

    // Sur Windows : asset.id = chemin fichier, on charge directement
    if (Platform.isWindows) {
      final file = File(widget.asset.id);
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onLoaded?.call());
      return GestureDetector(
        onTap: widget.onTap,
        child: InteractiveViewer(
          minScale: 0.8, maxScale: 8.0,
          child: Center(
            child: Image.file(file, fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const Center(
                  child: Icon(Icons.broken_image_outlined,
                      color: Colors.white38, size: 48))),
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: widget.onTap,
      child: InteractiveViewer(
        minScale: 0.8, maxScale: 8.0,
        child: Center(
          child: AssetEntityImage(
            widget.asset,
            isOriginal: true,
            fit: BoxFit.contain,
            frameBuilder: (ctx, child, frame, _) {
              if (frame != null) {
                WidgetsBinding.instance.addPostFrameCallback(
                    (_) => widget.onLoaded?.call());
              }
              return child;
            },
            errorBuilder: (_, __, ___) => FutureBuilder<File?>(
              future: widget.asset.originFile,
              builder: (ctx, snap) {
                if (snap.hasData && snap.data != null) {
                  WidgetsBinding.instance.addPostFrameCallback(
                      (_) => widget.onLoaded?.call());
                  return Image.file(snap.data!, fit: BoxFit.contain);
                }
                return const Center(
                    child: Icon(Icons.broken_image_outlined,
                        color: Colors.white38, size: 48));
              },
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Page vidéo serveur
// ---------------------------------------------------------------------------

class _VideoPage extends StatefulWidget {
  final JellyfinItem item;
  final dynamic api;
  final VoidCallback onTap;
  final int? quality;
  final VoidCallback? onLoaded;
  const _VideoPage({super.key, required this.item, required this.api,
      required this.onTap, this.quality, this.onLoaded});
  @override
  State<_VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<_VideoPage> {
  late final Player _player;
  late final VideoController _controller;
  bool _ready = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _player = Player(configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn));
    _controller = VideoController(_player,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: true,
          androidAttachSurfaceAfterVideoParameters: false,
        ));
    _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      // Construit l'URL manuellement pour être sûr que maxHeight est bien géré
      final baseUrl = widget.api.config.baseUrl as String;
      final token = widget.api.config.accessToken as String;
      final id = widget.item.id;
      final q = widget.quality;

      String url;
      if (q == null) {
        // Direct stream — pas de transcodage, lecture native
        url = '$baseUrl/Videos/$id/stream?static=true&api_key=$token';
      } else {
        final bitrate = q == 720 ? 4000000 : q == 2160 ? 40000000 : 8000000;
        // MaxHeight ET MaxWidth : Jellyfin prend la contrainte adaptée à l'orientation
        // (vertical = limité par la largeur, horizontal = limité par la hauteur)
        // TranscodingContainer=ts réduit le déchirement vs mp4
        url = '$baseUrl/Videos/$id/stream'
            '?static=false'
            '&api_key=$token'
            '&MaxHeight=$q'
            '&MaxWidth=$q'
            '&VideoCodec=h264'
            '&AudioCodec=aac'
            '&VideoBitrate=$bitrate'
            '&AudioBitrate=192000'
            '&TranscodingContainer=ts';
      }

      if (Platform.isWindows && _player.platform is NativePlayer) {
        final native = _player.platform as NativePlayer;
        try { await native.setProperty('hwdec', 'auto-safe'); } catch (_) {}
        try { await native.setProperty('tone-mapping', 'bt.2390'); } catch (_) {}
        try { await native.setProperty('hdr-compute-peak', 'yes'); } catch (_) {}
      }

      if (Platform.isAndroid && _player.platform is NativePlayer) {
        final native = _player.platform as NativePlayer;
        try { await native.setProperty('tone-mapping', 'bt.2390'); } catch (_) {}
        try { await native.setProperty('hdr-compute-peak', 'yes'); } catch (_) {}
        try { await native.setProperty('target-trc', 'srgb'); } catch (_) {}
      }

      await _player.open(Media(url, httpHeaders: {
        'X-Emby-Authorization': 'MediaBrowser Token="$token"',
      }));
      if (mounted) {
        setState(() => _ready = true);
        widget.onLoaded?.call();
      }
    } catch (e) {
      debugPrint('Video error: $e');
      if (mounted) setState(() => _error = true);
    }
  }

  @override
  void dispose() { _player.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    if (_error) return const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.videocam_off_outlined, color: Colors.white38, size: 48),
      SizedBox(height: 8),
      Text('Impossible de lire cette vidéo', style: TextStyle(color: Colors.white54)),
    ]));
    if (!_ready) return const Center(child: CircularProgressIndicator(color: Colors.white54));
    return GestureDetector(onTap: widget.onTap,
        child: Video(controller: _controller, controls: AdaptiveVideoControls));
  }
}

// ---------------------------------------------------------------------------
// Page média Windows (fichier local via chemin filesystem)
// ---------------------------------------------------------------------------

class _WindowsMediaPage extends StatelessWidget {
  final String path;
  final VoidCallback? onTap;
  final VoidCallback? onLoaded;

  const _WindowsMediaPage({
    required this.path,
    this.onTap,
    this.onLoaded,
  });

  bool get _isVideo {
    const videoExts = {'.mp4', '.mov', '.avi', '.mkv', '.wmv', '.webm', '.m4v', '.ts', '.mts'};
    final dot = path.lastIndexOf('.');
    if (dot < 0) return false;
    return videoExts.contains(path.substring(dot).toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    if (_isVideo) {
      // Vidéo Windows : délègue à _LocalMediaPage avec un AssetEntity factice
      // Note: la vidéo est gérée par le viewer via _initLocalVideo qui utilise asset.id
      // On crée un AssetEntity minimal dont l'id = chemin fichier
      final fakeAsset = AssetEntity(
        id: path,
        typeInt: 2,
        width: 1920,
        height: 1080,
        duration: 0,
        orientation: 0,
        isFavorite: false,
        createDateSecond: 0,
        modifiedDateSecond: 0,
      );
      return _LocalMediaPage(
        asset: fakeAsset,
        onTap: onTap ?? () {},
        onLoaded: onLoaded,
      );
    }

    // Photo Windows : chargement direct via File
    WidgetsBinding.instance.addPostFrameCallback((_) => onLoaded?.call());
    return GestureDetector(
      onTap: onTap,
      child: InteractiveViewer(
        minScale: 0.8,
        maxScale: 8.0,
        child: Center(
          child: Image.file(
            File(path),
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Center(
              child: Icon(Icons.broken_image_outlined,
                  color: Colors.white38, size: 48),
            ),
          ),
        ),
      ),
    );
  }
}
