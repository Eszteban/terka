import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../repositories/transit_repository.dart';
import '../services/live_trip_tracker/adapters/terka_trip_tracker_adapter.dart';
import '../services/live_trip_tracker/live_trip_tracker.dart';
import '../services/live_trip_tracker/location/android_foreground_notification_service.dart';
import '../services/live_trip_tracker/location/battery_optimization_checker.dart';
import '../services/live_trip_tracker/location/geolocator_gps_source.dart';
import 'map_cubit.dart';
import '../utils/trip_details_utils.dart';

abstract class TripDetailsState {}

class TripDetailsLoading extends TripDetailsState {}

class TripDetailsLoaded extends TripDetailsState {
  final Map<String, dynamic> trip;
  final bool isRefreshing;
  final String? refreshError;

  final bool isLiveTrackingActive;
  final TrackerState liveTrackerState;
  final int? liveDelaySeconds;
  final DelaySource liveDelaySource;
  final int liveCurrentStopIndex;
  final TripStop? liveCurrentStop;
  final TripStop? liveNextStop;
  final bool liveIsAtStop;
  final TrackingAnomaly? liveAnomaly;
  final Map<int, RecordedStopTiming> liveRecordedStopTimings;
  final StopReason? liveStopReason;
  final String? liveTrackingError;
  final bool shouldShowBatteryOptimizationHint;

  TripDetailsLoaded({
    required this.trip,
    this.isRefreshing = false,
    this.refreshError,
    this.isLiveTrackingActive = false,
    this.liveTrackerState = TrackerState.idle,
    this.liveDelaySeconds,
    this.liveDelaySource = DelaySource.unknown,
    this.liveCurrentStopIndex = -1,
    this.liveCurrentStop,
    this.liveNextStop,
    this.liveIsAtStop = false,
    this.liveAnomaly,
    this.liveRecordedStopTimings = const {},
    this.liveStopReason,
    this.liveTrackingError,
    this.shouldShowBatteryOptimizationHint = false,
  });

  TripDetailsLoaded copyWith({
    Map<String, dynamic>? trip,
    bool? isRefreshing,
    String? refreshError,
    bool clearRefreshError = false,
    bool? isLiveTrackingActive,
    TrackerState? liveTrackerState,
    int? liveDelaySeconds,
    bool clearLiveDelaySeconds = false,
    DelaySource? liveDelaySource,
    int? liveCurrentStopIndex,
    TripStop? liveCurrentStop,
    bool clearLiveCurrentStop = false,
    TripStop? liveNextStop,
    bool clearLiveNextStop = false,
    bool? liveIsAtStop,
    TrackingAnomaly? liveAnomaly,
    bool clearLiveAnomaly = false,
    Map<int, RecordedStopTiming>? liveRecordedStopTimings,
    StopReason? liveStopReason,
    bool clearLiveStopReason = false,
    String? liveTrackingError,
    bool clearLiveTrackingError = false,
    bool? shouldShowBatteryOptimizationHint,
  }) {
    return TripDetailsLoaded(
      trip: trip ?? this.trip,
      isRefreshing: isRefreshing ?? this.isRefreshing,
      refreshError:
          clearRefreshError ? null : (refreshError ?? this.refreshError),
      isLiveTrackingActive: isLiveTrackingActive ?? this.isLiveTrackingActive,
      liveTrackerState: liveTrackerState ?? this.liveTrackerState,
      liveDelaySeconds: clearLiveDelaySeconds
          ? null
          : (liveDelaySeconds ?? this.liveDelaySeconds),
      liveDelaySource: liveDelaySource ?? this.liveDelaySource,
      liveCurrentStopIndex: liveCurrentStopIndex ?? this.liveCurrentStopIndex,
      liveCurrentStop: clearLiveCurrentStop
          ? null
          : (liveCurrentStop ?? this.liveCurrentStop),
      liveNextStop:
          clearLiveNextStop ? null : (liveNextStop ?? this.liveNextStop),
      liveIsAtStop: liveIsAtStop ?? this.liveIsAtStop,
      liveAnomaly:
          clearLiveAnomaly ? null : (liveAnomaly ?? this.liveAnomaly),
      liveRecordedStopTimings:
          liveRecordedStopTimings ?? this.liveRecordedStopTimings,
      liveStopReason:
          clearLiveStopReason ? null : (liveStopReason ?? this.liveStopReason),
      liveTrackingError: clearLiveTrackingError
          ? null
          : (liveTrackingError ?? this.liveTrackingError),
      shouldShowBatteryOptimizationHint: shouldShowBatteryOptimizationHint ??
          this.shouldShowBatteryOptimizationHint,
    );
  }
}

class TripDetailsError extends TripDetailsState {
  final String message;
  TripDetailsError(this.message);
}

class TripDetailsCubit extends Cubit<TripDetailsState> {
  final TransitRepository _transitRepository;
  final MapCubit _mapCubit;
  final LiveGpsSource _gpsSource;
  final BatteryOptimizationChecker _batteryOptimizationChecker;
  final AndroidForegroundNotificationService _foregroundNotificationService;
  final LiveTripTracker Function(AdaptedTripTrackerInput input)? _trackerFactory;

  final String tripId;
  final String serviceDay;

  Timer? _refreshTimer;
  Timer? _inactivityTimer;
  bool _isFetching = false;

  LiveTripTracker? _liveTracker;
  StreamSubscription<TrackerUpdate>? _trackerSubscription;
  bool _foregroundNotificationActive = false;

  TripDetailsCubit({
    required TransitRepository transitRepository,
    required MapCubit mapCubit,
    required this.tripId,
    required this.serviceDay,
    LiveGpsSource? gpsSource,
    BatteryOptimizationChecker? batteryOptimizationChecker,
    AndroidForegroundNotificationService? foregroundNotificationService,
    LiveTripTracker Function(AdaptedTripTrackerInput input)? trackerFactory,
  })  : _transitRepository = transitRepository,
        _mapCubit = mapCubit,
        _gpsSource = gpsSource ?? LiveGpsSource(),
        _batteryOptimizationChecker =
            batteryOptimizationChecker ?? BatteryOptimizationChecker(),
        _foregroundNotificationService = foregroundNotificationService ??
            AndroidForegroundNotificationService(),
        _trackerFactory = trackerFactory,
        super(TripDetailsLoading()) {
    _loadData();
    _refreshTimer =
        Timer.periodic(const Duration(seconds: 60), (_) => _loadData());
  }

  void forceRefreshMap() {
    if (state is TripDetailsLoaded) {
      final trip = (state as TripDetailsLoaded).trip;
      final routeData = TripDetailsUtils.buildTripRouteMapData(trip);
      final vehicleMarker = TripDetailsUtils.buildTripVehicleMarker(trip, tripId);

      _mapCubit.showDesktopRouteOnBackgroundMap(
        routeData: routeData,
        vehicleMarker: vehicleMarker,
      );
    } else {
      _loadData();
    }
  }

  Future<void> refresh() => _loadData();

  Future<void> startLiveTracking({int? boardingStopIndex}) async {
    if (isClosed || state is! TripDetailsLoaded) return;

    await _teardownLiveTracking(stopTracker: true);
    if (isClosed || state is! TripDetailsLoaded) return;

    final currentLoaded = state as TripDetailsLoaded;
    final adapted = TerkaTripTrackerAdapter.fromTripMap(
      trip: currentLoaded.trip,
      serviceDay: serviceDay,
    );

    if (adapted.stops.isEmpty) {
      emit(currentLoaded.copyWith(
        isLiveTrackingActive: false,
        liveTrackerState: TrackerState.idle,
        clearLiveStopReason: true,
        clearLiveAnomaly: true,
        liveTrackingError:
            'A járathoz nem található érvényes megállóadat az élő követéshez.',
      ));
      return;
    }

    final tracker = _trackerFactory?.call(adapted) ??
        LiveTripTracker(
          stops: adapted.stops,
          segmentShapes: adapted.segmentShapes,
          config: const LiveTripTrackerConfig(
            shapeValidatorConfig: ShapeValidatorConfig(minLengthRatio: 0.98),
          ),
        );
    _liveTracker = tracker;

    _trackerSubscription = tracker.updates.listen(_onTrackerUpdate);
    tracker.start(boardingStopIndex: boardingStopIndex);

    try {
      await _gpsSource.startForTracker(
        tracker,
        onError: _onGpsStreamError,
      );
    } catch (e) {
      await _teardownLiveTracking(stopTracker: true);
      if (!isClosed && state is TripDetailsLoaded) {
        final message = e is LiveLocationException ? e.message : e.toString();
        emit((state as TripDetailsLoaded).copyWith(
          isLiveTrackingActive: false,
          liveTrackerState: TrackerState.idle,
          clearLiveDelaySeconds: true,
          liveDelaySource: DelaySource.unknown,
          liveCurrentStopIndex: -1,
          clearLiveCurrentStop: true,
          clearLiveNextStop: true,
          liveIsAtStop: false,
          clearLiveAnomaly: true,
          liveRecordedStopTimings: const {},
          clearLiveStopReason: true,
          liveTrackingError: message,
        ));
      }
      return;
    }

    // Best-effort Android foreground notification (do not fail tracking if denied).
    await _foregroundNotificationService.requestNotificationPermission();
    _foregroundNotificationActive = true;
    await _foregroundNotificationService.showOrUpdate(
      title: 'TERKA – Élő járatkövetés aktív',
      text: _buildNotificationText(tracker.currentUpdate),
    );

    _inactivityTimer?.cancel();
    _inactivityTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _liveTracker?.checkInactivity(DateTime.now().toUtc()),
    );

    var showBatteryHint = false;
    try {
      showBatteryHint =
          await _batteryOptimizationChecker.checkShouldShowHintOnce();
    } catch (_) {
      showBatteryHint = false;
    }

    if (isClosed) {
      await _teardownLiveTracking(stopTracker: true);
      return;
    }

    if (state is TripDetailsLoaded) {
      final update = tracker.currentUpdate;
      emit((state as TripDetailsLoaded).copyWith(
        isLiveTrackingActive: update.trackerState != TrackerState.stopped &&
            update.trackerState != TrackerState.idle,
        liveTrackerState: update.trackerState,
        liveDelaySeconds: update.delaySeconds,
        clearLiveDelaySeconds: update.delaySeconds == null,
        liveDelaySource: update.delaySource,
        liveCurrentStopIndex: update.currentStopIndex,
        liveCurrentStop: update.currentStop,
        clearLiveCurrentStop: update.currentStop == null,
        liveNextStop: update.nextStop,
        clearLiveNextStop: update.nextStop == null,
        liveIsAtStop: update.isAtStop,
        liveAnomaly: update.activeAnomaly,
        clearLiveAnomaly: update.activeAnomaly == null,
        liveRecordedStopTimings: update.recordedStopTimings,
        clearLiveStopReason: true,
        clearLiveTrackingError: true,
        shouldShowBatteryOptimizationHint: showBatteryHint,
      ));
    }
  }

  void confirmContinueLiveTracking({bool isDetour = true}) {
    _liveTracker?.confirmContinueTracking(isDetour: isDetour);
  }

  void dismissBatteryOptimizationHint() {
    if (isClosed || state is! TripDetailsLoaded) return;
    final loaded = state as TripDetailsLoaded;
    if (!loaded.shouldShowBatteryOptimizationHint) return;
    emit(loaded.copyWith(shouldShowBatteryOptimizationHint: false));
  }

  void dismissLiveStopReason() {
    if (isClosed || state is! TripDetailsLoaded) return;
    final loaded = state as TripDetailsLoaded;
    if (loaded.liveStopReason == null) return;
    emit(loaded.copyWith(clearLiveStopReason: true));
  }

  void clearLiveTrackingError() {
    if (isClosed || state is! TripDetailsLoaded) return;
    final loaded = state as TripDetailsLoaded;
    if (loaded.liveTrackingError == null) return;
    emit(loaded.copyWith(clearLiveTrackingError: true));
  }

  Future<void> stopLiveTracking() async {
    await _teardownLiveTracking(stopTracker: true);

    if (!isClosed && state is TripDetailsLoaded) {
      emit((state as TripDetailsLoaded).copyWith(
        isLiveTrackingActive: false,
        liveTrackerState: TrackerState.idle,
        clearLiveDelaySeconds: true,
        liveDelaySource: DelaySource.unknown,
        liveCurrentStopIndex: -1,
        clearLiveCurrentStop: true,
        clearLiveNextStop: true,
        liveIsAtStop: false,
        clearLiveAnomaly: true,
        liveRecordedStopTimings: const {},
        clearLiveStopReason: true,
        clearLiveTrackingError: true,
        shouldShowBatteryOptimizationHint: false,
      ));
    }
  }

  void _onTrackerUpdate(TrackerUpdate update) {
    if (isClosed || state is! TripDetailsLoaded) return;

    final loaded = state as TripDetailsLoaded;
    if (update.trackerState == TrackerState.stopped) {
      unawaited(_teardownLiveTracking(stopTracker: false));
      emit(loaded.copyWith(
        isLiveTrackingActive: false,
        liveTrackerState: TrackerState.stopped,
        liveDelaySeconds: update.delaySeconds,
        clearLiveDelaySeconds: update.delaySeconds == null,
        liveDelaySource: update.delaySource,
        liveCurrentStopIndex: update.currentStopIndex,
        liveCurrentStop: update.currentStop,
        clearLiveCurrentStop: update.currentStop == null,
        liveNextStop: update.nextStop,
        clearLiveNextStop: update.nextStop == null,
        liveIsAtStop: update.isAtStop,
        clearLiveAnomaly: true,
        liveRecordedStopTimings: update.recordedStopTimings,
        liveStopReason: update.stopReason,
        clearLiveStopReason: update.stopReason == null,
      ));
      return;
    }

    if (_foregroundNotificationActive) {
      unawaited(_foregroundNotificationService.showOrUpdate(
        title: 'TERKA – Élő járatkövetés aktív',
        text: _buildNotificationText(update),
      ));
    }

    emit(loaded.copyWith(
      isLiveTrackingActive: update.trackerState != TrackerState.idle,
      liveTrackerState: update.trackerState,
      liveDelaySeconds: update.delaySeconds,
      clearLiveDelaySeconds: update.delaySeconds == null,
      liveDelaySource: update.delaySource,
      liveCurrentStopIndex: update.currentStopIndex,
      liveCurrentStop: update.currentStop,
      clearLiveCurrentStop: update.currentStop == null,
      liveNextStop: update.nextStop,
      clearLiveNextStop: update.nextStop == null,
      liveIsAtStop: update.isAtStop,
      liveAnomaly: update.activeAnomaly,
      clearLiveAnomaly: update.activeAnomaly == null,
      liveRecordedStopTimings: update.recordedStopTimings,
    ));
  }

  String _buildNotificationText(TrackerUpdate update) {
    if (update.activeAnomaly != null) {
      return 'Eltérés vagy megállás észlelve – koppints a kezeléshez.';
    }
    if (update.trackerState == TrackerState.waitingForBoarding) {
      return 'Várakozás az elindulásra…';
    }
    final delayText = _shortDelayLabel(update.delaySeconds);
    if (update.isAtStop && update.currentStop != null) {
      final name = update.currentStop!.name ?? update.currentStop!.stopId;
      return '$delayText • Megállóban: $name';
    }
    if (update.nextStop != null) {
      final name = update.nextStop!.name ?? update.nextStop!.stopId;
      return '$delayText • Következő: $name';
    }
    return delayText;
  }

  String _shortDelayLabel(int? delaySeconds) {
    if (delaySeconds == null) return 'Késés számítása…';
    if (delaySeconds > 59) return '+${(delaySeconds / 60).round()} perc késés';
    if (delaySeconds < -59) return '${((-delaySeconds) / 60).round()} perc sietés';
    return 'Pontos';
  }

  void _onGpsStreamError(Object error) {
    if (isClosed || state is! TripDetailsLoaded) return;
    final message =
        error is LiveLocationException ? error.message : error.toString();
    emit((state as TripDetailsLoaded).copyWith(liveTrackingError: message));
  }

  Future<void> _teardownLiveTracking({required bool stopTracker}) async {
    _inactivityTimer?.cancel();
    _inactivityTimer = null;
    _foregroundNotificationActive = false;

    final sub = _trackerSubscription;
    _trackerSubscription = null;
    final tracker = _liveTracker;
    _liveTracker = null;

    await _gpsSource.stop();
    await _foregroundNotificationService.stop();
    await sub?.cancel();
    if (tracker != null) {
      if (stopTracker && tracker.state != TrackerState.stopped) {
        tracker.stop();
      }
      await tracker.dispose();
    }
  }

  @override
  Future<void> close() async {
    _refreshTimer?.cancel();
    await _teardownLiveTracking(stopTracker: true);
    _mapCubit.clearDesktopRouteSelection();
    return super.close();
  }

  Future<void> _loadData() async {
    if (_isFetching) return;
    _isFetching = true;

    if (state is TripDetailsLoaded) {
      emit((state as TripDetailsLoaded)
          .copyWith(isRefreshing: true, clearRefreshError: true));
    }

    try {
      final trip = await _transitRepository.fetchTripDetails(
        tripId: tripId,
        serviceDay: serviceDay,
      );

      if (trip == null) {
        if (state is TripDetailsLoaded) {
          emit((state as TripDetailsLoaded).copyWith(
            isRefreshing: false,
            refreshError: 'Nincs adat.',
          ));
        } else {
          emit(TripDetailsError('Nincs adat.'));
        }
        _isFetching = false;
        return;
      }

      if (state is TripDetailsLoaded) {
        emit((state as TripDetailsLoaded).copyWith(
          trip: trip,
          isRefreshing: false,
          clearRefreshError: true,
        ));
      } else {
        emit(TripDetailsLoaded(trip: trip));
      }

      final routeData = TripDetailsUtils.buildTripRouteMapData(trip);
      final vehicleMarker = TripDetailsUtils.buildTripVehicleMarker(trip, tripId);

      _mapCubit.showDesktopRouteOnBackgroundMap(
        routeData: routeData,
        vehicleMarker: vehicleMarker,
      );
    } catch (e) {
      if (state is TripDetailsLoaded) {
        emit((state as TripDetailsLoaded).copyWith(
          isRefreshing: false,
          refreshError: e.toString(),
        ));
      } else {
        emit(TripDetailsError(e.toString()));
      }
    } finally {
      _isFetching = false;
    }
  }
}
