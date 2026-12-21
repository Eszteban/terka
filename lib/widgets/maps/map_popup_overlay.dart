import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:terka/theme/app_tokens.dart';

/// Marks pop-up card content rendered inside [MapPopupOverlayLayer] so the card
/// skips its own outer frosted-glass box and avoids double-glass seams.
class MapPopupGlassScope extends InheritedWidget {
  const MapPopupGlassScope({super.key, required super.child});

  static bool isEmbedded(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MapPopupGlassScope>() !=
        null;
  }

  @override
  bool updateShouldNotify(covariant MapPopupGlassScope oldWidget) => false;
}

/// Renders a selected stop or vehicle marker together with an organic,
/// single-pass frosted-glass callout card and selection aura.
///
/// Must be placed directly inside [FlutterMap.children] so [MapCamera.of]
/// rebuilds smoothly on every pan, zoom, and rotation frame.
class MapPopupOverlayLayer extends StatefulWidget {
  final LatLng anchorPoint;
  final double auraRadius;
  final Color accentColor;
  final Widget dotWidget;
  final Widget content;
  final EdgeInsets safeAreaPadding;
  final VoidCallback onDotTap;
  final VoidCallback onConsumeMapTap;
  final VoidCallback onRecenterRequested;
  final VoidCallback? onCardTap;
  final double dotHitSize;

  const MapPopupOverlayLayer({
    super.key,
    required this.anchorPoint,
    required this.auraRadius,
    required this.accentColor,
    required this.dotWidget,
    required this.content,
    required this.safeAreaPadding,
    required this.onDotTap,
    required this.onConsumeMapTap,
    required this.onRecenterRequested,
    this.onCardTap,
    this.dotHitSize = 38.0,
  });

  @override
  State<MapPopupOverlayLayer> createState() => _MapPopupOverlayLayerState();
}

class _MapPopupOverlayLayerState extends State<MapPopupOverlayLayer> {
  static const double _cardRadius = 18.0;
  static const double _anchorEdgeOffset = 4.0;
  static const double _filletWidth = 8.0;

  Size _measuredCardSize = const Size(260, 120);

  void _onCardSizeChanged(Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    if ((size.width - _measuredCardSize.width).abs() < 0.5 &&
        (size.height - _measuredCardSize.height).abs() < 0.5) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _measuredCardSize = size;
        });
      }
    });
  }

  Path _buildConnectedGlassPath({
    required Rect cardRect,
    required Offset anchor,
    required double auraRadius,
    required bool placeBelow,
  }) {
    final cardPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          cardRect,
          const Radius.circular(_cardRadius),
        ),
      );
    final auraPath = Path()
      ..addOval(Rect.fromCircle(center: anchor, radius: auraRadius));

    final dir = placeBelow ? -1.0 : 1.0;
    final ey = placeBelow ? cardRect.top : cardRect.bottom;
    final minEdgeX = cardRect.left + _cardRadius;
    final maxEdgeX = math.max(minEdgeX, cardRect.right - _cardRadius);

    final leftShoulderX =
        (anchor.dx - auraRadius - _filletWidth).clamp(minEdgeX, anchor.dx);
    final rightShoulderX =
        (anchor.dx + auraRadius + _filletWidth).clamp(anchor.dx, maxEdgeX);
    final leftCircleX =
        (anchor.dx - auraRadius * 0.94).clamp(minEdgeX, anchor.dx);
    final rightCircleX =
        (anchor.dx + auraRadius * 0.94).clamp(anchor.dx, maxEdgeX);
    final circleFlankY = anchor.dy + dir * auraRadius * 0.34;
    final insideCardY = ey - dir * 2.0;

    final filletPath = Path()
      ..moveTo(leftShoulderX, insideCardY)
      ..quadraticBezierTo(leftCircleX, ey, leftCircleX, circleFlankY)
      ..lineTo(rightCircleX, circleFlankY)
      ..quadraticBezierTo(rightCircleX, ey, rightShoulderX, insideCardY)
      ..close();

    final withFillet = Path.combine(PathOperation.union, cardPath, filletPath);
    return Path.combine(PathOperation.union, withFillet, auraPath);
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final viewportSize = camera.nonRotatedSize;
    if (viewportSize.width <= 0 || viewportSize.height <= 0) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final glassFill = isDark
        ? colorScheme.surface.withValues(alpha: 0.70)
        : colorScheme.surface.withValues(alpha: 0.66);
    final borderColor = colorScheme.outlineVariant.withValues(
      alpha: isDark ? 0.42 : 0.58,
    );
    final shadowColor = AppColors.black.withValues(alpha: isDark ? 0.34 : 0.14);
    final auraRingColor = widget.accentColor.withValues(
      alpha: isDark ? 0.45 : 0.52,
    );

    final anchor = camera.latLngToScreenOffset(widget.anchorPoint);

    final safeLeft = widget.safeAreaPadding.left.clamp(
      0.0,
      math.max(0.0, viewportSize.width - 120.0),
    );
    final safeRight = (viewportSize.width - widget.safeAreaPadding.right).clamp(
      safeLeft + 1.0,
      viewportSize.width,
    );
    final safeTop = widget.safeAreaPadding.top.clamp(
      0.0,
      math.max(0.0, viewportSize.height - 60.0),
    );
    final safeBottom =
        (viewportSize.height - widget.safeAreaPadding.bottom).clamp(
      safeTop + 1.0,
      viewportSize.height,
    );

    final availableWidth = math.max(120.0, safeRight - safeLeft);
    final cardW = math.min(_measuredCardSize.width, availableWidth);
    final cardH = _measuredCardSize.height;

    final spaceAbove = anchor.dy - safeTop;
    final spaceBelow = safeBottom - anchor.dy;
    final bool placeBelow =
        spaceAbove < cardH + widget.auraRadius + _anchorEdgeOffset &&
        spaceBelow > spaceAbove;

    final maxLeft = math.max(safeLeft, safeRight - cardW);
    final maxTop = math.max(safeTop, safeBottom - cardH);

    final clampedLeft = (anchor.dx - cardW / 2).clamp(safeLeft, maxLeft);
    final preferredTop = placeBelow
        ? anchor.dy + _anchorEdgeOffset
        : anchor.dy - _anchorEdgeOffset - cardH;
    final clampedTop = preferredTop.clamp(safeTop, maxTop);

    final cardRect = Rect.fromLTWH(
      clampedLeft.toDouble(),
      clampedTop.toDouble(),
      cardW,
      cardH,
    );

    final dotOnScreen = anchor.dx >= 8.0 &&
        anchor.dx <= viewportSize.width - 8.0 &&
        anchor.dy >= 8.0 &&
        anchor.dy <= viewportSize.height - 8.0;
    final dotNearViewport = anchor.dx >= -widget.auraRadius &&
        anchor.dx <= viewportSize.width + widget.auraRadius &&
        anchor.dy >= -widget.auraRadius &&
        anchor.dy <= viewportSize.height + widget.auraRadius;

    final horizontalOk = anchor.dx >= cardRect.left + _cardRadius &&
        anchor.dx <= cardRect.right - _cardRadius;
    final edgeY = placeBelow ? cardRect.top : cardRect.bottom;
    final signedOffset = placeBelow ? (edgeY - anchor.dy) : (anchor.dy - edgeY);
    final verticalOk = signedOffset >= -2.0 && signedOffset <= 14.0;

    final isConnected = dotOnScreen && horizontalOk && verticalOk;

    final Path? unifiedPath = isConnected
        ? _buildConnectedGlassPath(
            cardRect: cardRect,
            anchor: anchor,
            auraRadius: widget.auraRadius,
            placeBelow: placeBelow,
          )
        : null;

    final extraFacingPad = widget.auraRadius >= 22.0 ? 8.0 : 4.0;
    final cardContentChild = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        widget.onConsumeMapTap();
        widget.onCardTap?.call();
      },
      child: MapPopupGlassScope(
        child: _MeasureSize(
          onChange: _onCardSizeChanged,
          child: Padding(
            padding: EdgeInsets.only(
              top: placeBelow ? extraFacingPad : 0.0,
              bottom: placeBelow ? 0.0 : extraFacingPad,
            ),
            child: widget.content,
          ),
        ),
      ),
    );

    final dotBox = math.max(widget.dotHitSize, widget.auraRadius * 2);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (isConnected && unifiedPath != null) ...[
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _PopupShadowPainter(
                  path: unifiedPath,
                  shadowColor: shadowColor,
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: ClipPath(
                clipper: _FixedPathClipper(unifiedPath),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                  child: ColoredBox(color: glassFill),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _PopupBorderPainter(
                  path: unifiedPath,
                  borderColor: borderColor,
                  auraCenter: anchor,
                  auraRadius: widget.auraRadius,
                  accentColor: auraRingColor,
                  placeBelow: placeBelow,
                ),
              ),
            ),
          ),
        ] else ...[
          if (dotNearViewport)
            Positioned(
              left: anchor.dx - widget.auraRadius,
              top: anchor.dy - widget.auraRadius,
              width: widget.auraRadius * 2,
              height: widget.auraRadius * 2,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: glassFill,
                    border: Border.all(color: auraRingColor, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: shadowColor,
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Positioned.fromRect(
            rect: cardRect,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(_cardRadius),
                  boxShadow: [
                    BoxShadow(
                      color: shadowColor,
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(_cardRadius),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: glassFill,
                        borderRadius: BorderRadius.circular(_cardRadius),
                        border: Border.all(color: borderColor, width: 1.1),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
        Positioned(
          left: cardRect.left,
          top: cardRect.top,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: availableWidth),
            child: cardContentChild,
          ),
        ),
        if (!isConnected)
          Positioned(
            left: (cardRect.right - 22.0)
                .clamp(
                  safeLeft,
                  math.max(safeLeft, viewportSize.width - 36.0),
                )
                .toDouble(),
            top: (cardRect.top - 10.0)
                .clamp(
                  safeTop - 6.0,
                  math.max(safeTop - 6.0, viewportSize.height - 36.0),
                )
                .toDouble(),
            child: Tooltip(
              message: MaterialLocalizations.of(context).searchFieldLabel ==
                      'Search'
                  ? 'Recenter'
                  : 'Visszaugrás',
              child: Material(
                color: colorScheme.primaryContainer.withValues(
                  alpha: isDark ? 0.90 : 0.94,
                ),
                elevation: 3,
                shadowColor: AppColors.black.withValues(alpha: 0.25),
                shape: CircleBorder(
                  side: BorderSide(color: borderColor, width: 1.0),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const Key('popup_recenter_button'),
                  onTap: () {
                    widget.onConsumeMapTap();
                    widget.onRecenterRequested();
                  },
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: Icon(
                      Icons.my_location_rounded,
                      size: 16,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (dotNearViewport)
          Positioned(
            left: anchor.dx - dotBox / 2,
            top: anchor.dy - dotBox / 2,
            width: dotBox,
            height: dotBox,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onDotTap,
              child: Center(child: widget.dotWidget),
            ),
          ),
      ],
    );
  }
}

class _FixedPathClipper extends CustomClipper<Path> {
  final Path path;

  const _FixedPathClipper(this.path);

  @override
  Path getClip(Size size) => path;

  @override
  bool shouldReclip(covariant _FixedPathClipper oldClipper) => true;
}

class _PopupShadowPainter extends CustomPainter {
  final Path path;
  final Color shadowColor;

  const _PopupShadowPainter({
    required this.path,
    required this.shadowColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = shadowColor
      ..style = PaintingStyle.fill
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.save();
    canvas.translate(0, 5);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PopupShadowPainter oldDelegate) => true;
}

class _PopupBorderPainter extends CustomPainter {
  final Path path;
  final Color borderColor;
  final Offset auraCenter;
  final double auraRadius;
  final Color accentColor;
  final bool placeBelow;

  const _PopupBorderPainter({
    required this.path,
    required this.borderColor,
    required this.auraCenter,
    required this.auraRadius,
    required this.accentColor,
    required this.placeBelow,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..isAntiAlias = true;
    canvas.drawPath(path, borderPaint);

    final ringPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    final arcRect = Rect.fromCircle(
      center: auraCenter,
      radius: auraRadius - 2.2,
    );
    canvas.drawArc(
      arcRect,
      placeBelow ? math.pi : 0.0,
      math.pi,
      false,
      ringPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _PopupBorderPainter oldDelegate) => true;
}

class _MeasureSize extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onChange;

  const _MeasureSize({
    required this.onChange,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderMeasureSize(onChange);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderMeasureSize renderObject,
  ) {
    renderObject.onChange = onChange;
  }
}

class _RenderMeasureSize extends RenderProxyBox {
  ValueChanged<Size> onChange;
  Size? _lastSize;

  _RenderMeasureSize(this.onChange);

  @override
  void performLayout() {
    super.performLayout();
    final newSize = size;
    if (_lastSize != newSize) {
      _lastSize = newSize;
      onChange(newSize);
    }
  }
}
