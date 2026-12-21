import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:terka/theme/app_tokens.dart';

/// Clean solid marker for transit vehicles (preserves exact route colors).
///
/// When [showModeIcon] is `false` (zoomed out where only trains are shown),
/// renders a compact dot with a rotated internal heading arrow.
/// When [showModeIcon] is `true` (zoomed in where multiple transit modes are
/// shown), renders an upright vehicle-type icon inside the dot with an external
/// rotated heading pointer on the rim.
class MapVehicleDot extends StatelessWidget {
  static const double size = 28;
  static const double markerBoxSize = 42;

  final Color markerColor;
  final Color markerTextColor;
  final double headingDegrees;
  final bool isSelected;
  final String? mode;
  final bool showModeIcon;

  const MapVehicleDot({
    super.key,
    required this.markerColor,
    required this.markerTextColor,
    required this.headingDegrees,
    this.isSelected = false,
    this.mode,
    this.showModeIcon = false,
  });

  static IconData iconForMode(String? mode) {
    switch (mode?.toUpperCase().trim()) {
      case 'RAIL':
      case 'SUBURBAN_RAILWAY':
        return Icons.train_rounded;
      case 'RAIL_REPLACEMENT_BUS':
        return Icons.bus_alert_rounded;
      case 'TRAM':
      case 'TRAMTRAIN':
        return Icons.tram_rounded;
      case 'SUBWAY':
        return Icons.directions_subway_rounded;
      case 'FERRY':
        return Icons.directions_boat_rounded;
      case 'BUS':
      case 'COACH':
      case 'TROLLEYBUS':
        return Icons.directions_bus_rounded;
      default:
        return Icons.directions_transit_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final angle = headingDegrees * (math.pi / 180);
    final boxSize = showModeIcon ? markerBoxSize : size;

    return SizedBox(
      width: boxSize,
      height: boxSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (showModeIcon)
            IgnorePointer(
              child: Transform.rotate(
                angle: angle,
                child: CustomPaint(
                  size: const Size(markerBoxSize, markerBoxSize),
                  painter: _VehicleHeadingPointerPainter(
                    fillColor: markerColor,
                    borderColor: markerTextColor,
                  ),
                ),
              ),
            ),
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: markerColor,
              border: Border.all(
                color: markerTextColor,
                width: isSelected ? 2.2 : 1.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.black.withValues(alpha: 0.22),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
          ),
          if (showModeIcon)
            Icon(
              iconForMode(mode),
              size: 15.5,
              color: markerTextColor,
            )
          else
            Transform.rotate(
              angle: angle,
              child: Icon(
                Icons.navigation_rounded,
                size: 17,
                color: markerTextColor,
              ),
            ),
        ],
      ),
    );
  }
}

class _VehicleHeadingPointerPainter extends CustomPainter {
  final Color fillColor;
  final Color borderColor;

  const _VehicleHeadingPointerPainter({
    required this.fillColor,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final baseY = cy - 12.2;
    final tipY = cy - 20.4;
    const halfBase = 4.9;

    final path = Path()
      ..moveTo(cx - halfBase, baseY)
      ..lineTo(cx, tipY)
      ..lineTo(cx + halfBase, baseY)
      ..close();

    final shadowPaint = Paint()
      ..color = AppColors.black.withValues(alpha: 0.22)
      ..style = PaintingStyle.fill
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
    canvas.save();
    canvas.translate(0, 0.8);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();

    final fillPaint = Paint()
      ..color = fillColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawPath(path, fillPaint);

    final strokePaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(path, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _VehicleHeadingPointerPainter oldDelegate) {
    return fillColor != oldDelegate.fillColor ||
        borderColor != oldDelegate.borderColor;
  }
}

/// Clean solid disc marker for transit stops.
/// The selection aura is rendered organically by [MapPopupOverlayLayer].
class MapStopDot extends StatelessWidget {
  final double? bearing;
  final bool isSelected;

  const MapStopDot({
    super.key,
    this.bearing,
    this.isSelected = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accentColor = isSelected
        ? colorScheme.primary
        : colorScheme.onSurface.withValues(alpha: 0.85);

    return SizedBox(
      width: 38,
      height: 38,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colorScheme.surface,
              border: Border.all(
                color: isSelected
                    ? colorScheme.primary
                    : colorScheme.onSurface.withValues(alpha: 0.75),
                width: isSelected ? 2.0 : 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.black.withValues(alpha: isDark ? 0.45 : 0.20),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Center(
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accentColor,
                ),
              ),
            ),
          ),
          if (bearing != null)
            Positioned.fill(
              child: Transform.rotate(
                angle: bearing! * (math.pi / 180),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Transform.translate(
                    offset: const Offset(0, 3.0),
                    child: Icon(
                      Icons.arrow_drop_up_rounded,
                      size: 16,
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.onSurface.withValues(alpha: 0.88),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
