import 'dart:math';

import 'package:flutter/material.dart';

class SpeedGauge extends StatelessWidget {
  final double valueMbps;
  final double maxMbps;
  final String label;
  final Color activeColor;

  const SpeedGauge({
    super.key,
    required this.valueMbps,
    this.maxMbps = 40.0,
    required this.label,
    required this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final ratio = (valueMbps / maxMbps).clamp(0.0, 1.0);

    return SizedBox(
      width: 220,
      height: 185,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(220, 185),
            painter: _GaugePainter(
              ratio: ratio,
              trackColor: colorScheme.surfaceContainerHighest,
              activeColor: activeColor,
            ),
          ),
          Positioned(
            top: 66,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  valueMbps.toStringAsFixed(1),
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  'Mbps',
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: activeColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double ratio;
  final Color trackColor;
  final Color activeColor;

  _GaugePainter({
    required this.ratio,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.62);
    final radius = min(size.width, size.height) * 0.43;
    const startAngle = pi * 0.78;
    const sweepAngle = pi * 1.44;

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    final activePaint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 14
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(rect, startAngle, sweepAngle, false, trackPaint);
    canvas.drawArc(rect, startAngle, sweepAngle * ratio, false, activePaint);
  }

  @override
  bool shouldRepaint(covariant _GaugePainter oldDelegate) =>
      oldDelegate.ratio != ratio ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor;
}
