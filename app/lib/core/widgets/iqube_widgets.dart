import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';

import '../constants.dart';
import '../motion.dart';
import '../theme.dart';

const ColorFilter _darkMapFilter = ColorFilter.matrix(<double>[
  -0.2126, -0.7152, -0.0722, 0, 195, // invert & mute brightness for #0E1013
  -0.2126, -0.7152, -0.0722, 0, 198,
  -0.2126, -0.7152, -0.0722, 0, 206,
  0, 0, 0, 0.9, 0,
]);

const ColorFilter _lightMapFilter = ColorFilter.matrix(<double>[
  0.33, 0.33, 0.33, 0, 18,
  0.33, 0.33, 0.33, 0, 20,
  0.33, 0.33, 0.33, 0, 24,
  0, 0, 0, 1, 0,
]);

TextStyle tabularStyle(TextStyle? base) => (base ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

class IQubeScreenHeader extends StatelessWidget {
  const IQubeScreenHeader({
    super.key,
    required this.title,
    this.showBack = false,
    this.onBack,
    this.leading,
    this.trailing,
  });

  final String title;
  final bool showBack;
  final VoidCallback? onBack;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            if (showBack) ...[
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onBack ?? () => Navigator.of(context).maybePop(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 6, 10, 6),
                  child: Icon(
                    Icons.arrow_back_ios_new_rounded,
                    size: 20,
                    color: iq.text,
                  ),
                ),
              ),
            ] else if (leading != null) ...[
              leading!,
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: iq.text,
                  fontSize: 28,
                  fontWeight: FontWeight.w600,
                  height: 36 / 28,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class IQubeStatusPill extends StatelessWidget {
  const IQubeStatusPill({
    super.key,
    required this.label,
    required this.dotColor,
    this.pulse = false,
    this.textColor,
    this.onTap,
  });

  final String label;
  final Color dotColor;
  final bool pulse;
  final Color? textColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final body = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: iq.raised,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PulseDot(color: dotColor, size: 6, animate: pulse),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              color: textColor ?? dotColor,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              height: 20 / 13,
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return body;
    return ScaleOnTap(onTap: onTap, child: body);
  }
}

/// Minimal 224px Figma precision circular instrument ring used for Range (Home)
/// and Charge SoC (Charging). Plays an opening clockwise sweep from 12 o'clock.
class IQubeInstrumentRing extends StatelessWidget {
  const IQubeInstrumentRing({
    super.key,
    required this.progress,
    required this.primaryValue,
    required this.subtitle,
    required this.sweepColor,
    this.size = 224,
    this.animateNumericValue,
    this.numericSuffix = '',
    this.onTap,
  });

  /// Fraction 0.0..1.0
  final double progress;
  final String primaryValue;
  final String subtitle;
  final Color sweepColor;
  final double size;
  final double? animateNumericValue;
  final String numericSuffix;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final clamped = progress.clamp(0.0, 1.0);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final ring = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: clamped),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, animProgress, _) {
        final displayText = animateNumericValue != null
            ? '${(animateNumericValue! * (clamped == 0 ? 0 : animProgress / clamped)).round()}$numericSuffix'
            : primaryValue;

        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _InstrumentRingPainter(
              progress: animProgress,
              trackColor: iq.raised,
              sweepColor: sweepColor,
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayText,
                    style: tabularStyle(
                      TextStyle(
                        color: iq.text,
                        fontSize: 56,
                        fontWeight: FontWeight.w500,
                        height: 64 / 56,
                        letterSpacing: -1.0,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: iq.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      height: 20 / 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (onTap == null) return ring;
    return ScaleOnTap(onTap: onTap, child: ring);
  }
}

class _InstrumentRingPainter extends CustomPainter {
  _InstrumentRingPainter({
    required this.progress,
    required this.trackColor,
    required this.sweepColor,
  });

  final double progress;
  final Color trackColor;
  final Color sweepColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const stroke = 10.0;
    final radius = (size.shortestSide / 2) - stroke;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    final sweepAngle = (progress * 2 * math.pi).clamp(0.02, 2 * math.pi);
    final sweepPaint = Paint()
      ..color = sweepColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweepAngle,
      false,
      sweepPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _InstrumentRingPainter old) =>
      old.progress != progress ||
      old.trackColor != trackColor ||
      old.sweepColor != sweepColor;
}

class IQubeStatColumn extends StatelessWidget {
  const IQubeStatColumn({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.onTap,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final col = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: iq.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 20 / 13,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tabularStyle(
              TextStyle(
                color: valueColor ?? iq.text,
                fontSize: 20,
                fontWeight: FontWeight.w500,
                height: 28 / 20,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return col;
    return ScaleOnTap(onTap: onTap, child: col);
  }
}

class IQubeStatBox extends StatelessWidget {
  const IQubeStatBox({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: iq.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: iq.textSecondary,
              fontSize: 13,
              height: 20 / 13,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: tabularStyle(
              TextStyle(
                color: valueColor ?? iq.text,
                fontSize: 20,
                fontWeight: FontWeight.w500,
                height: 28 / 20,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Harmonized map canvas whose OSM tiles blend into Figma Dark (#0E1013) or Light (#F4F5F7).
class IQubeThemedTileLayer extends StatelessWidget {
  const IQubeThemedTileLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TileLayer(
      urlTemplate: AppConstants.osmTileUrl,
      userAgentPackageName: AppConstants.osmUserAgent,
      tileBuilder: (context, tileWidget, tile) => ColorFiltered(
        colorFilter: isDark ? _darkMapFilter : _lightMapFilter,
        child: tileWidget,
      ),
    );
  }
}

class IQubeBottomNavBar extends StatelessWidget {
  const IQubeBottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.isBleConnected = false,
    this.isRecordingRide = false,
    this.isChargingLive = false,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool isBleConnected;
  final bool isRecordingRide;
  final bool isChargingLive;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final items = [
      (
        icon: Icons.home_outlined,
        activeIcon: Icons.home_rounded,
        label: 'Home',
        dotColor: isBleConnected ? iq.good : null,
        pulse: false,
      ),
      (
        icon: Icons.alt_route_outlined,
        activeIcon: Icons.alt_route_rounded,
        label: 'Rides',
        dotColor: isRecordingRide ? iq.danger : null,
        pulse: isRecordingRide,
      ),
      (
        icon: Icons.bolt_outlined,
        activeIcon: Icons.bolt_rounded,
        label: 'Charge',
        dotColor: isChargingLive ? iq.good : null,
        pulse: isChargingLive,
      ),
      (
        icon: Icons.grid_view_outlined,
        activeIcon: Icons.grid_view_rounded,
        label: 'More',
        dotColor: null,
        pulse: false,
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: iq.surface,
        border: Border(top: BorderSide(color: iq.border.withValues(alpha: 0.45), width: 0.6)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 68,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: InkWell(
                      onTap: () => onSelected(i),
                      borderRadius: BorderRadius.circular(14),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Icon(
                                  selectedIndex == i
                                      ? items[i].activeIcon
                                      : items[i].icon,
                                  size: 22,
                                  color: selectedIndex == i
                                      ? iq.accent
                                      : iq.textSecondary,
                                ),
                                if (items[i].dotColor != null)
                                  Positioned(
                                    right: -6,
                                    top: -3,
                                    child: PulseDot(
                                      color: items[i].dotColor!,
                                      size: 6,
                                      animate: items[i].pulse,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              items[i].label,
                              style: TextStyle(
                                color: selectedIndex == i
                                    ? iq.accent
                                    : iq.textSecondary,
                                fontSize: 13,
                                fontWeight: selectedIndex == i
                                    ? FontWeight.w500
                                    : FontWeight.w400,
                                height: 16 / 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Intercepts Android system back / edge-swipe gestures so the app steps back
/// cleanly through in-shell navigation before requiring a double-back press
/// within [exitWindow] to exit.
class DoubleBackExitScope extends StatefulWidget {
  const DoubleBackExitScope({
    super.key,
    required this.child,
    this.enabled = true,
    this.onInterceptBack,
    this.resetToken,
    this.promptMessage = 'Press back again to exit My iQube',
    this.exitWindow = const Duration(seconds: 2),
    this.nowProvider,
    this.onExitApp,
  });

  final Widget child;
  final bool enabled;
  final bool Function()? onInterceptBack;
  final Object? resetToken;
  final String promptMessage;
  final Duration exitWindow;
  final DateTime Function()? nowProvider;
  final VoidCallback? onExitApp;

  @override
  State<DoubleBackExitScope> createState() => _DoubleBackExitScopeState();
}

class _DoubleBackExitScopeState extends State<DoubleBackExitScope> {
  DateTime? _lastBackAt;

  @override
  void didUpdateWidget(covariant DoubleBackExitScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resetToken != oldWidget.resetToken) {
      _lastBackAt = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
        }
      });
    }
  }

  void _handleBack() {
    if (widget.onInterceptBack?.call() == true) {
      _lastBackAt = null;
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      return;
    }

    final now = (widget.nowProvider ?? DateTime.now)();
    final last = _lastBackAt;
    if (last == null || now.difference(last) > widget.exitWindow) {
      _lastBackAt = now;
      AppHaptics.tap();
      final messenger = ScaffoldMessenger.maybeOf(context);
      messenger?.hideCurrentSnackBar();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(widget.promptMessage),
          behavior: SnackBarBehavior.floating,
          duration: widget.exitWindow,
        ),
      );
      return;
    }

    _lastBackAt = null;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    (widget.onExitApp ?? SystemNavigator.pop)();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _handleBack();
        }
      },
      child: widget.child,
    );
  }
}

/// Official Nordic Matte Slate My iQube logo mark clipped cleanly into a squircle badge.
class IQubeLogo extends StatelessWidget {
  const IQubeLogo({
    super.key,
    this.size = 48,
    this.borderRadius,
  });

  final double size;
  final double? borderRadius;

  @override
  Widget build(BuildContext context) {
    final iq = context.iq;
    final radius = borderRadius ?? (size * 0.24).clamp(6.0, 22.0);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF1F2326),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: iq.border.withValues(alpha: 0.7),
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        'assets/images/iqube_logo.png',
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
      ),
    );
  }
}
