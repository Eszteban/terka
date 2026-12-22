import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:terka/theme/app_texts.dart';
import 'map_controls.dart';
import '../../constants/search_api.dart';
import '../../core/config/app_config.dart';
import '../../services/graphql/graphql_client.dart';
import '../../services/graphql/graphql_queries.dart';

import '../../utils/layout_provider.dart';

import '../../utils/markup_text_utils.dart';
import '../../screens/stop_details/stop_details_screen.dart';
import '../../screens/trip_details/trip_details_screen.dart';
import '../../utils/adaptive_dialog_utils.dart';
import 'map_initialization_utils.dart';
import 'map_location_info_card.dart';
import 'map_marker_dots.dart';
import 'map_popup_overlay.dart';
import 'map_vehicle_filter.dart';
import 'route_map_data.dart';
import 'stop_info_card.dart';
import 'vehicle_info_card.dart';
import 'user_location_dot.dart';
import '../../models/trip_stop_quick_info.dart';
import '../../controllers/map_cubit.dart';
import '../../controllers/stop_details_cubit.dart';
import '../../repositories/transit_repository.dart';
import '../../injection_container.dart';
import '../../utils/transit_color_resolver.dart';
import 'package:terka/theme/app_tokens.dart';

part 'map_view_models.dart';
part 'map_view_overlays.dart';
part 'map_view_helpers.dart';
part 'map_view_interactions.dart';
part 'map_view_initialization.dart';
part 'map_view_vehicle_layers.dart';

class MapView extends StatefulWidget {
  static double? lastCameraZoom;

  final double controlsBottomInset;
  final bool showMyLocationButton;
  final bool showRotationControls;
  final RouteMapData? routeOverlayData;
  final RouteVehicleMarker? routeVehicleMarker;
  final EdgeInsets routeFitPadding;
  final bool showRouteStopLabels;
  final bool useBaseMapStopIcon;
  final Function(String, String)? onOpenTripDetailsRequested;
  final Function(String, String?, LatLng?, List<String>?)?
  onOpenStopDetailsRequested;
  final bool hideGeneralStopsAndVehicles;
  final LatLng? searchHighlightPoint;
  final LatLng? stopHighlightPoint;
  final void Function(String stopName, LatLng stopPoint, [String? stopId])? onPlanRouteToStop;
  final String? selectedRouteName;
  final void Function(String name, LatLng point, bool isDestination)? onPlanRouteFromMap;

  const MapView({
    super.key,
    this.controlsBottomInset = 0,
    this.showMyLocationButton = true,
    this.showRotationControls = true,
    this.routeOverlayData,
    this.routeVehicleMarker,
    this.routeFitPadding = const EdgeInsets.all(AppSpacing.touchTarget),
    this.showRouteStopLabels = false,
    this.useBaseMapStopIcon = true,
    this.onOpenTripDetailsRequested,
    this.onOpenStopDetailsRequested,
    this.hideGeneralStopsAndVehicles = false,
    this.searchHighlightPoint,
    this.stopHighlightPoint,
    this.onPlanRouteToStop,
    this.selectedRouteName,
    this.onPlanRouteFromMap,
  });

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> with TickerProviderStateMixin {
  final GraphqlClient _graphqlClient = const GraphqlClient();
  static const double _minZoom = 3;
  static const double _maxZoom = 19;
  static const double _coachMinZoom = 10;
  static const double _localMinZoom = 13;
  static const double _stopMinZoom = 15;
  static const double _initialGpsZoom = 16;
  static const String _lastLatKey = 'last_lat';
  static const String _lastLonKey = 'last_lon';
  static const String _lastZoomKey = 'last_zoom';

  static const List<String> _railModes = [
    'RAIL',
    'RAIL_REPLACEMENT_BUS',
    'SUBURBAN_RAILWAY',
    'TRAMTRAIN',
  ];
  static const List<String> _coachModes = ['COACH'];
  static const List<String> _localModes = [
    'BUS',
    'SUBWAY',
    'TRAM',
    'TROLLEYBUS',
    'FERRY',
  ];
  static const Set<String> _fallbackWhiteHexColors = {'FFFFFF', 'FEFEFE'};

  late final Future<bool> _mapReady = canLoadMapTiles();
  final MapController _mapController = MapController();
  late final StreamSubscription<MapEvent> _mapEventSubscription;
  AnimationController? _cameraAnimController;
  Timer? _vehicleRefreshDebounce;
  Timer? _vehiclePeriodicRefresh;
  int _vehicleRequestNonce = 0;
  List<_VehicleMarkerData> _vehicleMarkers = const [];
  List<_MapStopData> _nearbyStops = const [];
  Set<MapVehicleCategory> _enabledVehicleCategories =
      Set<MapVehicleCategory>.from(MapVehicleCategory.values);
  String? _selectedVehicleMarkerId;
  String? _selectedStopMarkerId;
  TripStopQuickInfo? _selectedStopQuickInfo;
  bool _isLoadingSelectedStopQuickInfo = false;
  bool _isRouteVehicleLabelVisible = false;
  LatLng? _contextMenuPoint;
  String? _contextMenuName;
  bool _isLoadingContextMenuName = false;
  int _contextMenuRequestNonce = 0;
  bool _isRotated = false;
  bool _showVehicleModeIcons = false;
  bool _isLocating = false;
  bool _isLoadingVehicles = false;
  bool _isRotationGestureEnabled = false;
  bool _suppressNextMapTapClose = false;
  static bool _didTryInitialGpsFocus = false;
  bool _isMapReady = false;
  LatLng? _lastStoredLocation;
  double? _lastStoredZoom;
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
      MapView.lastCameraZoom = event.camera.zoom;
      final rotated = event.camera.rotation.abs() > 0.1;
      final showIcons = event.camera.zoom >= _coachMinZoom;
      if ((rotated != _isRotated || showIcons != _showVehicleModeIcons) &&
          mounted) {
        setState(() {
          _isRotated = rotated;
          _showVehicleModeIcons = showIcons;
        });
      }
    });
    _loadLastLocation();
    unawaited(_loadVehicleFilterPreferences());
    _vehiclePeriodicRefresh = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted || !_isMapReady) {
        return;
      }
      _refreshVehiclesForVisibleBounds();
    });
  }

  void _onMapReady() {
    _isMapReady = true;
    MapView.lastCameraZoom = _mapController.camera.zoom;
    final showIcons = _mapController.camera.zoom >= _coachMinZoom;
    if (showIcons != _showVehicleModeIcons && mounted) {
      setState(() {
        _showVehicleModeIcons = showIcons;
      });
    }
    if (_hasRouteOverlayContent) {
      _fitToOverlayRoute();
    } else {
      _tryInitialGpsFocus();
    }
    _refreshVehiclesForVisibleBounds();
    _startPositionTracking();
  }

  Future<void> _loadVehicleFilterPreferences() async {
    final enabled = await loadEnabledMapVehicleCategories();
    if (!mounted) return;
    setState(() {
      _enabledVehicleCategories = enabled;
    });
    if (_isMapReady) {
      unawaited(_refreshVehiclesForVisibleBounds());
    }
  }

  void _openVehicleFilterSheet() {
    unawaited(
      showMapVehicleFilterSheet(
        context: context,
        initialEnabled: _enabledVehicleCategories,
        onChanged: (updated) {
          if (!mounted) return;
          setState(() {
            _enabledVehicleCategories = updated;
            if (_selectedVehicleMarkerId != null) {
              final selected = _vehicleMarkers
                  .where((v) => v.markerId == _selectedVehicleMarkerId);
              if (selected.isNotEmpty &&
                  !isModeEnabled(selected.first.mode, updated)) {
                _selectedVehicleMarkerId = null;
              }
            }
          });
          unawaited(saveEnabledMapVehicleCategories(updated));
          if (_isMapReady) {
            unawaited(_refreshVehiclesForVisibleBounds());
          }
        },
      ),
    );
  }

  String _routeIdentityKey(RouteMapData? data) {
    if (data == null || !data.hasContent) return 'empty';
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
    final stopSig = data.stops
        .map((s) => s.stopId ?? s.label)
        .join('|');
    return '$segCount:$segSig:$stopSig';
  }

  @override
  void didUpdateWidget(covariant MapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final routeIdentityChanged =
        _routeIdentityKey(oldWidget.routeOverlayData) !=
        _routeIdentityKey(widget.routeOverlayData);
    final oldTripId = oldWidget.routeVehicleMarker?.tripId;
    final newTripId = widget.routeVehicleMarker?.tripId;
    final tripChanged = oldTripId != newTripId &&
        !(oldTripId == null &&
            newTripId != null &&
            (oldWidget.routeOverlayData?.hasContent ?? false));
    final paddingChanged = oldWidget.routeFitPadding != widget.routeFitPadding;

    if (routeIdentityChanged || tripChanged || paddingChanged) {
      _selectedVehicleMarkerId = null;
      _selectedStopMarkerId = null;
      _selectedStopQuickInfo = null;
      _isLoadingSelectedStopQuickInfo = false;
      _isRouteVehicleLabelVisible = false;
      _contextMenuPoint = null;
      _contextMenuName = null;
      _isLoadingContextMenuName = false;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_isMapReady || !_hasRouteOverlayContent) {
          return;
        }
        _fitToOverlayRoute();
      });
    }
    final hidGeneralLayer = !oldWidget.hideGeneralStopsAndVehicles &&
        widget.hideGeneralStopsAndVehicles;
    final unhidGeneralLayer = oldWidget.hideGeneralStopsAndVehicles &&
        !widget.hideGeneralStopsAndVehicles;
    final selectedRouteChanged =
        oldWidget.selectedRouteName != widget.selectedRouteName;
    final hadOverlay = (oldWidget.routeOverlayData?.hasContent ?? false) ||
        oldWidget.routeVehicleMarker != null;
    final overlayCleared = hadOverlay && !_hasRouteOverlayContent;

    if (hidGeneralLayer) {
      _vehicleRefreshDebounce?.cancel();
      _vehicleRequestNonce++;
      _vehicleMarkers = const [];
      _nearbyStops = const [];
      _isLoadingVehicles = false;
      _selectedVehicleMarkerId = null;
      _selectedStopMarkerId = null;
      _selectedStopQuickInfo = null;
      _isLoadingSelectedStopQuickInfo = false;
      _contextMenuPoint = null;
      _contextMenuName = null;
      _isLoadingContextMenuName = false;
    } else if ((unhidGeneralLayer || selectedRouteChanged || overlayCleared) &&
        !widget.hideGeneralStopsAndVehicles) {
      _vehicleRefreshDebounce?.cancel();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isMapReady) {
          unawaited(_refreshVehiclesForVisibleBounds());
        }
      });
    }

    if (widget.searchHighlightPoint != oldWidget.searchHighlightPoint &&
        widget.searchHighlightPoint != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isMapReady) {
          _animateCameraTo(
            widget.searchHighlightPoint!,
            targetZoom: 15,
            duration: const Duration(milliseconds: 380),
          );
        }
      });
    }
    if (widget.stopHighlightPoint != oldWidget.stopHighlightPoint &&
        widget.stopHighlightPoint != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _isMapReady) {
          _animateCameraTo(
            widget.stopHighlightPoint!,
            duration: const Duration(milliseconds: 380),
          );
        }
      });
    }
  }

  bool get _hasRouteOverlayContent {
    final mapState = context.read<MapCubit>().state;
    final routeData =
        widget.routeOverlayData ??
        (mapState.routeOverlayData.hasContent
            ? mapState.routeOverlayData
            : null);
    final routeVehicleMarker =
        widget.routeVehicleMarker ?? mapState.routeVehicleMarker;
    return (routeData?.hasContent ?? false) || routeVehicleMarker != null;
  }

  bool get _useDesktopDialogs {
    return LayoutProvider.isDesktop(context, breakpoint: StopDetailsScreen.desktopBreakpoint);
  }

  List<LatLng> _overlayRoutePoints() {
    final points = <LatLng>[];
    final mapState = context.read<MapCubit>().state;
    final routeData =
        widget.routeOverlayData ??
        (mapState.routeOverlayData.hasContent
            ? mapState.routeOverlayData
            : null);
    final routeVehicleMarker =
        widget.routeVehicleMarker ?? mapState.routeVehicleMarker;

    if (routeData != null) {
      for (final segment in routeData.segments) {
        points.addAll(segment.points);
      }
      for (final stop in routeData.stops) {
        points.add(stop.point);
      }
    }
    if (routeVehicleMarker != null) {
      points.add(routeVehicleMarker.point);
    }
    return points;
  }

  CameraFit? _initialOverlayCameraFit() {
    final points = _overlayRoutePoints();
    if (points.length < 2) {
      return null;
    }
    return CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(points),
      padding: widget.routeFitPadding,
    );
  }

  LatLng? _overlayRouteFallbackCenter() {
    final mapState = context.read<MapCubit>().state;
    final routeData =
        widget.routeOverlayData ??
        (mapState.routeOverlayData.hasContent
            ? mapState.routeOverlayData
            : null);
    final routeVehicleMarker =
        widget.routeVehicleMarker ?? mapState.routeVehicleMarker;

    if (routeData != null) {
      if (routeData.segments.isNotEmpty &&
          routeData.segments.first.points.isNotEmpty) {
        return routeData.segments.first.points.first;
      }
      if (routeData.stops.isNotEmpty) {
        return routeData.stops.first.point;
      }
    }
    return routeVehicleMarker?.point;
  }

  void _fitToOverlayRoute() {
    if (!_isMapReady || !_hasRouteOverlayContent) {
      return;
    }

    final points = _overlayRoutePoints();
    if (points.isEmpty) {
      return;
    }

    if (points.length == 1) {
      _animateCameraTo(
        points.first,
        targetZoom:
            _mapController.camera.zoom < 14 ? 14 : _mapController.camera.zoom,
        duration: const Duration(milliseconds: 420),
      );
      return;
    }

    _animateCameraFit(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: widget.routeFitPadding,
      ),
    );
  }

  Color _routeStopColor(RouteStopType type) {
    switch (type) {
      case RouteStopType.start:
        return AppColors.green;
      case RouteStopType.transfer:
        return AppColors.orange;
      case RouteStopType.end:
        return AppColors.red;
    }
  }

  Widget _buildRouteVehicleDot(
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

  void _zoomBy(double delta) {
    if (!_isMapReady) return;
    final camera = _mapController.camera;
    final newZoom = (camera.zoom + delta).clamp(_minZoom, _maxZoom);
    _animateCameraTo(
      camera.center,
      targetZoom: newZoom,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
    _scheduleVehicleRefresh();
  }

  void _resetNorth() {
    if (!_isMapReady) return;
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
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurface.withValues(alpha: 0.6),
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

  void _moveToPosition(Position position) {
    if (!_isMapReady) return;
    final camera = _mapController.camera;
    final targetZoom = camera.zoom < _initialGpsZoom
        ? _initialGpsZoom
        : camera.zoom;
    _animateCameraTo(
      LatLng(position.latitude, position.longitude),
      targetZoom: targetZoom,
      duration: const Duration(milliseconds: 420),
    );
    unawaited(_saveLastLocation(position.latitude, position.longitude, targetZoom));
  }

  void _scheduleVehicleRefresh() {
    if (!_isMapReady) return;
    _vehicleRefreshDebounce?.cancel();
    _vehicleRefreshDebounce = Timer(
      const Duration(milliseconds: 420),
      _refreshVehiclesForVisibleBounds,
    );
  }

  List<String> _modesForZoom(double zoom) {
    if (widget.selectedRouteName != null) {
      return <String>[..._railModes, ..._coachModes, ..._localModes];
    }
    final modes = <String>[..._railModes];
    if (zoom >= _coachMinZoom) {
      modes.addAll(_coachModes);
    }
    if (zoom >= _localMinZoom) {
      modes.addAll(_localModes);
    }
    return modes
        .where((mode) => isModeEnabled(mode, _enabledVehicleCategories))
        .toList();
  }

  int _maxVehiclesForZoom(double zoom) {
    if (widget.selectedRouteName != null) {
      return 1300;
    }
    if (zoom < _coachMinZoom) {
      return 400;
    }
    if (zoom < _localMinZoom) {
      return 700;
    }
    return 1300;
  }

  int _maxStopsForZoom(double zoom) {
    if (zoom < 16) {
      return 600;
    }
    if (zoom < 17) {
      return 900;
    }
    return 1400;
  }

  EdgeInsets _popupSafeAreaPadding(BuildContext context) {
    final viewPadding = MediaQuery.of(context).viewPadding;
    final isDesktop = LayoutProvider.isDesktop(context);
    return EdgeInsets.fromLTRB(
      16,
      viewPadding.top + (isDesktop ? 88.0 : 76.0),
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
    if (!_isMapReady || !mounted) return;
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
      if (!mounted || !_isMapReady) return;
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
    if (!_isMapReady || !mounted) return;
    final target = fit.fit(_mapController.camera);
    _animateCameraTo(
      target.center,
      targetZoom: target.zoom,
      duration: duration,
    );
  }

  void _nudgeCameraForPopup(LatLng point, {required bool isVehicle}) {
    if (!_isMapReady || !mounted) return;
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
    final maxY = (size.height - viewPadding.bottom - widget.controlsBottomInset - 56.0)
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
    if (!_isMapReady || !mounted) return;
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
    _vehiclePeriodicRefresh?.cancel();
    _vehicleRefreshDebounce?.cancel();
    _positionSubscription?.cancel();
    _mapEventSubscription.cancel();
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _mapReady,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }

        final canLoad = snapshot.data ?? true;
        if (!canLoad) {
          return Center(
            child: Text(
              AppTexts.isHungarian
                  ? 'A térkép betöltése sikertelen.'
                  : 'Failed to load map.',
            ),
          );
        }

        return LayoutBuilder(
          builder: (context, constraints) {
            return BlocBuilder<MapCubit, MapState>(
              builder: (context, mapState) {
                final routeData =
                    widget.routeOverlayData ??
                    (mapState.routeOverlayData.hasContent
                        ? mapState.routeOverlayData
                        : null);
                final routeVehicleMarker =
                    widget.routeVehicleMarker ?? mapState.routeVehicleMarker;
                final initialOverlayFit = _initialOverlayCameraFit();
                final initialCenter =
                    _overlayRouteFallbackCenter() ??
                    _lastStoredLocation ??
                    LatLng(47.497913, 19.040236);
                return Stack(
                  children: [
                    FlutterMap(
                      mapController: _mapController,
                      options: initialOverlayFit != null
                          ? MapOptions(
                              initialCameraFit: initialOverlayFit,
                              minZoom: _minZoom,
                              maxZoom: _maxZoom,
                              onMapReady: _onMapReady,
                              onLongPress: _handleMapInteraction,
                              onSecondaryTap: _handleMapInteraction,
                              onTap: (_, _) {
                                if (_suppressNextMapTapClose) {
                                  _suppressNextMapTapClose = false;
                                  return;
                                }
                                if (_selectedVehicleMarkerId != null ||
                                    _selectedStopMarkerId != null ||
                                    _isRouteVehicleLabelVisible ||
                                    _contextMenuPoint != null) {
                                  setState(() {
                                    _selectedVehicleMarkerId = null;
                                    _selectedStopMarkerId = null;
                                    _selectedStopQuickInfo = null;
                                    _isLoadingSelectedStopQuickInfo = false;
                                    _isRouteVehicleLabelVisible = false;
                                    _contextMenuPoint = null;
                                    _contextMenuName = null;
                                    _isLoadingContextMenuName = false;
                                  });
                                }
                              },
                              onPositionChanged: (position, hasGesture) {
                                if (hasGesture) {
                                  unawaited(_saveLastLocation(
                                    position.center.latitude,
                                    position.center.longitude,
                                    position.zoom,
                                  ));
                                }
                                _scheduleVehicleRefresh();
                              },
                              interactionOptions: InteractionOptions(
                                flags:
                                    (widget.showRotationControls &&
                                        _isRotationGestureEnabled)
                                    ? InteractiveFlag.all
                                    : InteractiveFlag.all &
                                          ~InteractiveFlag.rotate,
                              ),
                            )
                          : MapOptions(
                              initialCenter: initialCenter,
                              initialZoom:
                                  MapView.lastCameraZoom ?? _lastStoredZoom ?? 12,
                              minZoom: _minZoom,
                              maxZoom: _maxZoom,
                              onMapReady: _onMapReady,
                              onLongPress: _handleMapInteraction,
                              onSecondaryTap: _handleMapInteraction,
                              onTap: (_, _) {
                                if (_suppressNextMapTapClose) {
                                  _suppressNextMapTapClose = false;
                                  return;
                                }
                                if (_selectedVehicleMarkerId != null ||
                                    _selectedStopMarkerId != null ||
                                    _isRouteVehicleLabelVisible ||
                                    _contextMenuPoint != null) {
                                  setState(() {
                                    _selectedVehicleMarkerId = null;
                                    _selectedStopMarkerId = null;
                                    _selectedStopQuickInfo = null;
                                    _isLoadingSelectedStopQuickInfo = false;
                                    _isRouteVehicleLabelVisible = false;
                                    _contextMenuPoint = null;
                                    _contextMenuName = null;
                                    _isLoadingContextMenuName = false;
                                  });
                                }
                              },
                              onPositionChanged: (position, hasGesture) {
                                if (hasGesture) {
                                  unawaited(_saveLastLocation(
                                    position.center.latitude,
                                    position.center.longitude,
                                    position.zoom,
                                  ));
                                }
                                _scheduleVehicleRefresh();
                              },
                              interactionOptions: InteractionOptions(
                                flags:
                                    (widget.showRotationControls &&
                                        _isRotationGestureEnabled)
                                    ? InteractiveFlag.all
                                    : InteractiveFlag.all &
                                          ~InteractiveFlag.rotate,
                              ),
                            ),
                      children: [
                        TileLayer(
                          urlTemplate: AppConfig.getCartoTileUrl(
                            isDark:
                                Theme.of(context).brightness == Brightness.dark,
                          ),
                          subdomains: AppConfig.cartoSubdomains,
                          userAgentPackageName: 'hu.terka.terka_mobile_ui',
                          maxZoom: 19,
                        ),
                      if (routeData != null && routeData.segments.isNotEmpty)
                        PolylineLayer(
                          polylines: routeData.segments
                              .where((segment) => segment.points.length >= 2)
                              .map(
                                (segment) => Polyline(
                                  points: segment.points,
                                  color: segment.isWalk
                                      ? (Theme.of(context).brightness ==
                                                Brightness.dark
                                            ? AppColors.white
                                            : AppColors.black)
                                      : segment.color,
                                  strokeWidth: 5,
                                  pattern: segment.isWalk
                                      ? StrokePattern.dotted()
                                      : const StrokePattern.solid(),
                                ),
                              )
                              .toList(),
                        ),
                      ..._buildMapStopLayers(),
                      if (routeData != null && routeData.stops.isNotEmpty)
                        MarkerLayer(
                          markers: routeData.stops
                              .where((stop) => _selectedStopMarkerId != stop.stopId)
                              .map((stop) {
                            return Marker(
                              point: stop.point,
                              width: 38,
                              height: 38,
                              alignment: Alignment.center,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => _toggleRouteStopLabel(stop),
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.bottomCenter,
                                  children: [
                                    if (widget.showRouteStopLabels)
                                      Positioned(
                                        bottom: 30,
                                        child: Builder(
                                          builder: (context) {
                                            final isDark =
                                                Theme.of(
                                                  context,
                                                ).brightness ==
                                                Brightness.dark;
                                            final bgColor = isDark
                                                ? AppColors.grey[900]!
                                                      .withValues(
                                                        alpha: 0.92,
                                                      )
                                                : AppColors.white.withValues(
                                                    alpha: 0.92,
                                                  );
                                            return Container(
                                              constraints:
                                                  const BoxConstraints(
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
                                                    BorderRadius.circular(
                                                      6,
                                                    ),
                                              ),
                                              child: Text(
                                                stop.label,
                                                overflow:
                                                    TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    widget.useBaseMapStopIcon
                                        ? _buildMapStopDot(stop.bearing)
                                        : Icon(
                                            Icons.location_on,
                                            color: _routeStopColor(
                                              stop.type,
                                            ),
                                            size: 30,
                                          ),
                                  ],
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ..._buildMapVehicleLayers(),
                      if (routeVehicleMarker != null && !_isRouteVehicleLabelVisible)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: routeVehicleMarker.point,
                              width: _showVehicleModeIcons
                                  ? MapVehicleDot.markerBoxSize
                                  : MapVehicleDot.size,
                              height: _showVehicleModeIcons
                                  ? MapVehicleDot.markerBoxSize
                                  : MapVehicleDot.size,
                              alignment: Alignment.center,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  _consumeNextMapTapClose();
                                  if (routeVehicleMarker.rawVehicle != null) {
                                    setState(() {
                                      _isRouteVehicleLabelVisible = true;
                                      _selectedVehicleMarkerId = null;
                                      _selectedStopMarkerId = null;
                                      _selectedStopQuickInfo = null;
                                      _isLoadingSelectedStopQuickInfo = false;
                                      _contextMenuPoint = null;
                                      _contextMenuName = null;
                                      _isLoadingContextMenuName = false;
                                    });
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                      if (mounted) {
                                        _nudgeCameraForPopup(
                                          routeVehicleMarker.point,
                                          isVehicle: true,
                                        );
                                      }
                                    });
                                  }
                                },
                                child: _buildRouteVehicleDot(routeVehicleMarker),
                              ),
                            ),
                          ],
                        ),
                      if (widget.searchHighlightPoint != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: widget.searchHighlightPoint!,
                              width: 40,
                              height: 40,
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.location_on,
                                color: AppColors.red,
                                size: 40,
                              ),
                            ),
                          ],
                        ),
                      if (widget.stopHighlightPoint != null)
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: widget.stopHighlightPoint!,
                              width: 38,
                              height: 38,
                              alignment: Alignment.center,
                              child: _buildMapStopDot(
                                mapState.stopHighlightBearing,
                                isSelected: true,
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
                      // Topmost Overlays (Selected cards rendered strictly ABOVE all stop and vehicle dots)
                      ..._buildSelectedStopOverlayLayers(routeData),
                      ..._buildSelectedVehicleOverlayLayers(),
                      if (_contextMenuPoint != null)
                        MapPopupOverlayLayer(
                          key: ValueKey(
                            'context_menu_${_contextMenuPoint!.latitude}_${_contextMenuPoint!.longitude}',
                          ),
                          anchorPoint: _contextMenuPoint!,
                          auraRadius: 18.0,
                          accentColor: Theme.of(context).colorScheme.primary,
                          dotHitSize: 38.0,
                          safeAreaPadding: _popupSafeAreaPadding(context),
                          dotWidget: const MapLocationDot(),
                          content: MapLocationInfoCard(
                            point: _contextMenuPoint!,
                            locationName: _contextMenuName,
                            isLoading: _isLoadingContextMenuName,
                            onPlanFrom: () {
                              _consumeNextMapTapClose();
                              final targetPoint = _contextMenuPoint!;
                              final fallback = AppTexts.isHungarian
                                  ? 'Kijelölt hely'
                                  : 'Selected location';
                              final name = (_contextMenuName != null &&
                                      _contextMenuName!.trim().isNotEmpty)
                                  ? _contextMenuName!.trim()
                                  : fallback;
                              setState(() {
                                _contextMenuPoint = null;
                                _contextMenuName = null;
                                _isLoadingContextMenuName = false;
                              });
                              widget.onPlanRouteFromMap?.call(
                                name,
                                targetPoint,
                                false,
                              );
                            },
                            onPlanTo: () {
                              _consumeNextMapTapClose();
                              final targetPoint = _contextMenuPoint!;
                              final fallback = AppTexts.isHungarian
                                  ? 'Kijelölt hely'
                                  : 'Selected location';
                              final name = (_contextMenuName != null &&
                                      _contextMenuName!.trim().isNotEmpty)
                                  ? _contextMenuName!.trim()
                                  : fallback;
                              setState(() {
                                _contextMenuPoint = null;
                                _contextMenuName = null;
                                _isLoadingContextMenuName = false;
                              });
                              widget.onPlanRouteFromMap?.call(
                                name,
                                targetPoint,
                                true,
                              );
                            },
                          ),
                          onConsumeMapTap: _consumeNextMapTapClose,
                          onDotTap: () {
                            _consumeNextMapTapClose();
                            setState(() {
                              _contextMenuPoint = null;
                              _contextMenuName = null;
                              _isLoadingContextMenuName = false;
                            });
                          },
                          onRecenterRequested: () => _recenterOnPopup(
                            _contextMenuPoint!,
                            isVehicle: false,
                          ),
                        ),
                      if (routeVehicleMarker != null &&
                          _isRouteVehicleLabelVisible &&
                          routeVehicleMarker.rawVehicle != null &&
                          routeVehicleMarker.rawTrip != null)
                        MapPopupOverlayLayer(
                          key: const ValueKey('selected_route_veh'),
                          anchorPoint: routeVehicleMarker.point,
                          auraRadius: 24.0,
                          accentColor: routeVehicleMarker.markerColor,
                          dotHitSize: _showVehicleModeIcons
                              ? MapVehicleDot.markerBoxSize
                              : MapVehicleDot.size,
                          safeAreaPadding: _popupSafeAreaPadding(context),
                          dotWidget: _buildRouteVehicleDot(
                            routeVehicleMarker,
                            isSelected: true,
                          ),
                          content: VehicleInfoCard.fromVehicleMap(
                            vehicle: routeVehicleMarker.rawVehicle!,
                            trip: routeVehicleMarker.rawTrip!,
                            route: routeVehicleMarker.rawTrip!['route'] is Map
                                ? routeVehicleMarker.rawTrip!['route']
                                    .cast<String, dynamic>()
                                : const {},
                            markerColor: routeVehicleMarker.markerColor,
                            markerTextColor: routeVehicleMarker.markerTextColor,
                            onTap: null,
                          ),
                          onConsumeMapTap: _consumeNextMapTapClose,
                          onDotTap: () {
                            _consumeNextMapTapClose();
                            setState(() {
                              _isRouteVehicleLabelVisible = false;
                            });
                          },
                          onRecenterRequested: () => _recenterOnPopup(
                            routeVehicleMarker.point,
                            isVehicle: true,
                          ),
                        ),
                    ],
                  ),
                  if (_isLoadingVehicles)
                    Positioned(
                      top: MediaQuery.of(context).viewPadding.top +
                          (LayoutProvider.isDesktop(context) ? 16.0 : 74.0),
                      right: 16,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(
                            context,
                          ).colorScheme.surface.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Theme.of(context)
                                .colorScheme
                                .outlineVariant
                                .withValues(
                                  alpha: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? 0.35
                                      : 0.45,
                                ),
                          ),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(AppSpacing.sm),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      ),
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
                    onOpenVehicleFilter: widget.hideGeneralStopsAndVehicles
                        ? null
                        : _openVehicleFilterSheet,
                    isVehicleFilterActive: _enabledVehicleCategories.length <
                        MapVehicleCategory.values.length,
                  ),
                ],
              );
            },
          );
        },
      );
    },
  );
}

  Future<void> _openTripDetails(_VehicleMarkerData vehicle) async {
    debugPrint(
      '[Map Debug] Opening vehicle details: vehicleId=${vehicle.markerId}, tripId=${vehicle.tripGtfsId}',
    );
    final tripId = vehicle.tripGtfsId.trim();
    if (tripId.isEmpty) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppTexts.mapNoTripId)));
      return;
    }

    final serviceDay = vehicle.serviceDate.trim().isNotEmpty
        ? vehicle.serviceDate.trim()
        : _todayServiceDate();

    if (widget.onOpenTripDetailsRequested != null) {
      widget.onOpenTripDetailsRequested!(tripId, serviceDay);
      return;
    }

    if (!mounted) {
      return;
    }

    if (_useDesktopDialogs) {
      await showAdaptiveDetailsDialog<void>(
        context: context,
        child: TripDetailsScreen(
          tripId: tripId,
          serviceDay: serviceDay,
        ),
      );
      if (mounted && _isMapReady) {
        unawaited(_refreshVehiclesForVisibleBounds());
      }
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TripDetailsScreen(
          tripId: tripId,
          serviceDay: serviceDay,
        ),
      ),
    );
    if (mounted && _isMapReady) {
      unawaited(_refreshVehiclesForVisibleBounds());
    }
  }

  void refreshState(VoidCallback fn) {
    if (mounted) {
      setState(fn);
    }
  }
}
