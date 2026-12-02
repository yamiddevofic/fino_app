import 'package:fino_app/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// Fip, el robot asistente: una cabeza con antena y pantalla sobre un círculo
/// con el degradado de la marca. Con [blink] parpadea de vez en cuando.
class FipAvatar extends StatefulWidget {
  const FipAvatar({super.key, this.size = 40, this.blink = false});

  final double size;
  final bool blink;

  @override
  State<FipAvatar> createState() => _FipAvatarState();
}

class _FipAvatarState extends State<FipAvatar>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(FipAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final animate = widget.blink && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!animate && _controller.isAnimating) {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brand = AppTokens.of(context).brand;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: _FipPainter(brand: brand, eyes: _eyesOpen()),
          ),
        ),
      ),
    );
  }

  /// Apertura de los ojos: cierra y abre rápido al final de cada ciclo.
  double _eyesOpen() {
    final t = _controller.value;
    if (t < 0.92) return 1;
    final p = (t - 0.92) / 0.08;
    return (p < 0.5 ? 1 - p * 2 : (p - 0.5) * 2).clamp(0.12, 1);
  }
}

class _FipPainter extends CustomPainter {
  const _FipPainter({required this.brand, required this.eyes});

  final Color brand;
  final double eyes;

  static const _violet = Color(0xFF7C3AED);
  static const _screen = Color(0xFF1E1B4B);
  static const _glow = Color(0xFF67E8F9);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final center = Offset(s / 2, s / 2);

    // Fondo: círculo con el degradado de la marca.
    canvas.drawCircle(
      center,
      s / 2,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [brand, _violet],
        ).createShader(Offset.zero & size),
    );

    final white = Paint()..color = Colors.white;
    final soft = Paint()..color = Colors.white.withValues(alpha: 0.78);

    // Antena.
    canvas.drawLine(
      Offset(s * 0.5, s * 0.33),
      Offset(s * 0.5, s * 0.2),
      Paint()
        ..color = Colors.white
        ..strokeWidth = s * 0.045
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(s * 0.5, s * 0.18),
      s * 0.055,
      Paint()..color = _glow,
    );

    // Orejas.
    for (final x in [s * 0.17, s * 0.77]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, s * 0.47, s * 0.06, s * 0.16),
          Radius.circular(s * 0.03),
        ),
        soft,
      );
    }

    // Cabeza y pantalla.
    final head = Rect.fromLTWH(s * 0.22, s * 0.33, s * 0.56, s * 0.44);
    canvas.drawRRect(
      RRect.fromRectAndRadius(head, Radius.circular(s * 0.14)),
      white,
    );
    final screen = head.deflate(s * 0.055);
    canvas.drawRRect(
      RRect.fromRectAndRadius(screen, Radius.circular(s * 0.1)),
      Paint()..color = _screen,
    );

    // Ojos y sonrisa.
    final eye = Paint()..color = _glow;
    final eyeHeight = s * 0.1 * eyes;
    for (final x in [s * 0.4, s * 0.6]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(x, s * 0.51),
            width: s * 0.075,
            height: eyeHeight,
          ),
          Radius.circular(s * 0.04),
        ),
        eye,
      );
    }
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(s * 0.5, s * 0.58),
        width: s * 0.16,
        height: s * 0.09,
      ),
      0.25,
      2.64,
      false,
      Paint()
        ..color = _glow
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.03
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_FipPainter old) => old.eyes != eyes || old.brand != brand;
}
