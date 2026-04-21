// lib/shared/widgets/app_logo.dart

import 'package:flutter/material.dart';

/// Logo JellyPics — design A2 (4 pétales style Google Photos, palette Jellyfin)
/// [size] contrôle la taille du carré englobant.
/// [showText] affiche ou non le nom de l'app sous l'icône.
class AppLogo extends StatelessWidget {
  final double size;
  final bool showText;

  const AppLogo({super.key, this.size = 64, this.showText = false});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: Size(size, size),
          painter: _LogoPainter(),
        ),
        if (showText) ...[
          SizedBox(height: size * 0.14),
          Text(
            'JellyPics',
            style: TextStyle(
              fontSize: size * 0.30,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF1C1C2E),
              letterSpacing: -0.5,
            ),
          ),
        ],
      ],
    );
  }
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width / 2;

    // ── Fond arrondi sombre Jellyfin ────────────────────────────────────
    final bgPaint = Paint()..color = const Color(0xFF1C1C2E);
    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Radius.circular(r * 0.48),
    );
    canvas.drawRRect(bgRect, bgPaint);

    // ── Pétales (ellipses pivotées, style Google Photos) ─────────────────
    // Rayon des pétales proportionnel à la taille
    final px = cx * 0.87; // distance du centre horizontal
    final py = cy * 0.87; // distance du centre vertical
    final rx = r * 0.38;  // demi-grand axe
    final ry = r * 0.24;  // demi-petit axe

    _drawPetal(canvas, cx - px * 0.18, cy - py * 0.32, rx, ry,
        -45, const Color(0xFFAA5CC3)); // haut-gauche violet
    _drawPetal(canvas, cx + px * 0.18, cy - py * 0.32, rx, ry,
        45, const Color(0xFF00A4DC));  // haut-droit bleu
    _drawPetal(canvas, cx - px * 0.18, cy + py * 0.32, rx, ry,
        45, const Color(0xFF7B2FBE));  // bas-gauche violet foncé
    _drawPetal(canvas, cx + px * 0.18, cy + py * 0.32, rx, ry,
        -45, const Color(0xFF0087C8)); // bas-droit bleu foncé

    // ── Cercle central ───────────────────────────────────────────────────
    final centerPaint = Paint()..color = const Color(0xFF1C1C2E);
    canvas.drawCircle(Offset(cx, cy), r * 0.165, centerPaint);

    final dotPaint = Paint()..color = Colors.white.withOpacity(0.95);
    canvas.drawCircle(Offset(cx, cy), r * 0.10, dotPaint);
  }

  void _drawPetal(Canvas canvas, double cx, double cy, double rx, double ry,
      double angleDeg, Color color) {
    final paint = Paint()..color = color;
    final rad = angleDeg * 3.14159265 / 180;

    canvas.save();
    canvas.translate(cx, cy);
    canvas.rotate(rad);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) => false;
}
