import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'dart:async';

import 'package:terka/theme/app_texts.dart';
import 'map_initialization_utils.dart';
import 'map_marker_dots.dart';
import 'map_popup_overlay.dart';
import 'route_map_data.dart';
import 'user_location_dot.dart';
import 'map_controls.dart';
import '../../core/config/app_config.dart';
import 'package:terka/theme/app_tokens.dart';

class PlanMapView extends StatefulWidget {
  final RouteMapData routeData;
  final EdgeInsets fitPadding;
  final double controlsBottomInset;
  final double initialZoom;
  final double singlePointZoom;
  final bool showRotationControls;
  final bool showMyLocationButton;
  final bool showStopLabels;
  final bool useBaseMapStopIcon;
  final RouteVehicleMarker? vehicleMarker;
  final bool enableVehicleInfoLabelTap;
  final WidgetBuilder? vehicleInfoCardBuilder;
  final bool enableStopInfoLabelTap;
  final Widget Function(BuildContext context, RouteStopMarker stop)?
  stopInfoCardBuilder;

  const PlanMapView({
    super.key,
    required this.routeData,
    this.fitPadding = const EdgeInsets.all(AppSpacing.touchTarget),
    this.controlsBottomInset = 0,
    this.initialZoom = 12,
    this.singlePointZoom = 15,
    this.showRotationControls = true,
    this.showMyLocationButton = true,
    this.showStopLabels = true,
    this.useBaseMapStopIcon = false,
    this.vehicleMarker,
    this.enableVehicleInfoLabelTap = false,
    this.vehicleInfoCardBuilder,
    this.enableStopInfoLabelTap = false,
    this.stopInfoCardBuilder,
  });

  @override
  State<PlanMapView> createState() => _PlanMapViewState();
}

class _PlanMapViewState extends State<PlanMapView>
    with TickerProviderStateMixin {
  static const double _minZoom = 3;
  static const double _maxZoom = 19;
  static const double _modeIconMinZoom = 10;

  late final Future<bool> _mapReady = canLoadMapTiles();
  final MapController _mapController = MapController();
  late final StreamSubscription<MapEvent> _mapEventSubscription;
  AnimationController? _cameraAnimController;
  bool _isRotated = false;
  bool _showVehicleModeIcons = true;
  bool _isRotationGestureEnabled = false;
  bool _isVehicleLabelVisible = false;
  bool _isStopLabelVisible = false;
  String? _selectedStopSelectionKey;
  bool _suppressNextMapTapClose = false;
  bool _isLocating = false;
  StreamSubscription<Position>? _positionSubscription;
  Position? _currentPosition;

  @override
  void initState() {
    super.initState();
    _mapEventSubscription = _mapController.mapEventStream.listen((event) {
      if (event is MapEventMoveStart &&
          event.source != MapEventSource.mapController) {
        _cameraAnimController?.stop();
      }
      final rotated = event.camera.rotation.abs() > 0.1;
      final showIcons = event.camera.zoom >= _modeIconMinZoom;
      if ((rotated != _isRotated || showIcons != _showVehicleModeIcons) &&
          mounted) {
        setState(() {
          _isRotated = rotated;
          _showVehicleModeIcons = showIcons;
        });
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _startPositionTracking();
      }
    });
  }

  EdgeInsets _popupSafeAreaPadding(BuildContext context) {
    final viewPadding = MediaQuery.of(context).viewPadding;
    return EdgeInsets.fromLTRB(
      16,
      viewPadding.top + 16.0,
      16,
      viewPadding.bottom + widget.controlsBottomInset + 16.0,
    );
  }

  void _animateCameraTo(
    LatLng targetCenter, {
    double? targetZoom,
    double? targetRotation,
    Duration duration = const Duration(milliseconds: 360),
    Curve curve = Curves.easeInOutCubic,
  }) {
    if (!mounted) return;
    _cameraAnimController?.stop();
    _cameraAnimController?.dispose();

    final startCenter = _mapController.camera.center;
    final startZoom = _mapController.camera.zoom;
    final endZoom = targetZoom ?? startZoom;
    final startRot = _mapController.camera.rotation;
    double rotDelta = 0;
    if (targetRotation != null) {
      rotDelta = (targetRotation - startRot) % 360;
      if (rotDelta > 180) rotDelta -= 360;
      if (rotDelta < -180) rotDelta += 360;
    }

    final controller = AnimationController(
      vsync: this,
      duration: duration,
    );
    _cameraAnimController = controller;
    final animation = CurvedAnimation(
      parent: controller,
      curve: curve,
    );

    final latTween = Tween<double>(
      begin: startCenter.latitude,
      end: targetCenter.latitude,
    );
    final lonTween = Tween<double>(
      begin: startCenter.longitude,
      end: targetCenter.longitude,
    );
    final zoomTween = Tween<double>(begin: startZoom, end: endZoom);

    animation.addListener(() {
      if (!mounted) return;
      final t = animation.value;
      _mapController.moveAndRotate(
        LatLng(latTween.evaluate(animation), lonTween.evaluate(animation)),
        zoomTween.evaluate(animation),
        targetRotation != null ? startRot + rotDelta * t : startRot,
      );
    });
    controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        if (_cameraAnimController == controller) {
          _cameraAnimController = null;
        }
        controller.dispose();
      }
    });
    controller.forward();
  }

  void _animateCameraFit(
    CameraFit fit, {
    Duration duration = const Duration(milliseconds: 420),
  }) {
    if (!mounted) return;
    final target = fit.fit(_mapController.camera);
    _animateCameraTo(
      target.center,
      targetZoom: target.zoom,
      duration: duration,
    );
  }

  void _nudgeCameraForPopup(LatLng point, {required bool isVehicle}) {
    if (!mounted) return;
    final camera = _mapController.camera;
    final size = camera.nonRotatedSize;
    if (size.width <= 0 || size.height <= 0) return;

    final screenOffset = camera.latLngToScreenOffset(point);
    final viewPadding = MediaQuery.of(context).viewPadding;
    final marginX = (size.width * 0.22).clamp(24.0, 84.0);
    final minY = (viewPadding.top + (isVehicle ? 250.0 : 220.0)).clamp(
      100.0,
      size.height * 0.50,
    );
    final maxY =
        (size.height - viewPadding.bottom - widget.controlsBottomInset - 56.0)
            .clamp(minY + 40.0, size.height - 40.0);

    double dx = 0;
    double dy = 0;
    if (screenOffset.dx < marginX) {
      dx = screenOffset.dx - marginX;
    } else if (screenOffset.dx > size.width - marginX) {
      dx = screenOffset.dx - (size.width - marginX);
    }

    if (screenOffset.dy < minY) {
      dy = screenOffset.dy - minY;
    } else if (screenOffset.dy > maxY) {
      dy = screenOffset.dy - maxY;
    }

    if (dx.abs() < 4 && dy.abs() < 4) return;
    final newCenter = camera.screenOffsetToLatLng(
      Offset(size.width / 2 + dx, size.height / 2 + dy),
    );
    _animateCameraTo(newCenter);
  }

  void _recenterOnPopup(LatLng point, {required bool isVehicle}) {
    if (!mounted) return;
    final camera = _mapController.camera;
    final size = camera.nonRotatedSize;
    if (size.width <= 0 || size.height <= 0) return;

    final safe = _popupSafeAreaPadding(context);
    final screenOffset = camera.latLngToScreenOffset(point);
    final targetX = size.width / 2;
    final targetY = (safe.top + (size.height - safe.bottom)) *
        (isVehicle ? 0.66 : 0.60);
    final dx = screenOffset.dx - targetX;
    final dy = screenOffset.dy - targetY;
    final newCenter = camera.screenOffsetToLatLng(
      Offset(size.width / 2 + dx, size.height / 2 + dy),
    );
    _animateCameraTo(newCenter);
  }

  @override
  void dispose() {
    _cameraAnimController?.dispose();
    _cameraAnimController = null;
    _positionSubscription?.cancel();
    _mapEventSubscription.cancel();
    _mapController.dispose();
    super.dispose();
  }

  void _startPositionTracking() async {
    if (_positionSubscription != null) return;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return;
      }

      final lastKnown = await Geolocator.getLastKnownPosition();
      if (!mounted) return;
      if (lastKnown != null && _currentPosition == null) {
        setState(() {
          _currentPosition = lastKnown;
        });
      }

      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 3,
        ),
      ).listen(
        (Position position) {
          if (mounted) {
            setState(() {
              _currentPosition = position;
            });
          }
        },
        onError: (error) {
          debugPrint('[PlanMap Debug] Position stream error: $error');
        },
      );
    } catch (e) {
      debugPrint('[PlanMap Debug] Error starting position tracking: $e');
    }
  }

  String _routeIdentityKey(RouteMapData data) {
    if (!data.hasContent) return 'empty';
    final segCount = data.segments.length;
    String segSig = '';
    if (segCount > 0) {
      final firstPts = data.segments.first.points;
      final lastPts = data.segments.last.points;
      final firstPt = firstPts.isNotEmpty
          ? '${firstPts.first.latitude.toStringAsFixed(4)},${firstPts.first.longitude.toStringAsFixed(4)}'
          : '';
      final lastPt = lastPts.isNotEmpty
          ? '${lastPts.last.latitude.toStringAsFixed(4)},${lastPts.last.longitude.toStringAsFixed(4)}'
          : '';
      segSig = '$firstPt->$lastPt';
    }
    final stopSig = data.stops.map((s) => s.stopId ?? s.label).join('|');
    return '$segCount:$segSig:$stopSig';
  }

  @override
  void didUpdateWidget(covariant PlanMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final routeIdentityChanged =
        _routeIdentityKey(oldWidget.routeData) !=
        _routeIdentityKey(widget.routeData);
    final tripChanged =
        oldWidget.vehicleMarker?.tripId != widget.vehicleMarker?.tripId;
    final paddingChanged = oldWidget.fitPadding != widget.fitPadding;

    if (widget.vehicleMarker == null ||
        (oldWidget.vehicleMarker != null && tripChanged)) {
      _isVehicleLabelVisible = false;
    }
    if (routeIdentityChanged && _isStopLabelVisible) {
      _isStopLabelVisible = false;
      _selectedStopSelectionKey = null;
    }
    final becamePopulated = oldWidget.vehicleMarker == null &&
        !oldWidget.routeData.hasContent &&
        widget.vehicleMarker != null;
    final switchedTrip = oldWidget.vehicleMarker != null &&
        widget.vehicleMarker != null &&
        tripChanged;
    if (routeIdentityChanged || becamePopulated || switchedTrip || paddingChanged) {
      _scheduleFitToRoute();
    }
  }

  void _toggleVehicleLabel() {
    if (!widget.enableVehicleInfoLabelTap || widget.vehicleMarker == null) {
      return;
    }
    _suppressNextMapTapClose = true;
    final opening = !_isVehicleLabelVisible;
    setState(() {
      _isVehicleLabelVisible = opening;
    });
    if (opening) {
      final targetPoint = widget.vehicleMarker!.point;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _nudgeCameraForPopup(targetPoint, isVehicle: true);
        }
      });
    }
  }

  String _stopSelectionKey(RouteStopMarker stop) {
    final stopId = stop.stopId?.trim();
    if (stopId != null && stopId.isNotEmpty) {
      return stopId;
    }
    return '${stop.label}:${stop.point.latitude.toStringAsFixed(6)}:${stop.point.longitude.toStringAsFixed(6)}';
  }

  void _toggleStopLabel(RouteStopMarker stop) {
    if (!widget.enableStopInfoLabelTap || widget.stopInfoCardBuilder == null) {
      return;
    }
    final selectionKey = _stopSelectionKey(stop);
    final closing =
        _selectedStopSelectionKey == selectionKey && _isStopLabelVisible;
    _suppressNextMapTapClose = true;
    setState(() {
      _isVehicleLabelVisible = false;
      if (closing) {
        _isStopLabelVisible = false;
        _selectedStopSelectionKey = null;
      } else {
        _selectedStopSelectionKey = selectionKey;
        _isStopLabelVisible = true;
      }
    });
    if (!closing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _nudgeCameraForPopup(stop.point, isVehicle: false);
        }
      });
    }
  }

  void _consumeNextMapTapClose() {
    _suppressNextMapTapClose = true;
  }

  void _onMapTap() {
    if (_suppressNextMapTapClose) {
      _suppressNextMapTapClose = false;
      return;
    }
    if (_isVehicleLabelVisible) {
      setState(() {
        _isVehicleLabelVisible = false;
      });
    }
    if (_isStopLabelVisible) {
      setState(() {
        _isStopLabelVisible = false;
        _selectedStopSelectionKey = null;
      });
    }
  }

  void _scheduleFitToRoute() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      _fitToRoute(widget.routeData);
    });
  }

  List<LatLng> _collectPointsForBounds(RouteMapData routeData) {
    final points = <LatLng>[];
    for (final segment in routeData.segments) {
      points.addAll(segment.points);
    }
    for (final stop in routeData.stops) {
      points.add(stop.point);
    }
    if (widget.vehicleMarker != null) {
      points.add(widget.vehicleMarker!.point);
    }
    return points;
  }

  CameraFit? _initialCameraFit(RouteMapData routeData) {
    final points = _collectPointsForBounds(routeData);

    if (points.length < 2) {
      return null;
    }

    return CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(points),
      padding: widget.fitPadding,
    );
  }

  void _fitToRoute(RouteMapData routeData) {
    if (!routeData.hasContent && widget.vehicleMarker == null) {
      return;
    }

    final points = _collectPointsForBounds(routeData);

    if (points.isEmpty) {
      return;
    }

    if (points.length == 1) {
      final camera = _mapController.camera;
      final targetZoom = camera.zoom < widget.singlePointZoom
          ? widget.singlePointZoom
          : camera.zoom;
      _animateCameraTo(
        points.first,
        targetZoom: targetZoom,
        duration: const Duration(milliseconds: 420),
      );
      return;
    }

    _animateCameraFit(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: widget.fitPadding,
      ),
    );
  }

  void _zoomBy(double delta) {
    final camera = _mapController.camera;
    final newZoom = (camera.zoom + delta).clamp(_minZoom, _maxZoom);
    _animateCameraTo(
      camera.center,
      targetZoom: newZoom,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  void _moveToPosition(Position position) {
    final camera = _mapController.camera;
    final targetZoom = camera.zoom < widget.singlePointZoom
        ? widget.singlePointZoom
        : camera.zoom;
    _animateCameraTo(
      LatLng(position.latitude, position.longitude),
      targetZoom: targetZoom,
      duration: const Duration(milliseconds: 420),
    );
  }

  void _resetNorth() {
    _animateCameraTo(
      _mapController.camera.center,
      targetRotation: 0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  void _showMapAttributionDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(
            AppTexts.isHungarian ? 'Térkép információk' : 'Map Information',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppTexts.isHungarian
                    ? '• Térkép csempék: © CARTO\n• Térképadatok: © OpenStreetMap közreműködők'
                    : '• Map tiles: © CARTO\n• Map data: © OpenStreetMap contributors',
                style: const TextStyle(height: 1.5),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                AppTexts.isHungarian
                    ? 'A térképi adatok az OpenStreetMap nyílt adatbázisából származnak (ODbL).'
                    : 'Map data is sourced from the OpenStreetMap open database (ODbL).',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(AppTexts.isHungarian ? 'Bezárás' : 'Close'),
            ),
          ],
        );
      },
    );
  }

  void _toggleRotationGesture() {
    setState(() {
      _isRotationGestureEnabled = !_isRotationGestureEnabled;
    });

    if (!_isRotationGestureEnabled) {
      _resetNorth();
    }
  }

  Future<void> _jumpToCurrentLocation() async {
    if (_isLocating) return;

    setState(() => _isLocating = true);

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppTexts.mapLocationDisabled),
            ),
          );
        }
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppTexts.mapPermissionRequired),
            ),
          );
        }
        return;
      }

      _startPositionTracking();

      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) {
        _moveToPosition(lastKnown);
      }

      const quickSettings = LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 5),
      );
      final quickPosition = await Geolocator.getCurrentPosition(
        locationSettings: quickSettings,
      );
      _moveToPosition(quickPosition);
    } on TimeoutException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppTexts.mapTimeout),
          ),
        );
      }
    } on MissingPluginException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppTexts.mapPluginNotLoaded,
            ),
          ),
        );
      }
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppTexts.mapLocationFailed)),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLocating = false);
      }
    }
  }

  Color _markerColor(RouteStopType type) {
    switch (type) {
      case RouteStopType.start:
        return AppColors.green;
      case RouteStopType.transfer:
        return AppColors.orange;
      case RouteStopType.end:
        return AppColors.red;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _mapReady,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.data != true) {
          return Center(child: Text(AppTexts.mapLoadFailed));
        }

        final fallbackCenter =
            widget.routeData.segments.isNotEmpty &&
                widget.routeData.segments.first.points.isNotEmpty
            ? widget.routeData.segments.first.points.first
            : (widget.routeData.stops.isNotEmpty
                  ? widget.routeData.stops.first.point
                  : (widget.vehicleMarker?.point ??
                        const LatLng(47.497913, 19.040236)));
        final initialFit = _initialCameraFit(widget.routeData);

        return Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: initialFit != null
                  ? MapOptions(
                      initialCameraFit: initialFit,
                      minZoom: _minZoom,
                      maxZoom: _maxZoom,
                      onTap: (_, _) => _onMapTap(),
                      interactionOptions: InteractionOptions(
                        flags:
                            (widget.showRotationControls &&
                                _isRotationGestureEnabled)
                            ? InteractiveFlag.all
                            : InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                    )
                  : MapOptions(
                      initialCenter: fallbackCenter,
                      initialZoom: widget.initialZoom,
                      minZoom: _minZoom,
                      maxZoom: _maxZoom,
                      onTap: (_, _) => _onMapTap(),
                      interactionOptions: InteractionOptions(
                        flags:
                            (widget.showRotationControls &&
                                _isRotationGestureEnabled)
                            ? InteractiveFlag.all
                            : InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                    ),
              children: [
                TileLayer(
                  urlTemplate: AppConfig.getCartoTileUrl(
                    isDark: Theme.of(context).brightness == Brightness.dark,
                  ),
                  subdomains: AppConfig.cartoSubdomains,
                  userAgentPackageName: 'hu.terka.terka_mobile_ui',
                  maxZoom: 19,
                ),
                if (widget.routeData.segments.isNotEmpty)
                  PolylineLayer(
                    polylines: widget.routeData.segments
                        .where((segment) => segment.points.length >= 2)
                        .map(
                          (segment) => Polyline(
                            points: segment.points,
                            color: segment.isWalk
                                ? (Theme.of(context).brightness == Brightness.dark ? AppColors.white : AppColors.black)
                                : segment.color,
                            strokeWidth: 5,
                            pattern: segment.isWalk
                                ? StrokePattern.dotted()
                                : const StrokePattern.solid(),
                          ),
                        )
                        .toList(),
                  ),
                if (widget.routeData.stops.isNotEmpty)
                  MarkerLayer(
                    markers: widget.routeData.stops
                        .where((stop) => !(widget.enableStopInfoLabelTap && _isStopLabelVisible && _selectedStopSelectionKey == _stopSelectionKey(stop)))
                        .map((stop) {
                      return Marker(
                        point: stop.point,
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _toggleStopLabel(stop),
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: widget.useBaseMapStopIcon
                                ? Alignment.center
                                : Alignment.bottomCenter,
                            children: [
                              if (widget.showStopLabels)
                                Positioned(
                                  bottom: 30,
                                  child: Builder(
                                    builder: (context) {
                                      final isDark =
                                          Theme.of(context).brightness ==
                                          Brightness.dark;
                                      final bgColor = isDark
                                          ? AppColors.grey[900]!.withValues(
                                              alpha: 0.92,
                                            )
                                          : AppColors.white.withValues(
                                              alpha: 0.92,
                                            );
                                      return Container(
                                        constraints: const BoxConstraints(
                                          maxWidth: 180,
                                        ),
                                        padding:
                                            const EdgeInsets.symmetric(
                                              horizontal: AppSpacing.xs,
                                              vertical: AppSpacing.none,
                                            ),
                                        decoration: BoxDecoration(
                                          color: bgColor,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          stop.label,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              _buildStopMarkerChild(stop),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                if (widget.vehicleMarker != null && !_isVehicleLabelVisible)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: widget.vehicleMarker!.point,
                        width: _showVehicleModeIcons
                            ? MapVehicleDot.markerBoxSize
                            : MapVehicleDot.size,
                        height: _showVehicleModeIcons
                            ? MapVehicleDot.markerBoxSize
                            : MapVehicleDot.size,
                        alignment: Alignment.center,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _toggleVehicleLabel,
                          child: _buildVehicleDot(widget.vehicleMarker!),
                        ),
                      ),
                    ],
                  ),
                // User location dot rendered ABOVE polylines, stops, and vehicles.
                if (MapControls.showUserLocation && _currentPosition != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(
                          _currentPosition!.latitude,
                          _currentPosition!.longitude,
                        ),
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        child: const IgnorePointer(
                          child: UserLocationDot(),
                        ),
                      ),
                    ],
                  ),
                // Topmost Selected Stop Popup
                if (widget.enableStopInfoLabelTap &&
                    widget.stopInfoCardBuilder != null &&
                    _isStopLabelVisible &&
                    _selectedStopSelectionKey != null)
                  ...widget.routeData.stops
                      .where(
                        (stop) =>
                            _selectedStopSelectionKey == _stopSelectionKey(stop),
                      )
                      .map((stop) {
                    return MapPopupOverlayLayer(
                      key: ValueKey('plan_stop_${_stopSelectionKey(stop)}'),
                      anchorPoint: stop.point,
                      auraRadius: 18.0,
                      accentColor: Theme.of(context).colorScheme.primary,
                      dotHitSize: 38.0,
                      safeAreaPadding: _popupSafeAreaPadding(context),
                      dotWidget: widget.useBaseMapStopIcon
                          ? MapStopDot(bearing: stop.bearing, isSelected: true)
                          : _buildStopMarkerChild(stop),
                      content: widget.stopInfoCardBuilder!(context, stop),
                      onConsumeMapTap: _consumeNextMapTapClose,
                      onDotTap: () => _toggleStopLabel(stop),
                      onRecenterRequested: () => _recenterOnPopup(
                        stop.point,
                        isVehicle: false,
                      ),
                    );
                  }),
                // Topmost Selected Vehicle Popup
                if (widget.vehicleMarker != null &&
                    _isVehicleLabelVisible &&
                    widget.enableVehicleInfoLabelTap &&
                    widget.vehicleInfoCardBuilder != null)
                  MapPopupOverlayLayer(
                    key: const ValueKey('plan_selected_vehicle'),
                    anchorPoint: widget.vehicleMarker!.point,
                    auraRadius: 24.0,
                    accentColor: widget.vehicleMarker!.markerColor,
                    dotHitSize: _showVehicleModeIcons
                        ? MapVehicleDot.markerBoxSize
                        : MapVehicleDot.size,
                    safeAreaPadding: _popupSafeAreaPadding(context),
                    dotWidget: _buildVehicleDot(
                      widget.vehicleMarker!,
                      isSelected: true,
                    ),
                    content: widget.vehicleInfoCardBuilder!(context),
                    onConsumeMapTap: _consumeNextMapTapClose,
                    onDotTap: _toggleVehicleLabel,
                    onRecenterRequested: () => _recenterOnPopup(
                      widget.vehicleMarker!.point,
                      isVehicle: true,
                    ),
                  ),
              ],
            ),
              MapControls(
                controlsBottomInset: widget.controlsBottomInset,
                showRotationControls: widget.showRotationControls,
                isRotationGestureEnabled: _isRotationGestureEnabled,
                isRotated: _isRotated,
                showMyLocationButton: widget.showMyLocationButton,
                isLocating: _isLocating,
                onResetNorth: _resetNorth,
                onToggleRotation: _toggleRotationGesture,
                onToggleLocationDot: () {
                  setState(() {
                    MapControls.showUserLocation = !MapControls.showUserLocation;
                  });
                },
                onJumpToCurrentLocation: _jumpToCurrentLocation,
                onZoomIn: () => _zoomBy(1),
                onZoomOut: () => _zoomBy(-1),
                onShowAttribution: () => _showMapAttributionDialog(context),
              ),
          ],
        );
      },
    );
  }

  Widget _buildBaseMapStopDot(double? bearing) {
    return MapStopDot(bearing: bearing);
  }

  Widget _buildPinStopDot(RouteStopMarker stop) {
    final baseIcon = Icon(
      Icons.location_on,
      color: _markerColor(stop.type),
      size: 30,
    );

    if (stop.bearing == null) {
      return baseIcon;
    }

    final angle = stop.bearing! * (3.141592653589793 / 180);
    return SizedBox(
      width: 30,
      height: 30,
      child: Stack(
        alignment: Alignment.center,
        children: [
          baseIcon,
          Positioned(
            top: 4,
            child: Transform.rotate(
              angle: angle,
              child: const Icon(
                Icons.arrow_upward,
                size: 11,
                color: AppColors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStopMarkerChild(RouteStopMarker stop) {
    if (widget.useBaseMapStopIcon) {
      return _buildBaseMapStopDot(stop.bearing);
    } else {
      return _buildPinStopDot(stop);
    }
  }

  Widget _buildVehicleDot(
    RouteVehicleMarker vehicle, {
    bool isSelected = false,
  }) {
    final tripRoute = vehicle.rawTrip?['route'];
    final vehTrip = vehicle.rawVehicle?['trip'];
    final vehRoute = vehTrip is Map ? vehTrip['route'] : null;
    final mode = (tripRoute is Map ? tripRoute['mode']?.toString() : null) ??
        (vehRoute is Map ? vehRoute['mode']?.toString() : null);

    return MapVehicleDot(
      markerColor: vehicle.markerColor,
      markerTextColor: vehicle.markerTextColor,
      headingDegrees: vehicle.headingDegrees,
      isSelected: isSelected,
      mode: mode,
      showModeIcon: _showVehicleModeIcons,
    );
  }
}
