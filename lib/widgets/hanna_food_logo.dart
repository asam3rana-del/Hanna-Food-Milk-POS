import 'package:flutter/material.dart';

/// Hanna Software Series — Food Milk ka HD logo (app icon jaisa, series ka andaaz): purple background,
/// patli gold ring, gold "H" ke do sutoon, beech mein doodh ka qatra aur biryani ka pyala.
/// Asal design: app_icon/hanna_food_icon.svg (512 x 512) — yahan usi naap se CustomPaint.
class HannaFoodLogo extends StatelessWidget {
  const HannaFoodLogo({super.key, this.size = 64, this.glow = false});

  final double size;

  /// Purple chamak (hero / license / about par).
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.22),
        boxShadow: [
          if (glow) BoxShadow(color: const Color(0xFFCFA6F7).withValues(alpha: 0.35), blurRadius: size * 0.4),
          BoxShadow(color: Colors.black.withValues(alpha: 0.28), blurRadius: size * 0.12, offset: Offset(0, size * 0.04)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * 0.22),
        child: CustomPaint(size: Size.square(size), painter: const _LogoPainter()),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  Paint _vgrad(Rect r, List<Color> colors, [List<double>? stops]) => Paint()
    ..isAntiAlias = true
    ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors, stops: stops)
        .createShader(r);

  /// SVG ke saye jaisa (neeche 5, blur 6).
  void _shadow(Canvas canvas, RRect r) {
    canvas.drawRRect(
      r.shift(const Offset(0, 5)),
      Paint()
        ..isAntiAlias = true
        ..color = Colors.black.withValues(alpha: 0.5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 512, size.height / 512);
    const full = Rect.fromLTWH(0, 0, 512, 512);

    // Background: purple radial (Hanna series: har app ka apna rang)
    canvas.drawRect(
      full,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.24),
          radius: 0.75,
          colors: [Color(0xFF7B35B5), Color(0xFF43166E), Color(0xFF1B0733)],
          stops: [0, 0.6, 1],
        ).createShader(full),
    );

    // Patli gold ring
    canvas.drawCircle(
      const Offset(256, 256),
      222,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFBE7A6), Color(0xFFE1B45A), Color(0xFFB98632), Color(0xFFF3D58C)],
          stops: [0, 0.45, 0.75, 1],
        ).createShader(const Rect.fromLTWH(34, 34, 444, 444)),
    );

    // Gold "H" sutoon
    final left = RRect.fromRectAndRadius(const Rect.fromLTWH(136, 124, 60, 264), const Radius.circular(30));
    final right = RRect.fromRectAndRadius(const Rect.fromLTWH(316, 124, 60, 264), const Radius.circular(30));
    const goldV = [Color(0xFFFCEBB3), Color(0xFFDDAE52), Color(0xFFA9772A)];
    _shadow(canvas, left);
    _shadow(canvas, right);
    canvas.drawRRect(left, _vgrad(left.outerRect, goldV, const [0, 0.5, 1]));
    canvas.drawRRect(right, _vgrad(right.outerRect, goldV, const [0, 0.5, 1]));

    // Beech mein doodh ka qatra + biryani ka pyala
    const cream = [Color(0xFFFFFBF7), Color(0xFFF1DCD3)];
    final drop = Path()
      ..moveTo(256, 138)
      ..cubicTo(272, 163, 281, 176, 281, 190)
      ..arcToPoint(const Offset(231, 190), radius: const Radius.circular(25))
      ..cubicTo(231, 176, 240, 163, 256, 138)
      ..close();
    final rice = Path()
      ..moveTo(211, 274)
      ..cubicTo(214, 246, 234, 234, 256, 234)
      ..cubicTo(278, 234, 298, 246, 301, 274)
      ..close();
    final bowl = Path()
      ..moveTo(200, 276)
      ..lineTo(312, 276)
      ..cubicTo(312, 316, 288, 340, 256, 340)
      ..cubicTo(224, 340, 200, 316, 200, 276)
      ..close();
    final foot = RRect.fromRectAndRadius(const Rect.fromLTWH(231, 337, 50, 11), const Radius.circular(5.5));
    for (final s in [drop, rice, bowl]) {
      canvas.drawPath(
        s.shift(const Offset(0, 5)),
        Paint()
          ..isAntiAlias = true
          ..color = Colors.black.withValues(alpha: 0.4)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawPath(drop, _vgrad(const Rect.fromLTWH(231, 138, 50, 77), cream));
    canvas.drawPath(rice, _vgrad(const Rect.fromLTWH(211, 234, 90, 40), const [Color(0xFFFFE09A), Color(0xFFE8962B)]));
    canvas.drawPath(bowl, _vgrad(const Rect.fromLTWH(200, 276, 112, 64), cream));
    canvas.drawRRect(foot, _vgrad(foot.outerRect, cream));
    canvas.drawLine(
      const Offset(214, 290),
      const Offset(298, 290),
      Paint()
        ..isAntiAlias = true
        ..color = const Color(0xFF7B35B5)
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LogoPainter old) => false;
}
