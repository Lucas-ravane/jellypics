// lib/features/timeline/widgets/media_thumbnail.dart

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_blurhash/flutter_blurhash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/api/jellyfin_models.dart';
import '../../../core/api/jellyfin_providers.dart';

class MediaThumbnail extends ConsumerWidget {
  final JellyfinItem item;
  final VoidCallback? onTap;
  final bool showSourceBadge;

  const MediaThumbnail({
    super.key,
    required this.item,
    this.onTap,
    this.showSourceBadge = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.read(jellyfinApiServiceProvider);
    if (!api.isConfigured) return const SizedBox.shrink();

    final thumbUrl = api.getThumbnailUrl(
      itemId: item.id,
      maxWidth: 300,
      maxHeight: 300,
      quality: 85,
    );

    return GestureDetector(
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // ── Image ──────────────────────────────────────────────────
          CachedNetworkImage(
            imageUrl: thumbUrl,
            httpHeaders: {'X-Emby-Authorization': api.config.authHeader},
            fit: BoxFit.cover,
            placeholder: (_, __) => item.imageBlurhash != null
                ? BlurHash(hash: item.imageBlurhash!)
                : const _GreyPlaceholder(),
            errorWidget: (_, __, ___) => const _ErrorPlaceholder(),
            fadeInDuration: const Duration(milliseconds: 200),
            fadeOutDuration: const Duration(milliseconds: 100),
          ),

          // ── Badge vidéo ─────────────────────────────────────────────
          if (item.isVideo)
            Positioned(
              bottom: 4,
              right: 4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.65),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.play_arrow_rounded,
                        color: Colors.white, size: 12),
                    if (item.duration != null) ...[
                      const SizedBox(width: 2),
                      Text(
                        _fmtDuration(item.duration!),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

          // ── Ripple tactile ─────────────────────────────────────────
          Material(
            color: Colors.transparent,
            child: InkWell(onTap: onTap, splashColor: Colors.white24),
          ),

          // ── Badge source (nuage = serveur) — TOUJOURS AU DESSUS ────
          if (showSourceBadge)
            Positioned(
              top: 6,
              left: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF1565C0),
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.4),
                      blurRadius: 4,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.cloud_rounded,
                  color: Colors.white,
                  size: 14,
                ),
              ),
            ),
        ],
      ),
    );
  }

  static String _fmtDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _GreyPlaceholder extends StatelessWidget {
  const _GreyPlaceholder();
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest);
}

class _ErrorPlaceholder extends StatelessWidget {
  const _ErrorPlaceholder();
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.errorContainer,
        child: const Center(
            child: Icon(Icons.broken_image_outlined, color: Colors.white38)));
}
