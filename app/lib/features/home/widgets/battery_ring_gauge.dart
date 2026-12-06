import 'dart:math' as math;

import 'package:flutter/material.dart';

class BatteryRingGauge extends StatefulWidget {
  const BatteryRingGauge({
    super.key,
    required this.socPercent,
    required this.rangeKmText,
    required this.subtitle,
    this.isLive = false,
    this.isCharging = false,
    this.size = 170,
  });

  final double socPercent;
  final String rangeKmText;
  final String subtitle;
  final bool isLive;
  final bool isCharging;
  final double size;

  @override
  State<BatteryRingGauge> createState() => _BatteryRingGaugeState();
}

class _BatteryRingGaugeState extends State<BatteryRingGauge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveCtrl;

  @override
  void initState() {
    super.initState();
    _waveCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
  }

  @override
  void dispose() {
    _waveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final target = widget.socPercent.clamp(0.0, 100.0);
    final Color arcColor;
    if (target <= 20) {
      arcColor = const Color(0xFFFF5252);
    } else if (target <= 45) {
      arcColor = const Color(0xFFFFB74D);
    } else {
      arcColor = cs.primary;
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: target),
      duration: const Duration(milliseconds: 750),
      curve: Curves.easeOutCubic,
      builder: (context, animatedSoc, _) {
        return SizedBox(
          width: widget.size,
          height: widget.size,
          child: AnimatedBuilder(
            animation: _waveCtrl,
            builder: (context, _) {
              return CustomPaint(
                painter: _LiquidRingPainter(
                  progress: animatedSoc / 100.0,
                  wavePhase: _waveCtrl.value * 2 * math.pi,
                  activeColor: arcColor,
                  trackColor: cs.onSurface.withValues(alpha: 0.09),
                  glowStrength: widget.isLive || widget.isCharging ? 1.0 : 0.45,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.isCharging)
                        Icon(
                          Icons.bolt_rounded,
                          size: 18,
                          color: arcColor,
                        ),
                      Text(
                        '${animatedSoc.round()}%',
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              shadows: [
                                Shadow(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  blurRadius: 6,
                                ),
                              ],
                              height: 1.0,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        widget.rangeKmText,
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        widget.subtitle,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              letterSpacing: 0.8,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _LiquidRingPainter extends CustomPainter {
  _LiquidRingPainter({
    required this.progress,
    required this.wavePhase,
    required this.activeColor,
    required this.trackColor,
    required this.glowStrength,
  });

  final double progress;
  final double wavePhase;
  final Color activeColor;
  final Color trackColor;
  final double glowStrength;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = (size.shortestSide / 2) - 10;
    final innerRadius = outerRadius - 14;
    const startAngle = 135 * math.pi / 180;
    const totalSweep = 270 * math.pi / 180;

    // 1. Subtle radial ambient glow behind the ring
    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          activeColor.withValues(alpha: 0.16 * glowStrength),
          activeColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: outerRadius + 8));
    canvas.drawCircle(center, outerRadius + 8, glowPaint);

    // 2. Inner liquid wave fill clipped to circle
    if (progress > 0.01) {
      canvas.save();
      final innerCircle = Path()
        ..addOval(Rect.fromCircle(center: center, radius: innerRadius));
      canvas.clipPath(innerCircle);

      final topY = center.dy + innerRadius;
      final fillHeight = (innerRadius * 2) * progress.clamp(0.0, 1.0);
      final waterY = topY - fillHeight;
      final leftX = center.dx - innerRadius;
      final rightX = center.dx + innerRadius;

      final wavePath = Path()..moveTo(leftX, topY + 6);
      for (double x = leftX; x <= rightX; x += 4) {
        final norm = (x - leftX) / (innerRadius * 2);
        final y = waterY +
            math.sin((norm * 2.2 * math.pi) + wavePhase) * 3.5 +
            math.cos((norm * 1.4 * math.pi) - wavePhase) * 1.8;
        wavePath.lineTo(x, y);
      }
      wavePath
        ..lineTo(rightX, topY + 6)
        ..close();

      final liquidPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            activeColor.withValues(alpha: 0.34),
            activeColor.withValues(alpha: 0.14),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: innerRadius));
      canvas.drawPath(wavePath, liquidPaint);
      canvas.restore();
    }

    // 3. Track arc
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: outerRadius);
    canvas.drawArc(rect, startAngle, totalSweep, false, trackPaint);

    // 4. Active sweep arc + glow
    if (progress > 0.005) {
      final arcGlowPaint = Paint()
        ..color = activeColor.withValues(alpha: 0.32 * glowStrength)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 16
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5);
      canvas.drawArc(
        rect,
        startAngle,
        totalSweep * progress.clamp(0.0, 1.0),
        false,
        arcGlowPaint,
      );

      final activePaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 11
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        rect,
        startAngle,
        totalSweep * progress.clamp(0.0, 1.0),
        false,
        activePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.wavePhase != wavePhase ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.glowStrength != glowStrength;
  }
}
