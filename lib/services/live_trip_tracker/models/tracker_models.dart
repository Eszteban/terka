import 'trip_stop.dart';

/// Lifecycle states for [LiveTripTracker].
enum TrackerState {
  idle,
  waitingForBoarding,
  tracking,
  stopped,
}

/// Source used to produce the current delay value.
enum DelaySource {
  unknown,
  stopGeofence,
  shapeInterpolated,
  heldLastDelay,
  straightLineFallback,
}

/// Reason why the tracker transitioned to [TrackerState.stopped].
enum StopReason {
  manual,
  likelyAlightedMovingAway,
  likelyAlightedLowSpeed,
}

/// Non-destructive warning raised while tracking stays active.
/// The UI asks the user whether they alighted or the vehicle is on a detour.
enum TrackingAnomaly {
  lowSpeedBetweenStops,
  movingAwayFromRoute,
  detourDetected,
}

/// Measured arrival and departure timing for a stop geofence visit.
///
/// [actualArrivalTime] is the first GPS sample observed inside the stop's
/// geofence; [actualDepartureTime] is the last GPS sample observed inside it.
class RecordedStopTiming {
  final String stopId;
  final int stopIndex;
  final DateTime? actualArrivalTime;
  final DateTime? actualDepartureTime;
  final int? arrivalDelaySeconds;
  final int? departureDelaySeconds;

  const RecordedStopTiming({
    required this.stopId,
    required this.stopIndex,
    this.actualArrivalTime,
    this.actualDepartureTime,
    this.arrivalDelaySeconds,
    this.departureDelaySeconds,
  });

  RecordedStopTiming copyWith({
    String? stopId,
    int? stopIndex,
    DateTime? actualArrivalTime,
    DateTime? actualDepartureTime,
    int? arrivalDelaySeconds,
    int? departureDelaySeconds,
  }) {
    return RecordedStopTiming(
      stopId: stopId ?? this.stopId,
      stopIndex: stopIndex ?? this.stopIndex,
      actualArrivalTime: actualArrivalTime ?? this.actualArrivalTime,
      actualDepartureTime: actualDepartureTime ?? this.actualDepartureTime,
      arrivalDelaySeconds: arrivalDelaySeconds ?? this.arrivalDelaySeconds,
      departureDelaySeconds:
          departureDelaySeconds ?? this.departureDelaySeconds,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RecordedStopTiming &&
        other.stopId == stopId &&
        other.stopIndex == stopIndex &&
        other.actualArrivalTime == actualArrivalTime &&
        other.actualDepartureTime == actualDepartureTime &&
        other.arrivalDelaySeconds == arrivalDelaySeconds &&
        other.departureDelaySeconds == departureDelaySeconds;
  }

  @override
  int get hashCode => Object.hash(
        stopId,
        stopIndex,
        actualArrivalTime,
        actualDepartureTime,
        arrivalDelaySeconds,
        departureDelaySeconds,
      );

  @override
  String toString() =>
      'RecordedStopTiming(stopId: $stopId, index: $stopIndex, '
      'arr: $actualArrivalTime ($arrivalDelaySeconds s), '
      'dep: $actualDepartureTime ($departureDelaySeconds s))';
}

/// Recommended adaptive GPS sampling configuration for the current state.
class SamplingProfile {
  final Duration minInterval;
  final double minDistanceMeters;

  const SamplingProfile({
    required this.minInterval,
    required this.minDistanceMeters,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SamplingProfile &&
        other.minInterval == minInterval &&
        other.minDistanceMeters == minDistanceMeters;
  }

  @override
  int get hashCode => Object.hash(minInterval, minDistanceMeters);

  @override
  String toString() =>
      'SamplingProfile(minInterval: ${minInterval.inSeconds}s, minDistanceMeters: $minDistanceMeters)';
}

/// Configuration thresholds for [ShapeSegmentValidator].
class ShapeValidatorConfig {
  final double maxStopToShapeDistanceMeters;
  final double minLengthRatio;
  final double maxLengthRatio;
  final double maxConsecutivePointGapMeters;

  const ShapeValidatorConfig({
    this.maxStopToShapeDistanceMeters = 30.0,
    this.minLengthRatio = 1.0,
    this.maxLengthRatio = 2.2,
    this.maxConsecutivePointGapMeters = 500.0,
  });
}

/// Configuration thresholds and sampling profiles for [LiveTripTracker].
class LiveTripTrackerConfig {
  final double maxGpsAccuracyMeters;
  final double stopGeofenceRadiusMeters;
  final double maxShapeSnapDistanceMeters;
  final double detourDistanceThresholdMeters;
  final Duration detourDurationThreshold;
  final double boardingSpeedThresholdMps;
  final int boardingConsecutiveHighSpeedSamples;
  final double lowSpeedThresholdMps;
  final Duration lowSpeedStopDuration;
  final int movingAwayConsecutiveSamples;
  final double movingAwayMinDistanceIncreaseMeters;
  final SamplingProfile waitingForBoardingSampling;
  final SamplingProfile trackingSampling;
  final ShapeValidatorConfig shapeValidatorConfig;

  const LiveTripTrackerConfig({
    this.maxGpsAccuracyMeters = 30.0,
    this.stopGeofenceRadiusMeters = 40.0,
    this.maxShapeSnapDistanceMeters = 40.0,
    this.detourDistanceThresholdMeters = 50.0,
    this.detourDurationThreshold = const Duration(seconds: 15),
    this.boardingSpeedThresholdMps = 2.5,
    this.boardingConsecutiveHighSpeedSamples = 2,
    this.lowSpeedThresholdMps = 2.0,
    this.lowSpeedStopDuration = const Duration(seconds: 60),
    this.movingAwayConsecutiveSamples = 3,
    this.movingAwayMinDistanceIncreaseMeters = 100.0,
    this.waitingForBoardingSampling = const SamplingProfile(
      minInterval: Duration(seconds: 12),
      minDistanceMeters: 20.0,
    ),
    this.trackingSampling = const SamplingProfile(
      minInterval: Duration(seconds: 4),
      minDistanceMeters: 15.0,
    ),
    this.shapeValidatorConfig = const ShapeValidatorConfig(),
  });
}

/// Snapshot emitted on the tracker's stream whenever tracking state changes.
class TrackerUpdate {
  final int? delaySeconds;
  final DelaySource delaySource;

  /// Index into the sorted stops list (`-1` when not yet boarded).
  final int currentStopIndex;
  final TripStop? currentStop;
  final TripStop? nextStop;
  final bool isAtStop;
  final TrackerState trackerState;
  final double? segmentProgress;
  final int? lastConfirmedDelaySeconds;
  final SamplingProfile? samplingProfile;
  final StopReason? stopReason;
  final TrackingAnomaly? activeAnomaly;
  final Map<int, RecordedStopTiming> recordedStopTimings;
  final bool isOffRoute;
  final DateTime? timestamp;

  const TrackerUpdate({
    required this.delaySeconds,
    required this.delaySource,
    required this.currentStopIndex,
    this.currentStop,
    required this.nextStop,
    this.isAtStop = false,
    required this.trackerState,
    this.segmentProgress,
    this.lastConfirmedDelaySeconds,
    this.samplingProfile,
    this.stopReason,
    this.activeAnomaly,
    this.recordedStopTimings = const {},
    this.isOffRoute = false,
    this.timestamp,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! TrackerUpdate) return false;
    if (other.delaySeconds != delaySeconds ||
        other.delaySource != delaySource ||
        other.currentStopIndex != currentStopIndex ||
        other.currentStop != currentStop ||
        other.nextStop != nextStop ||
        other.isAtStop != isAtStop ||
        other.trackerState != trackerState ||
        other.segmentProgress != segmentProgress ||
        other.lastConfirmedDelaySeconds != lastConfirmedDelaySeconds ||
        other.samplingProfile != samplingProfile ||
        other.stopReason != stopReason ||
        other.activeAnomaly != activeAnomaly ||
        other.isOffRoute != isOffRoute ||
        other.timestamp != timestamp ||
        other.recordedStopTimings.length != recordedStopTimings.length) {
      return false;
    }
    for (final entry in recordedStopTimings.entries) {
      if (other.recordedStopTimings[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        delaySeconds,
        delaySource,
        currentStopIndex,
        currentStop,
        nextStop,
        isAtStop,
        trackerState,
        segmentProgress,
        lastConfirmedDelaySeconds,
        samplingProfile,
        stopReason,
        activeAnomaly,
        Object.hashAllUnordered(
          recordedStopTimings.entries.map((e) => Object.hash(e.key, e.value)),
        ),
        isOffRoute,
        timestamp,
      );

  @override
  String toString() =>
      'TrackerUpdate(state: $trackerState, delaySeconds: $delaySeconds, '
      'source: $delaySource, currentStopIndex: $currentStopIndex, '
      'isAtStop: $isAtStop, nextStop: ${nextStop?.stopId}, '
      'progress: $segmentProgress, isOffRoute: $isOffRoute, '
      'anomaly: $activeAnomaly, stopReason: $stopReason)';
}
