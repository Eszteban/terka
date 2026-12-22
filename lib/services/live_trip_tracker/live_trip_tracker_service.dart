import 'dart:async';
import 'dart:math' as math;

import 'estimators/progress_estimator.dart';
import 'geo/geo_math.dart';
import 'models/gps_sample.dart';
import 'models/lat_lng.dart';
import 'models/tracker_models.dart';
import 'models/trip_segment.dart';
import 'models/trip_stop.dart';
import 'validation/shape_segment_validator.dart';

/// Segment-based hybrid live trip tracking and delay calculation service.
///
/// Uses stop-geofence detection as the primary source of truth, enhanced with
/// an optional pre-validated shape-based progress estimator between stops and
/// non-destructive anomaly warnings on detours or prolonged stops.
class LiveTripTracker {
  final LiveTripTrackerConfig config;
  final ShapeSegmentValidator shapeValidator;
  final ProgressEstimator primaryEstimator;
  final ProgressEstimator fallbackEstimator;

  late final List<TripStop> _stops;
  late final List<TripSegment> _segments;

  final StreamController<TrackerUpdate> _controller =
      StreamController<TrackerUpdate>.broadcast();

  StreamSubscription<GpsSample>? _gpsSubscription;
  TrackerUpdate _currentUpdate;

  int _minBoardingIndex = 0;
  int _currentStopIndex = -1;
  int? _lastConfirmedDelaySeconds;

  final Map<int, RecordedStopTiming> _recordedStopTimings = {};
  bool _isAtStop = false;
  TrackingAnomaly? _activeAnomaly;
  bool _detourAcknowledgedUntilNextStop = false;

  int? _pendingBoardingStopIndex;
  DateTime? _pendingBoardingFirstInCircleTime;
  DateTime? _pendingBoardingLastInCircleTime;
  double? _boardingOriginDistToNextStopMeters;
  int _consecutiveBoardingSpeedSamples = 0;

  bool _isDetourFallbackActive = false;
  DateTime? _offShapeSince;
  DateTime? _lowSpeedSince;
  double? _bestShapeAlongTrackMeters;
  double? _bestDistanceToNextStopMeters;
  double? _lastDistanceToNextStopMeters;
  int _consecutiveMovingAwayCount = 0;
  GpsSample? _lastAcceptedSample;
  bool _isDisposed = false;

  LiveTripTracker({
    required List<TripStop> stops,
    List<List<LatLng>?>? segmentShapes,
    this.config = const LiveTripTrackerConfig(),
    ShapeSegmentValidator? shapeValidator,
    ProgressEstimator? primaryEstimator,
    ProgressEstimator? fallbackEstimator,
  })  : shapeValidator = shapeValidator ??
            ShapeSegmentValidator(config: config.shapeValidatorConfig),
        primaryEstimator = primaryEstimator ??
            ShapeProgressEstimator(
              maxDistanceFromShapeMeters: config.maxShapeSnapDistanceMeters,
            ),
        fallbackEstimator = fallbackEstimator ?? const HoldLastDelayEstimator(),
        _currentUpdate = const TrackerUpdate(
          delaySeconds: null,
          delaySource: DelaySource.unknown,
          currentStopIndex: -1,
          nextStop: null,
          trackerState: TrackerState.idle,
        ) {
    if (stops.isEmpty) {
      throw ArgumentError.value(stops, 'stops', 'Stops list must not be empty');
    }

    final sortedStops = List<TripStop>.from(stops)
      ..sort((a, b) => a.stopSequence.compareTo(b.stopSequence));
    _stops = List.unmodifiable(sortedStops);

    final builtSegments = <TripSegment>[];
    for (var i = 0; i < _stops.length - 1; i++) {
      final shape = (segmentShapes != null && i < segmentShapes.length)
          ? segmentShapes[i]
          : null;
      builtSegments.add(
        this.shapeValidator.buildSegment(
              index: i,
              fromStop: _stops[i],
              toStop: _stops[i + 1],
              shapePoints: shape,
            ),
      );
    }
    _segments = List.unmodifiable(builtSegments);
  }

  Stream<TrackerUpdate> get updates => _controller.stream;
  TrackerUpdate get currentUpdate => _currentUpdate;
  TrackerState get state => _currentUpdate.trackerState;
  SamplingProfile? get currentSamplingProfile => _currentUpdate.samplingProfile;
  List<TripStop> get stops => _stops;
  List<TripSegment> get segments => _segments;
  Map<int, RecordedStopTiming> get recordedStopTimings =>
      Map.unmodifiable(_recordedStopTimings);

  /// Transitions from `idle` (or resets from a previous session) into
  /// [TrackerState.waitingForBoarding].
  void start({int? boardingStopIndex}) {
    if (_isDisposed) return;

    if (boardingStopIndex != null &&
        (boardingStopIndex < 0 || boardingStopIndex >= _stops.length)) {
      throw RangeError.index(
        boardingStopIndex,
        _stops,
        'boardingStopIndex',
        'boardingStopIndex must be within [0, ${_stops.length - 1}]',
      );
    }

    _minBoardingIndex = boardingStopIndex ?? 0;
    _currentStopIndex = -1;
    _lastConfirmedDelaySeconds = null;
    _lastAcceptedSample = null;
    _recordedStopTimings.clear();
    _isAtStop = false;
    _activeAnomaly = null;
    _detourAcknowledgedUntilNextStop = false;
    _resetWaitingState();
    _resetBetweenStopState();

    _emit(
      TrackerUpdate(
        delaySeconds: null,
        delaySource: DelaySource.unknown,
        currentStopIndex: -1,
        currentStop: null,
        nextStop: _stops[_minBoardingIndex],
        isAtStop: false,
        trackerState: TrackerState.waitingForBoarding,
        samplingProfile: config.waitingForBoardingSampling,
      ),
    );
  }

  /// Stops tracking and transitions to [TrackerState.stopped].
  void stop({StopReason reason = StopReason.manual}) {
    if (_isDisposed) return;

    _gpsSubscription?.cancel();
    _gpsSubscription = null;
    _activeAnomaly = null;

    _emit(
      TrackerUpdate(
        delaySeconds: _currentUpdate.delaySeconds,
        delaySource: _currentUpdate.delaySource,
        currentStopIndex: _currentUpdate.currentStopIndex,
        currentStop: _currentUpdate.currentStop,
        nextStop: _currentUpdate.nextStop,
        isAtStop: _isAtStop,
        trackerState: TrackerState.stopped,
        segmentProgress: _currentUpdate.segmentProgress,
        lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
        samplingProfile: null,
        stopReason: reason,
        activeAnomaly: null,
        recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
        isOffRoute: _currentUpdate.isOffRoute,
        timestamp: _currentUpdate.timestamp,
      ),
    );
  }

  /// Dismisses the active anomaly and keeps tracking. When [isDetour] is true,
  /// shape interpolation stays in fallback until a forward stop geofence is
  /// reached, allowing the tracker to re-anchor cleanly even if stops are skipped.
  void confirmContinueTracking({bool isDetour = true}) {
    if (_isDisposed || state != TrackerState.tracking) return;

    _activeAnomaly = null;
    _lowSpeedSince = null;
    _consecutiveMovingAwayCount = 0;
    _bestDistanceToNextStopMeters = null;
    _lastDistanceToNextStopMeters = null;
    _detourAcknowledgedUntilNextStop = true;
    if (isDetour) {
      _isDetourFallbackActive = true;
    }

    _emit(
      TrackerUpdate(
        delaySeconds: _currentUpdate.delaySeconds,
        delaySource: _currentUpdate.delaySource,
        currentStopIndex: _currentStopIndex,
        currentStop: _currentStopOrNull(),
        nextStop: _nextStopAfter(_currentStopIndex),
        isAtStop: _isAtStop,
        trackerState: TrackerState.tracking,
        segmentProgress: _currentUpdate.segmentProgress,
        lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
        samplingProfile: config.trackingSampling,
        activeAnomaly: null,
        recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
        isOffRoute: _isDetourFallbackActive,
        timestamp: _currentUpdate.timestamp,
      ),
    );
  }

  /// Checks whether the tracker has received no GPS updates for longer than
  /// [LiveTripTrackerConfig.lowSpeedStopDuration] while moving between stops,
  /// raising [TrackingAnomaly.lowSpeedBetweenStops] without stopping tracking.
  void checkInactivity(DateTime now) {
    if (_isDisposed ||
        state != TrackerState.tracking ||
        _isAtStop ||
        _detourAcknowledgedUntilNextStop ||
        _lastAcceptedSample == null) {
      return;
    }

    if (now.difference(_lastAcceptedSample!.timestamp) >
            config.lowSpeedStopDuration &&
        _activeAnomaly != TrackingAnomaly.lowSpeedBetweenStops) {
      _activeAnomaly = TrackingAnomaly.lowSpeedBetweenStops;
      _emit(
        TrackerUpdate(
          delaySeconds: _currentUpdate.delaySeconds,
          delaySource: _currentUpdate.delaySource,
          currentStopIndex: _currentStopIndex,
          currentStop: _currentStopOrNull(),
          nextStop: _nextStopAfter(_currentStopIndex),
          isAtStop: false,
          trackerState: TrackerState.tracking,
          segmentProgress: _currentUpdate.segmentProgress,
          lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
          samplingProfile: config.trackingSampling,
          activeAnomaly: _activeAnomaly,
          recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
          isOffRoute: _isDetourFallbackActive,
          timestamp: now,
        ),
      );
    }
  }

  /// Attaches an external GPS stream to this tracker. Any previously attached
  /// stream subscription is cancelled first.
  StreamSubscription<GpsSample> attachGpsStream(Stream<GpsSample> gpsStream) {
    _gpsSubscription?.cancel();
    _gpsSubscription = gpsStream.listen(processGpsSample);
    return _gpsSubscription!;
  }

  /// Processes a single incoming [GpsSample] through noise filtering,
  /// stop-geofence matching, detour detection, anomaly checks, and
  /// delay estimation.
  void processGpsSample(GpsSample sample) {
    if (_isDisposed) return;
    if (state == TrackerState.idle || state == TrackerState.stopped) return;

    // Noise filter: drop inaccurate fixes.
    if (sample.accuracyMeters > config.maxGpsAccuracyMeters) return;

    // Ignore out-of-order samples older than the last accepted sample.
    if (_lastAcceptedSample != null &&
        sample.timestamp.isBefore(_lastAcceptedSample!.timestamp)) {
      return;
    }

    if (state == TrackerState.waitingForBoarding) {
      _handleWaitingForBoarding(sample);
      return;
    }

    _handleTracking(sample);
  }

  void _handleWaitingForBoarding(GpsSample sample) {
    final matchedIndex = _findClosestStopInGeofence(
      location: sample.location,
      startIndex: _minBoardingIndex,
    );

    if (matchedIndex != null) {
      if (_pendingBoardingStopIndex != matchedIndex) {
        _pendingBoardingFirstInCircleTime = sample.timestamp;
      } else {
        _pendingBoardingFirstInCircleTime ??= sample.timestamp;
      }
      _pendingBoardingStopIndex = matchedIndex;
      _pendingBoardingLastInCircleTime = sample.timestamp;
      if (matchedIndex + 1 < _stops.length) {
        _boardingOriginDistToNextStopMeters = GeoMath.haversineMeters(
          sample.location,
          _stops[matchedIndex + 1].location,
        );
      } else {
        _boardingOriginDistToNextStopMeters = null;
      }
    }

    // Trigger 1: consecutive accurate samples with speedMps >= boardingSpeedThresholdMps.
    if (sample.speedMps != null &&
        sample.speedMps! >= config.boardingSpeedThresholdMps) {
      _consecutiveBoardingSpeedSamples++;
    } else {
      _consecutiveBoardingSpeedSamples = 0;
    }
    final triggeredBySpeed = _consecutiveBoardingSpeedSamples >=
        config.boardingConsecutiveHighSpeedSamples;

    // Trigger 2: exited the origin stop's 40m circle and approaching next stop.
    var triggeredByDeparture = false;
    final originIndex = _pendingBoardingStopIndex;
    final originDistToNext = _boardingOriginDistToNextStopMeters;
    if (originIndex != null &&
        originIndex + 1 < _stops.length &&
        originDistToNext != null) {
      final distToOrigin = GeoMath.haversineMeters(
        sample.location,
        _stops[originIndex].location,
      );
      final distToNext = GeoMath.haversineMeters(
        sample.location,
        _stops[originIndex + 1].location,
      );
      triggeredByDeparture = distToOrigin > config.stopGeofenceRadiusMeters &&
          distToNext < originDistToNext;
    }

    if (!triggeredBySpeed && !triggeredByDeparture) {
      _lastAcceptedSample = sample;
      return;
    }

    final boardingIndex =
        matchedIndex ?? _pendingBoardingStopIndex ?? _minBoardingIndex;
    final firstInCircleTime = _pendingBoardingFirstInCircleTime;
    final lastInCircleTime = _pendingBoardingLastInCircleTime;
    _resetWaitingState();

    _currentStopIndex = boardingIndex;
    _activeAnomaly = null;
    _detourAcknowledgedUntilNextStop = false;
    _resetBetweenStopState();

    if (matchedIndex != null) {
      final arrivalTime = firstInCircleTime ?? sample.timestamp;
      final departureTime = sample.timestamp;
      _recordStopArrival(boardingIndex, arrivalTime, departureTime);
      _lastConfirmedDelaySeconds = _calculateDelaySeconds(
        now: arrivalTime,
        scheduled: _stops[boardingIndex].arrivalTime,
      );
      if (departureTime.isAfter(_stops[boardingIndex].departureTime)) {
        _lastConfirmedDelaySeconds = _calculateDelaySeconds(
          now: departureTime,
          scheduled: _stops[boardingIndex].departureTime,
        );
      }
      _isAtStop = true;
      _lastAcceptedSample = sample;

      _emit(
        TrackerUpdate(
          delaySeconds: _lastConfirmedDelaySeconds,
          delaySource: DelaySource.stopGeofence,
          currentStopIndex: boardingIndex,
          currentStop: _stops[boardingIndex],
          nextStop: _nextStopAfter(boardingIndex),
          isAtStop: true,
          trackerState: TrackerState.tracking,
          lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
          samplingProfile: config.trackingSampling,
          activeAnomaly: null,
          recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
          isOffRoute: false,
          timestamp: sample.timestamp,
        ),
      );
      return;
    }

    // Already outside the origin stop's geofence: record origin stop timing
    // from the waiting-phase circle samples, anchor delay to departure, and
    // immediately evaluate this sample in TRACKING mode without duplicate emit.
    final arrivalTime = firstInCircleTime ?? lastInCircleTime ?? sample.timestamp;
    final departureTime = lastInCircleTime ?? sample.timestamp;
    _recordStopArrival(boardingIndex, arrivalTime, departureTime);
    _lastConfirmedDelaySeconds = _calculateDelaySeconds(
      now: departureTime,
      scheduled: _stops[boardingIndex].departureTime,
    );
    _isAtStop = false;
    _currentUpdate = TrackerUpdate(
      delaySeconds: _lastConfirmedDelaySeconds,
      delaySource: DelaySource.stopGeofence,
      currentStopIndex: boardingIndex,
      currentStop: _stops[boardingIndex],
      nextStop: _nextStopAfter(boardingIndex),
      isAtStop: false,
      trackerState: TrackerState.tracking,
      lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
      samplingProfile: config.trackingSampling,
      activeAnomaly: null,
      recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
      isOffRoute: false,
      timestamp: departureTime,
    );
    _handleTracking(sample);
  }

  void _handleTracking(GpsSample sample) {
    final currentSeq = _stops[_currentStopIndex].stopSequence;

    // 1. Unified stop geofence check: among all eligible stops
    // (index >= current && seq >= current_stop_sequence) within radius,
    // activate the closest one (min distance). Also skips bypassed stops on detour.
    final closestMatch = _findClosestStopInGeofence(
      location: sample.location,
      startIndex: _currentStopIndex,
      minSequence: currentSeq,
    );

    if (closestMatch != null) {
      _isAtStop = true;
      _activeAnomaly = null;
      _detourAcknowledgedUntilNextStop = false;

      if (closestMatch > _currentStopIndex) {
        _currentStopIndex = closestMatch;
        _recordStopArrival(closestMatch, sample.timestamp, sample.timestamp);
        _lastConfirmedDelaySeconds = _calculateDelaySeconds(
          now: sample.timestamp,
          scheduled: _stops[closestMatch].arrivalTime,
        );
        _resetBetweenStopState();
      } else {
        _lowSpeedSince = null;
        final updatedTiming =
            _updateStopDeparture(closestMatch, sample.timestamp);
        if (sample.timestamp.isAfter(_stops[closestMatch].departureTime)) {
          _lastConfirmedDelaySeconds = updatedTiming.departureDelaySeconds;
        }
      }
      _lastAcceptedSample = sample;

      _emit(
        TrackerUpdate(
          delaySeconds: _lastConfirmedDelaySeconds,
          delaySource: DelaySource.stopGeofence,
          currentStopIndex: _currentStopIndex,
          currentStop: _stops[_currentStopIndex],
          nextStop: _nextStopAfter(_currentStopIndex),
          isAtStop: true,
          trackerState: TrackerState.tracking,
          lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
          samplingProfile: config.trackingSampling,
          activeAnomaly: null,
          recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
          isOffRoute: false,
          timestamp: sample.timestamp,
        ),
      );
      return;
    }

    // Outside every eligible stop geofence -> moving between stops.
    _isAtStop = false;

    // 2. Past the final stop geofence: hold last confirmed delay.
    if (_currentStopIndex >= _stops.length - 1) {
      _lastAcceptedSample = sample;

      _emit(
        TrackerUpdate(
          delaySeconds: _lastConfirmedDelaySeconds,
          delaySource: DelaySource.heldLastDelay,
          currentStopIndex: _currentStopIndex,
          currentStop: _stops[_currentStopIndex],
          nextStop: null,
          isAtStop: false,
          trackerState: TrackerState.tracking,
          lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
          samplingProfile: config.trackingSampling,
          activeAnomaly: _activeAnomaly,
          recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
          isOffRoute: false,
          timestamp: sample.timestamp,
        ),
      );
      return;
    }

    // 3. Strictly between two stops on the current segment.
    final segment = _segments[_currentStopIndex];
    PolylineProjection? shapeProj;

    if (segment.hasReliableShape && segment.shapePoints != null) {
      shapeProj = GeoMath.projectPointOntoPolyline(
        sample.location,
        segment.shapePoints!,
        segment.cumulativeShapeDistancesMeters,
      );

      if (!_isDetourFallbackActive) {
        if (shapeProj == null ||
            shapeProj.distanceMeters > config.detourDistanceThresholdMeters) {
          _offShapeSince ??= sample.timestamp;
          if (sample.timestamp.difference(_offShapeSince!) >=
              config.detourDurationThreshold) {
            _isDetourFallbackActive = true;
            if (!_detourAcknowledgedUntilNextStop) {
              _activeAnomaly = TrackingAnomaly.detourDetected;
            }
          }
        } else {
          _offShapeSince = null;
        }
      }
    }

    // 4. Non-destructive anomaly check: sustained low speed (< 2 m/s for > 60 s).
    final effectiveSpeed = _resolveEffectiveSpeedMps(sample);
    if (effectiveSpeed < config.lowSpeedThresholdMps) {
      _lowSpeedSince ??= sample.timestamp;
      if (sample.timestamp.difference(_lowSpeedSince!) >
              config.lowSpeedStopDuration &&
          !_detourAcknowledgedUntilNextStop) {
        _activeAnomaly ??= TrackingAnomaly.lowSpeedBetweenStops;
      }
    } else {
      _lowSpeedSince = null;
      if (_activeAnomaly == TrackingAnomaly.lowSpeedBetweenStops) {
        _activeAnomaly = null;
      }
    }

    // 5. Non-destructive anomaly check: moving away from next stop.
    final distToNext = GeoMath.haversineMeters(
      sample.location,
      segment.toStop.location,
    );
    final onReliableShape = segment.hasReliableShape &&
        !_isDetourFallbackActive &&
        shapeProj != null &&
        shapeProj.distanceMeters <= config.maxShapeSnapDistanceMeters;

    if (onReliableShape &&
        (_bestShapeAlongTrackMeters == null ||
            shapeProj.alongTrackMeters >= _bestShapeAlongTrackMeters! - 5.0)) {
      _bestShapeAlongTrackMeters = math.max(
        _bestShapeAlongTrackMeters ?? 0.0,
        shapeProj.alongTrackMeters,
      );
      _consecutiveMovingAwayCount = 0;
      _bestDistanceToNextStopMeters = distToNext;
    } else {
      if (_bestDistanceToNextStopMeters == null ||
          distToNext < _bestDistanceToNextStopMeters!) {
        _bestDistanceToNextStopMeters = distToNext;
        _consecutiveMovingAwayCount = 0;
      } else if (_lastDistanceToNextStopMeters != null &&
          distToNext > _lastDistanceToNextStopMeters!) {
        _consecutiveMovingAwayCount++;
        if (_consecutiveMovingAwayCount >=
                config.movingAwayConsecutiveSamples &&
            (distToNext - _bestDistanceToNextStopMeters!) >=
                config.movingAwayMinDistanceIncreaseMeters &&
            !_detourAcknowledgedUntilNextStop) {
          _activeAnomaly = TrackingAnomaly.movingAwayFromRoute;
        }
      }
    }
    _lastDistanceToNextStopMeters = distToNext;

    // 6. Strategy pattern: primary shape estimator if eligible, else fallback.
    if (segment.hasReliableShape && !_isDetourFallbackActive) {
      final primaryProgress = primaryEstimator.estimateProgress(
        segment: segment,
        sample: sample,
      );
      if (primaryProgress != null) {
        final interpDelay = _computeInterpolatedDelay(
          segment: segment,
          progress: primaryProgress,
          timestamp: sample.timestamp,
        );
        if (interpDelay != null) {
          _lastAcceptedSample = sample;
          _emit(
            TrackerUpdate(
              delaySeconds: interpDelay,
              delaySource: primaryEstimator.delaySource,
              currentStopIndex: _currentStopIndex,
              currentStop: _stops[_currentStopIndex],
              nextStop: segment.toStop,
              isAtStop: false,
              trackerState: TrackerState.tracking,
              segmentProgress: primaryProgress,
              lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
              samplingProfile: config.trackingSampling,
              activeAnomaly: _activeAnomaly,
              recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
              isOffRoute: false,
              timestamp: sample.timestamp,
            ),
          );
          return;
        }
      }
    }

    // Fallback path (unreliable shape, temporary off-shape, or active detour).
    final fallbackProgress = fallbackEstimator.estimateProgress(
      segment: segment,
      sample: sample,
    );
    if (fallbackProgress != null) {
      final interpDelay = _computeInterpolatedDelay(
        segment: segment,
        progress: fallbackProgress,
        timestamp: sample.timestamp,
      );
      if (interpDelay != null) {
        _lastAcceptedSample = sample;
        _emit(
          TrackerUpdate(
            delaySeconds: interpDelay,
            delaySource: fallbackEstimator.delaySource,
            currentStopIndex: _currentStopIndex,
            currentStop: _stops[_currentStopIndex],
            nextStop: segment.toStop,
            isAtStop: false,
            trackerState: TrackerState.tracking,
            segmentProgress: fallbackProgress,
            lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
            samplingProfile: config.trackingSampling,
            activeAnomaly: _activeAnomaly,
            recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
            isOffRoute: _isDetourFallbackActive,
            timestamp: sample.timestamp,
          ),
        );
        return;
      }
    }

    _lastAcceptedSample = sample;
    _emit(
      TrackerUpdate(
        delaySeconds: _lastConfirmedDelaySeconds,
        delaySource: DelaySource.heldLastDelay,
        currentStopIndex: _currentStopIndex,
        currentStop: _stops[_currentStopIndex],
        nextStop: segment.toStop,
        isAtStop: false,
        trackerState: TrackerState.tracking,
        segmentProgress: null,
        lastConfirmedDelaySeconds: _lastConfirmedDelaySeconds,
        samplingProfile: config.trackingSampling,
        activeAnomaly: _activeAnomaly,
        recordedStopTimings: Map.unmodifiable(_recordedStopTimings),
        isOffRoute: _isDetourFallbackActive,
        timestamp: sample.timestamp,
      ),
    );
  }

  RecordedStopTiming _recordStopArrival(
    int index,
    DateTime arrivalTime,
    DateTime departureTime,
  ) {
    final stop = _stops[index];
    final timing = RecordedStopTiming(
      stopId: stop.stopId,
      stopIndex: index,
      actualArrivalTime: arrivalTime,
      actualDepartureTime: departureTime,
      arrivalDelaySeconds: _calculateDelaySeconds(
        now: arrivalTime,
        scheduled: stop.arrivalTime,
      ),
      departureDelaySeconds: _calculateDelaySeconds(
        now: departureTime,
        scheduled: stop.departureTime,
      ),
    );
    _recordedStopTimings[index] = timing;
    return timing;
  }

  RecordedStopTiming _updateStopDeparture(int index, DateTime departureTime) {
    final stop = _stops[index];
    final existing = _recordedStopTimings[index];
    final arrivalTime = existing?.actualArrivalTime ?? departureTime;
    final timing = RecordedStopTiming(
      stopId: stop.stopId,
      stopIndex: index,
      actualArrivalTime: arrivalTime,
      actualDepartureTime: departureTime,
      arrivalDelaySeconds: existing?.arrivalDelaySeconds ??
          _calculateDelaySeconds(
            now: arrivalTime,
            scheduled: stop.arrivalTime,
          ),
      departureDelaySeconds: _calculateDelaySeconds(
        now: departureTime,
        scheduled: stop.departureTime,
      ),
    );
    _recordedStopTimings[index] = timing;
    return timing;
  }

  int? _findClosestStopInGeofence({
    required LatLng location,
    required int startIndex,
    int? minSequence,
  }) {
    int? bestIndex;
    var bestDistance = double.infinity;

    for (var i = startIndex; i < _stops.length; i++) {
      if (minSequence != null && _stops[i].stopSequence < minSequence) {
        continue;
      }
      final dist = GeoMath.haversineMeters(location, _stops[i].location);
      if (dist <= config.stopGeofenceRadiusMeters && dist < bestDistance) {
        bestDistance = dist;
        bestIndex = i;
      }
    }

    return bestIndex;
  }

  double _resolveEffectiveSpeedMps(GpsSample sample) {
    final explicitSpeed = sample.speedMps;
    if (explicitSpeed != null && explicitSpeed >= 0.0) {
      return explicitSpeed;
    }

    final prev = _lastAcceptedSample;
    if (prev == null) return 0.0;

    final dtSeconds =
        sample.timestamp.difference(prev.timestamp).inMilliseconds / 1000.0;
    if (dtSeconds <= 0.0) return 0.0;

    final dist = GeoMath.haversineMeters(prev.location, sample.location);
    return dist / dtSeconds;
  }

  int _calculateDelaySeconds({
    required DateTime now,
    required DateTime scheduled,
  }) {
    return (now.difference(scheduled).inMilliseconds / 1000.0).round();
  }

  int? _computeInterpolatedDelay({
    required TripSegment segment,
    required double progress,
    required DateTime timestamp,
  }) {
    final scheduledStart = segment.fromStop.departureTime;
    final scheduledEnd = segment.toStop.arrivalTime;
    final totalMs = scheduledEnd.difference(scheduledStart).inMilliseconds;
    if (totalMs < 0) return null;

    final expectedTime = scheduledStart.add(
      Duration(milliseconds: (totalMs * progress).round()),
    );
    return _calculateDelaySeconds(now: timestamp, scheduled: expectedTime);
  }

  TripStop? _currentStopOrNull() {
    if (_currentStopIndex < 0 || _currentStopIndex >= _stops.length) {
      return null;
    }
    return _stops[_currentStopIndex];
  }

  TripStop? _nextStopAfter(int index) {
    final next = index + 1;
    return next < _stops.length ? _stops[next] : null;
  }

  void _resetWaitingState() {
    _pendingBoardingStopIndex = null;
    _pendingBoardingFirstInCircleTime = null;
    _pendingBoardingLastInCircleTime = null;
    _boardingOriginDistToNextStopMeters = null;
    _consecutiveBoardingSpeedSamples = 0;
  }

  void _resetBetweenStopState() {
    _isDetourFallbackActive = false;
    _offShapeSince = null;
    _lowSpeedSince = null;
    _bestShapeAlongTrackMeters = null;
    _bestDistanceToNextStopMeters = null;
    _lastDistanceToNextStopMeters = null;
    _consecutiveMovingAwayCount = 0;
  }

  void _emit(TrackerUpdate update) {
    _currentUpdate = update;
    if (!_controller.isClosed) {
      _controller.add(update);
    }
  }

  /// Cancels any active GPS stream subscription and closes the update stream.
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    await _gpsSubscription?.cancel();
    _gpsSubscription = null;
    await _controller.close();
  }
}
