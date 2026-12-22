import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../live_trip_tracker_service.dart';
import '../models/gps_sample.dart';
import '../models/tracker_models.dart';

/// Specific reason why live location access could not be acquired.
enum LocationPermissionFailureReason {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
}

/// Typed exception thrown by [LiveGpsSource] when location services or
/// permissions are unavailable.
class LiveLocationException implements Exception {
  final LocationPermissionFailureReason reason;
  final String message;

  const LiveLocationException(this.reason, this.message);

  @override
  String toString() => 'LiveLocationException($reason): $message';
}

/// Real device GPS source backed by `geolocator`.
///
/// Handles permission checks, converts [Position] events to [GpsSample],
/// restarts the position stream automatically when [LiveTripTracker] changes
/// its [SamplingProfile], and configures an Android foreground notification so
/// tracking stays alive with the screen locked.
class LiveGpsSource {
  final String notificationTitle;
  final String notificationText;
  final String notificationChannelName;

  StreamSubscription<TrackerUpdate>? _trackerSubscription;
  StreamSubscription<Position>? _positionSubscription;
  SamplingProfile? _activeProfile;
  bool _isRunning = false;
  int _sessionToken = 0;

  LiveGpsSource({
    this.notificationTitle = 'TERKA – Élő járatkövetés aktív',
    this.notificationText =
        'A járat aktuális pozíciójának és késésének követése folyamatban van.',
    this.notificationChannelName = 'TERKA élő járatkövetés',
  });

  bool get isRunning => _isRunning;
  SamplingProfile? get activeSamplingProfile => _activeProfile;

  /// Checks whether device location services are enabled and requests
  /// permission if currently denied. Throws [LiveLocationException] on failure.
  Future<void> ensureLocationPermission() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LiveLocationException(
        LocationPermissionFailureReason.serviceDisabled,
        'A helymeghatározás ki van kapcsolva az eszközön.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.deniedForever) {
      throw const LiveLocationException(
        LocationPermissionFailureReason.permissionDeniedForever,
        'A helymeghatározási engedély véglegesen meg lett tagadva. Engedélyezd a rendszerbeállításokban.',
      );
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.unableToDetermine) {
      throw const LiveLocationException(
        LocationPermissionFailureReason.permissionDenied,
        'A helymeghatározási engedély nélkül nem indítható el az élő járatkövetés.',
      );
    }
  }

  /// Converts a [Position] from `geolocator` into a pure-Dart [GpsSample].
  static GpsSample positionToGpsSample(Position position) {
    return GpsSample(
      lat: position.latitude,
      lon: position.longitude,
      accuracyMeters: position.accuracy,
      timestamp: position.timestamp.toUtc(),
      speedMps: position.speed >= 0.0 ? position.speed : null,
    );
  }

  /// Builds platform-appropriate [LocationSettings] from the tracker's current
  /// [SamplingProfile], enabling an ongoing foreground notification on Android.
  LocationSettings buildLocationSettings(
    SamplingProfile profile, {
    TargetPlatform? targetPlatformOverride,
    bool? isWebOverride,
  }) {
    final distanceFilter = profile.minDistanceMeters.round().clamp(0, 10000);
    final isWeb = isWebOverride ?? kIsWeb;
    final platform = targetPlatformOverride ?? defaultTargetPlatform;

    if (!isWeb && platform == TargetPlatform.android) {
      // The ongoing notification is owned by AndroidForegroundNotificationService
      // (LiveTrackingForegroundService) so it stays visible even when a map view
      // already holds Geolocator's singleton position stream open.
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilter,
        intervalDuration: profile.minInterval,
      );
    }

    if (!isWeb &&
        (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS)) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.otherNavigation,
        distanceFilter: distanceFilter,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
      );
    }

    return LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: distanceFilter,
    );
  }

  /// Starts streaming GPS positions into [tracker] and adapts the stream
  /// settings automatically whenever [tracker]'s [SamplingProfile] changes.
  Future<void> startForTracker(
    LiveTripTracker tracker, {
    void Function(Object error)? onError,
  }) async {
    await stop();
    final token = ++_sessionToken;

    await ensureLocationPermission();
    if (token != _sessionToken) return;

    _isRunning = true;

    _trackerSubscription = tracker.updates.listen((update) {
      if (token != _sessionToken) return;
      if (update.trackerState == TrackerState.stopped ||
          update.trackerState == TrackerState.idle) {
        unawaited(stop());
        return;
      }

      final nextProfile = update.samplingProfile;
      if (nextProfile != null && nextProfile != _activeProfile) {
        _restartPositionStream(
          tracker: tracker,
          profile: nextProfile,
          token: token,
          onError: onError,
        );
      }
    });

    final initialProfile = tracker.currentSamplingProfile ??
        tracker.config.waitingForBoardingSampling;
    _restartPositionStream(
      tracker: tracker,
      profile: initialProfile,
      token: token,
      onError: onError,
    );
  }

  void _restartPositionStream({
    required LiveTripTracker tracker,
    required SamplingProfile profile,
    required int token,
    void Function(Object error)? onError,
  }) {
    final previous = _positionSubscription;
    _positionSubscription = null;
    if (previous != null) {
      unawaited(previous.cancel());
    }

    if (!_isRunning || token != _sessionToken) return;

    _activeProfile = profile;
    final settings = buildLocationSettings(profile);

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: settings,
    ).listen(
      (position) {
        if (!_isRunning || token != _sessionToken) return;
        tracker.processGpsSample(positionToGpsSample(position));
      },
      onError: (Object error) {
        if (!_isRunning || token != _sessionToken) return;
        onError?.call(error);
      },
    );
  }

  /// Stops listening to GPS and tracker updates.
  Future<void> stop() async {
    _sessionToken++;
    _isRunning = false;
    _activeProfile = null;

    final trackerSub = _trackerSubscription;
    _trackerSubscription = null;
    final posSub = _positionSubscription;
    _positionSubscription = null;

    await trackerSub?.cancel();
    await posSub?.cancel();
  }
}
