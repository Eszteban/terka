import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terka/controllers/map_cubit.dart';
import 'package:terka/controllers/trip_details_cubit.dart';
import 'package:terka/models/trip_stop_quick_info.dart';
import 'package:terka/repositories/transit_repository.dart';
import 'package:terka/services/live_trip_tracker/live_trip_tracker.dart';
import 'package:terka/services/live_trip_tracker/location/android_foreground_notification_service.dart';
import 'package:terka/services/live_trip_tracker/location/battery_optimization_checker.dart';
import 'package:terka/services/live_trip_tracker/location/geolocator_gps_source.dart';

const _origin = LatLng(47.4979, 19.0402);
const _earthRadius = 6371000.0;

LatLng _offsetMeters(
  LatLng origin, {
  double northMeters = 0.0,
  double eastMeters = 0.0,
}) {
  final dLat = (northMeters / _earthRadius) * (180.0 / math.pi);
  final dLon = (eastMeters /
          (_earthRadius * math.cos(origin.latitude * math.pi / 180.0))) *
      (180.0 / math.pi);
  return LatLng(origin.latitude + dLat, origin.longitude + dLon);
}

class _FakeTransitRepository implements TransitRepository {
  Map<String, dynamic>? tripResponse;

  _FakeTransitRepository(this.tripResponse);

  @override
  Future<Map<String, dynamic>?> fetchTripDetails({
    required String tripId,
    required String serviceDay,
  }) async {
    return tripResponse;
  }

  @override
  Future<Map<String, dynamic>?> fetchRouteDetails(
          {required String routeId}) async =>
      null;

  @override
  Future<Map<String, dynamic>?> fetchRoutePlans({
    required Map<String, dynamic> originalVariables,
    required String nextPageCursor,
  }) async =>
      null;

  @override
  Future<List<Map<String, dynamic>>?> fetchStopDetails({
    required List<String> stopIds,
    required DateTime selectedDate,
  }) async =>
      null;

  @override
  Future<TripStopQuickInfo?> fetchStopQuickInfo({
    required String stopId,
    required String fallbackName,
    Duration timeout = const Duration(seconds: 10),
  }) async =>
      null;

  @override
  Future<Map<String, dynamic>?> searchRoutePlans({
    required Map<String, dynamic> variables,
  }) async =>
      null;
}

class _MockLiveGpsSource extends LiveGpsSource {
  LiveTripTracker? attachedTracker;
  int startCalls = 0;
  int stopCalls = 0;
  Exception? errorToThrow;
  bool _running = false;

  @override
  bool get isRunning => _running;

  @override
  Future<void> startForTracker(
    LiveTripTracker tracker, {
    void Function(Object error)? onError,
  }) async {
    startCalls++;
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    attachedTracker = tracker;
    _running = true;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _running = false;
  }

  void pushSample(GpsSample sample) {
    attachedTracker?.processGpsSample(sample);
  }

  void pushBoardingAtStop(
    LatLng location,
    DateTime timestamp, {
    double speedMps = 4.0,
  }) {
    pushSample(GpsSample(
      lat: location.latitude,
      lon: location.longitude,
      accuracyMeters: 8.0,
      timestamp: timestamp.subtract(const Duration(seconds: 2)),
      speedMps: speedMps,
    ));
    pushSample(GpsSample(
      lat: location.latitude,
      lon: location.longitude,
      accuracyMeters: 8.0,
      timestamp: timestamp,
      speedMps: speedMps,
    ));
  }
}

class _FakeBatteryOptimizationChecker extends BatteryOptimizationChecker {
  final bool ignoring;
  final bool android;

  _FakeBatteryOptimizationChecker({
    required this.ignoring,
    this.android = true,
  }) : super(isAndroidOverride: () => android);

  @override
  Future<bool> isIgnoringBatteryOptimizations() async =>
      !android ? true : ignoring;
}

class _FakeForegroundNotificationService
    extends AndroidForegroundNotificationService {
  int requestPermissionCalls = 0;
  int showCalls = 0;
  int stopCalls = 0;
  String? lastTitle;
  String? lastText;

  _FakeForegroundNotificationService() : super(isAndroidOverride: () => true);

  @override
  Future<bool> requestNotificationPermission() async {
    requestPermissionCalls++;
    return true;
  }

  @override
  Future<void> showOrUpdate({
    required String title,
    required String text,
  }) async {
    showCalls++;
    lastTitle = title;
    lastText = text;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
  }
}

Map<String, dynamic> _buildSampleTrip() {
  final s0 = _origin;
  final s1 = _offsetMeters(_origin, eastMeters: 800);
  return {
    'route': {
      'shortName': '7',
      'color': '0A84FF',
      'textColor': 'FFFFFF',
    },
    'stoptimes': [
      {
        'scheduledArrival': 10 * 3600, // 10:00 CET = 09:00 UTC on 2026-12-22
        'scheduledDeparture': 10 * 3600,
        'realtime': false,
        'stop': {
          'id': 'S0',
          'name': 'Első megálló',
          'lat': s0.latitude,
          'lon': s0.longitude,
          'platformCode': '1',
        },
      },
      {
        'scheduledArrival': 10 * 3600 + 300, // 10:05 CET = 09:05 UTC
        'scheduledDeparture': 10 * 3600 + 300,
        'realtime': false,
        'stop': {
          'id': 'S1',
          'name': 'Második megálló',
          'lat': s1.latitude,
          'lon': s1.longitude,
          'platformCode': '2',
        },
      },
    ],
  };
}

void main() {
  // 10:00:00 CET on 2026-12-22 is 09:00:00 UTC.
  final s0ScheduledUtc = DateTime.utc(2026, 12, 22, 9, 0, 0);

  late _FakeTransitRepository repo;
  late MapCubit mapCubit;
  late _MockLiveGpsSource gpsSource;
  late _FakeForegroundNotificationService notificationService;
  late TripDetailsCubit cubit;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    repo = _FakeTransitRepository(_buildSampleTrip());
    mapCubit = MapCubit();
    gpsSource = _MockLiveGpsSource();
    notificationService = _FakeForegroundNotificationService();
    cubit = TripDetailsCubit(
      transitRepository: repo,
      mapCubit: mapCubit,
      tripId: 'TRIP:1',
      serviceDay: '2026-12-22',
      gpsSource: gpsSource,
      foregroundNotificationService: notificationService,
      batteryOptimizationChecker: _FakeBatteryOptimizationChecker(
        ignoring: true,
        android: false,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state, isA<TripDetailsLoaded>());
  });

  tearDown(() async {
    await cubit.close();
    await Future<void>.delayed(Duration.zero);
    await mapCubit.close();
  });

  test(
      'startLiveTracking -> foreground notification -> boarding -> refresh preserves -> stopLiveTracking',
      () async {
    await cubit.startLiveTracking();
    expect(gpsSource.startCalls, 1);
    expect(gpsSource.isRunning, isTrue);
    expect(notificationService.requestPermissionCalls, 1);
    expect(notificationService.showCalls, 1);
    expect(notificationService.lastText, contains('Várakozás'));

    var loaded = cubit.state as TripDetailsLoaded;
    expect(loaded.isLiveTrackingActive, isTrue);
    expect(loaded.liveTrackerState, TrackerState.waitingForBoarding);
    expect(loaded.liveNextStop?.stopId, 'S0');

    // Confirmed boarding at stop 0 with +25s delay.
    gpsSource.pushBoardingAtStop(
      _origin,
      s0ScheduledUtc.add(const Duration(seconds: 25)),
    );
    await Future<void>.delayed(Duration.zero);

    loaded = cubit.state as TripDetailsLoaded;
    expect(loaded.isLiveTrackingActive, isTrue);
    expect(loaded.liveTrackerState, TrackerState.tracking);
    expect(loaded.liveIsAtStop, isTrue);
    expect(loaded.liveCurrentStop?.stopId, 'S0');
    expect(loaded.liveCurrentStopIndex, 0);
    expect(loaded.liveNextStop?.stopId, 'S1');
    expect(loaded.liveDelaySource, DelaySource.stopGeofence);
    expect(loaded.liveDelaySeconds, 25);
    expect(loaded.liveRecordedStopTimings[0], isNotNull);
    expect(notificationService.lastText, contains('Megállóban: Első megálló'));

    // Periodic refresh must preserve active live tracking fields.
    await cubit.refresh();
    await Future<void>.delayed(Duration.zero);

    loaded = cubit.state as TripDetailsLoaded;
    expect(loaded.isLiveTrackingActive, isTrue);
    expect(loaded.liveTrackerState, TrackerState.tracking);
    expect(loaded.liveDelaySeconds, 25);
    expect(loaded.liveIsAtStop, isTrue);

    // Manual stop clears state and stops GPS + foreground notification.
    await cubit.stopLiveTracking();
    expect(gpsSource.stopCalls, greaterThanOrEqualTo(1));
    expect(notificationService.stopCalls, greaterThanOrEqualTo(1));
    expect(gpsSource.isRunning, isFalse);

    loaded = cubit.state as TripDetailsLoaded;
    expect(loaded.isLiveTrackingActive, isFalse);
    expect(loaded.liveTrackerState, TrackerState.idle);
    expect(loaded.liveDelaySeconds, isNull);
    expect(loaded.liveIsAtStop, isFalse);
    expect(loaded.liveCurrentStop, isNull);
    expect(loaded.liveRecordedStopTimings, isEmpty);
  });

  test(
      'low speed > 60s between stops raises anomaly without stopping; confirmContinueLiveTracking clears it',
      () async {
    await cubit.startLiveTracking();
    gpsSource.pushBoardingAtStop(_origin, s0ScheduledUtc, speedMps: 5.0);

    final mid = _offsetMeters(_origin, eastMeters: 300);
    gpsSource.pushSample(GpsSample(
      lat: mid.latitude,
      lon: mid.longitude,
      accuracyMeters: 5.0,
      timestamp: s0ScheduledUtc.add(const Duration(seconds: 60)),
      speedMps: 0.4,
    ));
    gpsSource.pushSample(GpsSample(
      lat: mid.latitude,
      lon: mid.longitude,
      accuracyMeters: 5.0,
      timestamp: s0ScheduledUtc.add(const Duration(seconds: 125)),
      speedMps: 0.4,
    ));
    await Future<void>.delayed(Duration.zero);

    var loaded = cubit.state as TripDetailsLoaded;
    expect(loaded.isLiveTrackingActive, isTrue);
    expect(loaded.liveTrackerState, TrackerState.tracking);
    expect(loaded.liveAnomaly, TrackingAnomaly.lowSpeedBetweenStops);
    expect(gpsSource.isRunning, isTrue);

    cubit.confirmContinueLiveTracking(isDetour: true);
    await Future<void>.delayed(Duration.zero);

    loaded = cubit.state as TripDetailsLoaded;
    expect(loaded.isLiveTrackingActive, isTrue);
    expect(loaded.liveAnomaly, isNull);
  });

  test('permission failure sets liveTrackingError and keeps tracking inactive',
      () async {
    gpsSource.errorToThrow = const LiveLocationException(
      LocationPermissionFailureReason.permissionDeniedForever,
      'A helymeghatározási engedély véglegesen meg lett tagadva.',
    );

    await cubit.startLiveTracking();

    final loaded = cubit.state as TripDetailsLoaded;
    expect(loaded.isLiveTrackingActive, isFalse);
    expect(loaded.liveTrackerState, TrackerState.idle);
    expect(loaded.liveTrackingError, contains('véglegesen meg lett tagadva'));
    expect(gpsSource.isRunning, isFalse);
  });

  test('close() stops GPS source and foreground notification', () async {
    await cubit.startLiveTracking();
    expect(gpsSource.isRunning, isTrue);

    await cubit.close();
    expect(gpsSource.isRunning, isFalse);
    expect(notificationService.stopCalls, greaterThanOrEqualTo(1));
  });

  test(
      'shows one-time battery optimization hint on Android when not exempt and persists via SharedPreferences',
      () async {
    SharedPreferences.setMockInitialValues({});
    final androidGps = _MockLiveGpsSource();
    final androidCubit = TripDetailsCubit(
      transitRepository: repo,
      mapCubit: mapCubit,
      tripId: 'TRIP:1',
      serviceDay: '2026-12-22',
      gpsSource: androidGps,
      foregroundNotificationService: _FakeForegroundNotificationService(),
      batteryOptimizationChecker: _FakeBatteryOptimizationChecker(
        ignoring: false,
        android: true,
      ),
    );
    await Future<void>.delayed(Duration.zero);

    await androidCubit.startLiveTracking();
    var loaded = androidCubit.state as TripDetailsLoaded;
    expect(loaded.shouldShowBatteryOptimizationHint, isTrue);

    androidCubit.dismissBatteryOptimizationHint();
    loaded = androidCubit.state as TripDetailsLoaded;
    expect(loaded.shouldShowBatteryOptimizationHint, isFalse);

    await androidCubit.stopLiveTracking();
    await androidCubit.startLiveTracking();
    loaded = androidCubit.state as TripDetailsLoaded;
    expect(loaded.shouldShowBatteryOptimizationHint, isFalse);

    await androidCubit.close();
  });

  test('does not show battery optimization hint when already exempt on Android',
      () async {
    SharedPreferences.setMockInitialValues({});
    final exemptChecker = _FakeBatteryOptimizationChecker(
      ignoring: true,
      android: true,
    );
    expect(await exemptChecker.checkShouldShowHintOnce(), isFalse);
  });
}
