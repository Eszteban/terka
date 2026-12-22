import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:terka/services/live_trip_tracker/live_trip_tracker.dart';

const _origin = LatLng(47.4979, 19.0402); // Budapest reference point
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

List<LatLng> _straightShapeEast({
  required LatLng start,
  required double totalMeters,
  double stepMeters = 200.0,
}) {
  final points = <LatLng>[];
  var dist = 0.0;
  while (dist < totalMeters) {
    points.add(_offsetMeters(start, eastMeters: dist));
    dist += stepMeters;
  }
  points.add(_offsetMeters(start, eastMeters: totalMeters));
  return points;
}

TripStop _stop({
  required String id,
  required int seq,
  required LatLng location,
  required DateTime arrival,
  DateTime? departure,
}) {
  return TripStop(
    stopId: id,
    stopSequence: seq,
    lat: location.latitude,
    lon: location.longitude,
    arrivalTime: arrival,
    departureTime: departure ?? arrival,
    name: 'Stop $id',
  );
}

/// Sends two consecutive accurate samples at [location] with `speedMps >= 2.5`
/// to confirm boarding under the tightened WAITING_FOR_BOARDING -> TRACKING rule.
void _boardAtStop(
  LiveTripTracker tracker, {
  required LatLng location,
  required DateTime timestamp,
  double speedMps = 5.0,
  double accuracyMeters = 5.0,
}) {
  tracker.processGpsSample(GpsSample(
    lat: location.latitude,
    lon: location.longitude,
    accuracyMeters: accuracyMeters,
    timestamp: timestamp.subtract(const Duration(seconds: 2)),
    speedMps: speedMps,
  ));
  tracker.processGpsSample(GpsSample(
    lat: location.latitude,
    lon: location.longitude,
    accuracyMeters: accuracyMeters,
    timestamp: timestamp,
    speedMps: speedMps,
  ));
}

void main() {
  final t0 = DateTime.utc(2026, 12, 22, 10, 0, 0);

  group('WAITING_FOR_BOARDING -> TRACKING strict boarding trigger', () {
    final s0Loc = _origin;
    final s1Loc = _offsetMeters(_origin, eastMeters: 600);
    final stops = [
      _stop(id: 'S0', seq: 10, location: s0Loc, arrival: t0, departure: t0),
      _stop(
        id: 'S1',
        seq: 20,
        location: s1Loc,
        arrival: t0.add(const Duration(minutes: 3)),
        departure: t0.add(const Duration(minutes: 3)),
      ),
    ];

    test(
      'waiting at stop with low speed, single spike, or noisy fix stays WAITING_FOR_BOARDING until 2 consecutive accurate >= 2.5 m/s samples',
      () async {
        final tracker = LiveTripTracker(stops: stops);
        tracker.start();
        expect(tracker.state, TrackerState.waitingForBoarding);

        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 8.0,
          timestamp: t0,
          speedMps: 0.0,
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 8.0,
          timestamp: t0.add(const Duration(seconds: 5)),
          speedMps: 1.2,
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        // Single speed spike (3.0 m/s) followed by drop (1.5 m/s).
        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 8.0,
          timestamp: t0.add(const Duration(seconds: 10)),
          speedMps: 3.0,
        ));
        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 8.0,
          timestamp: t0.add(const Duration(seconds: 15)),
          speedMps: 1.5,
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        // High speed with bad accuracy (> 30m) must be ignored.
        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 45.0,
          timestamp: t0.add(const Duration(seconds: 20)),
          speedMps: 5.0,
        ));
        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 45.0,
          timestamp: t0.add(const Duration(seconds: 24)),
          speedMps: 5.0,
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 10.0,
          timestamp: t0.add(const Duration(seconds: 28)),
          speedMps: 2.5,
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 10.0,
          timestamp: t0.add(const Duration(seconds: 32)),
          speedMps: 3.0,
        ));
        expect(tracker.state, TrackerState.tracking);
        expect(tracker.currentUpdate.currentStopIndex, 0);
        expect(tracker.currentUpdate.isAtStop, isTrue);
        expect(tracker.currentUpdate.currentStop?.stopId, 'S0');
        expect(tracker.currentUpdate.nextStop?.stopId, 'S1');
        expect(tracker.currentUpdate.delaySource, DelaySource.stopGeofence);
        // Arrival anchored to first sample inside stop 0 circle (t0).
        expect(tracker.recordedStopTimings[0]?.actualArrivalTime, t0);
        expect(
          tracker.recordedStopTimings[0]?.actualDepartureTime,
          t0.add(const Duration(seconds: 32)),
        );

        await tracker.dispose();
      },
    );

    test(
      'exiting origin stop 40m circle while approaching next stop triggers TRACKING even without speedMps',
      () async {
        final tracker = LiveTripTracker(stops: stops);
        tracker.start();

        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 10.0,
          timestamp: t0,
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        final away = _offsetMeters(s0Loc, eastMeters: -60);
        tracker.processGpsSample(GpsSample(
          lat: away.latitude,
          lon: away.longitude,
          accuracyMeters: 10.0,
          timestamp: t0.add(const Duration(seconds: 10)),
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 10.0,
          timestamp: t0.add(const Duration(seconds: 20)),
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        final departed = _offsetMeters(s0Loc, eastMeters: 60);
        tracker.processGpsSample(GpsSample(
          lat: departed.latitude,
          lon: departed.longitude,
          accuracyMeters: 10.0,
          timestamp: t0.add(const Duration(seconds: 30)),
        ));
        expect(tracker.state, TrackerState.tracking);
        expect(tracker.currentUpdate.currentStopIndex, 0);
        expect(tracker.currentUpdate.isAtStop, isFalse);
        expect(tracker.currentUpdate.nextStop?.stopId, 'S1');
        expect(tracker.currentUpdate.lastConfirmedDelaySeconds, 20);
        expect(tracker.recordedStopTimings[0]?.actualArrivalTime, t0);
        expect(
          tracker.recordedStopTimings[0]?.actualDepartureTime,
          t0.add(const Duration(seconds: 20)),
        );

        await tracker.dispose();
      },
    );
  });

  group('Stop geofence, timings, overlapping selection & sequence protection',
      () {
    test(
      'records first sample in circle as arrival and last sample as departure',
      () async {
        final s0Loc = _origin;
        final s1Loc = _offsetMeters(_origin, eastMeters: 600);
        final stops = [
          _stop(id: 'S0', seq: 10, location: s0Loc, arrival: t0, departure: t0),
          _stop(
            id: 'S1',
            seq: 20,
            location: s1Loc,
            arrival: t0.add(const Duration(seconds: 180)),
            departure: t0.add(const Duration(seconds: 200)),
          ),
        ];

        final tracker = LiveTripTracker(stops: stops);
        tracker.start();
        _boardAtStop(tracker, location: s0Loc, timestamp: t0, speedMps: 5.0);

        // Arrive at S1 15s late.
        final s1Arr = t0.add(const Duration(seconds: 195));
        tracker.processGpsSample(GpsSample(
          lat: s1Loc.latitude,
          lon: s1Loc.longitude,
          accuracyMeters: 5.0,
          timestamp: s1Arr,
          speedMps: 0.0,
        ));
        expect(tracker.currentUpdate.isAtStop, isTrue);
        expect(tracker.currentUpdate.currentStop?.stopId, 'S1');
        expect(tracker.currentUpdate.recordedStopTimings[1]?.actualArrivalTime, s1Arr);
        expect(tracker.currentUpdate.recordedStopTimings[1]?.arrivalDelaySeconds, 15);
        expect(tracker.currentUpdate.delaySeconds, 15);

        // Dwell at S1 until 245s (+45s departure delay).
        final s1Dep = t0.add(const Duration(seconds: 245));
        tracker.processGpsSample(GpsSample(
          lat: s1Loc.latitude,
          lon: s1Loc.longitude,
          accuracyMeters: 5.0,
          timestamp: s1Dep,
          speedMps: 0.0,
        ));
        expect(tracker.currentUpdate.isAtStop, isTrue);
        expect(tracker.currentUpdate.recordedStopTimings[1]?.actualArrivalTime, s1Arr);
        expect(tracker.currentUpdate.recordedStopTimings[1]?.arrivalDelaySeconds, 15);
        expect(tracker.currentUpdate.recordedStopTimings[1]?.actualDepartureTime, s1Dep);
        expect(tracker.currentUpdate.recordedStopTimings[1]?.departureDelaySeconds, 45);
        expect(tracker.currentUpdate.delaySeconds, 45);

        // Leave S1 circle.
        final leftS1 = _offsetMeters(s1Loc, eastMeters: 80);
        tracker.processGpsSample(GpsSample(
          lat: leftS1.latitude,
          lon: leftS1.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 260)),
          speedMps: 6.0,
        ));
        expect(tracker.currentUpdate.isAtStop, isFalse);

        await tracker.dispose();
      },
    );

    test(
      'transitions IDLE -> WAITING_FOR_BOARDING -> TRACKING, enforces seq >= current and drops accuracy > 30m',
      () async {
        final s0Loc = _origin;
        final s1Loc = _offsetMeters(_origin, eastMeters: 600);
        final s2Loc = _offsetMeters(_origin, eastMeters: 1200);

        final stops = [
          _stop(id: 'S0', seq: 10, location: s0Loc, arrival: t0, departure: t0),
          _stop(
            id: 'S1',
            seq: 20,
            location: s1Loc,
            arrival: t0.add(const Duration(minutes: 3)),
            departure: t0.add(const Duration(minutes: 3)),
          ),
          _stop(
            id: 'S2',
            seq: 30,
            location: s2Loc,
            arrival: t0.add(const Duration(minutes: 6)),
            departure: t0.add(const Duration(minutes: 6)),
          ),
        ];

        final tracker = LiveTripTracker(stops: stops);
        final emitted = <TrackerUpdate>[];
        final sub = tracker.updates.listen(emitted.add);

        expect(tracker.state, TrackerState.idle);

        tracker.start();
        expect(tracker.state, TrackerState.waitingForBoarding);
        expect(tracker.currentSamplingProfile!.minInterval.inSeconds,
            inInclusiveRange(10, 15));
        expect(tracker.currentSamplingProfile!.minDistanceMeters, 20.0);

        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 45.0,
          timestamp: t0.add(const Duration(seconds: 30)),
          speedMps: 5.0,
        ));
        expect(tracker.state, TrackerState.waitingForBoarding);

        final s0Entry = _offsetMeters(s0Loc, eastMeters: 20);
        _boardAtStop(
          tracker,
          location: s0Entry,
          timestamp: t0.add(const Duration(seconds: 30)),
          speedMps: 5.0,
          accuracyMeters: 10.0,
        );
        expect(tracker.state, TrackerState.tracking);
        expect(tracker.currentUpdate.currentStopIndex, 0);
        expect(tracker.currentUpdate.nextStop?.stopId, 'S1');
        expect(tracker.currentUpdate.delaySource, DelaySource.stopGeofence);
        expect(tracker.currentUpdate.delaySeconds, 30);
        expect(tracker.currentSamplingProfile!.minInterval.inSeconds,
            inInclusiveRange(3, 5));
        expect(tracker.currentSamplingProfile!.minDistanceMeters, 15.0);

        tracker.processGpsSample(GpsSample(
          lat: s1Loc.latitude,
          lon: s1Loc.longitude,
          accuracyMeters: 12.0,
          timestamp: t0.add(const Duration(seconds: 225)),
          speedMps: 6.0,
        ));
        expect(tracker.currentUpdate.currentStopIndex, 1);
        expect(tracker.currentUpdate.delaySeconds, 45);

        // Sequence protection: sample back at stop 0 must NOT regress.
        tracker.processGpsSample(GpsSample(
          lat: s0Loc.latitude,
          lon: s0Loc.longitude,
          accuracyMeters: 8.0,
          timestamp: t0.add(const Duration(seconds: 230)),
          speedMps: 8.0,
        ));
        expect(tracker.currentUpdate.currentStopIndex, 1);
        expect(tracker.currentUpdate.lastConfirmedDelaySeconds, 45);

        // Inaccurate sample at stop 2 must be discarded.
        tracker.processGpsSample(GpsSample(
          lat: s2Loc.latitude,
          lon: s2Loc.longitude,
          accuracyMeters: 31.0,
          timestamp: t0.add(const Duration(seconds: 400)),
          speedMps: 5.0,
        ));
        expect(tracker.currentUpdate.currentStopIndex, 1);

        await Future<void>.delayed(Duration.zero);
        expect(emitted.length, greaterThanOrEqualTo(4));
        await sub.cancel();
        await tracker.dispose();
      },
    );

    test(
      'picks closest stop (min distance) when multiple valid stop geofences overlap',
      () async {
        final s0Loc = _origin;
        final s1Loc = _offsetMeters(_origin, eastMeters: 50);
        final s2Loc = _offsetMeters(_origin, eastMeters: 80);

        final stops = [
          _stop(id: 'S0', seq: 10, location: s0Loc, arrival: t0),
          _stop(
            id: 'S1',
            seq: 20,
            location: s1Loc,
            arrival: t0.add(const Duration(seconds: 60)),
          ),
          _stop(
            id: 'S2',
            seq: 30,
            location: s2Loc,
            arrival: t0.add(const Duration(seconds: 120)),
          ),
        ];

        final tracker = LiveTripTracker(stops: stops);
        tracker.start();
        _boardAtStop(tracker, location: s0Loc, timestamp: t0, speedMps: 4.0);
        expect(tracker.currentUpdate.currentStopIndex, 0);

        final at15 = _offsetMeters(_origin, eastMeters: 15);
        tracker.processGpsSample(GpsSample(
          lat: at15.latitude,
          lon: at15.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 10)),
          speedMps: 4.0,
        ));
        expect(tracker.currentUpdate.currentStopIndex, 0);

        final at35 = _offsetMeters(_origin, eastMeters: 35);
        tracker.processGpsSample(GpsSample(
          lat: at35.latitude,
          lon: at35.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 20)),
          speedMps: 4.0,
        ));
        expect(tracker.currentUpdate.currentStopIndex, 1);

        final at72 = _offsetMeters(_origin, eastMeters: 72);
        tracker.processGpsSample(GpsSample(
          lat: at72.latitude,
          lon: at72.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 30)),
          speedMps: 4.0,
        ));
        expect(tracker.currentUpdate.currentStopIndex, 2);

        final at55 = _offsetMeters(_origin, eastMeters: 55);
        tracker.processGpsSample(GpsSample(
          lat: at55.latitude,
          lon: at55.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 35)),
          speedMps: 4.0,
        ));
        expect(tracker.currentUpdate.currentStopIndex, 2);

        await tracker.dispose();
      },
    );

    test('sorts stops by stopSequence even when input list is unsorted', () {
      final s0 = _stop(id: 'A', seq: 1, location: _origin, arrival: t0);
      final s1 = _stop(
        id: 'B',
        seq: 2,
        location: _offsetMeters(_origin, eastMeters: 300),
        arrival: t0.add(const Duration(minutes: 2)),
      );
      final tracker = LiveTripTracker(stops: [s1, s0]);
      expect(tracker.stops.map((s) => s.stopId).toList(), ['A', 'B']);
      tracker.dispose();
    });
  });

  group('ShapeSegmentValidator', () {
    const validator = ShapeSegmentValidator();
    final s0 = _stop(id: 'S0', seq: 1, location: _origin, arrival: t0);
    final s1 = _stop(
      id: 'S1',
      seq: 2,
      location: _offsetMeters(_origin, eastMeters: 1000),
      arrival: t0.add(const Duration(minutes: 5)),
    );

    test('marks a well-aligned, dense, valid-ratio shape as reliable', () {
      final shape = _straightShapeEast(
        start: _origin,
        totalMeters: 1000,
        stepMeters: 200,
      );
      final segment = validator.buildSegment(
        index: 0,
        fromStop: s0,
        toStop: s1,
        shapePoints: shape,
      );
      expect(segment.hasReliableShape, isTrue);
    });

    test('rejects null or single-point shapes', () {
      expect(
        validator
            .buildSegment(
              index: 0,
              fromStop: s0,
              toStop: s1,
              shapePoints: null,
            )
            .hasReliableShape,
        isFalse,
      );
      expect(
        validator
            .buildSegment(
              index: 0,
              fromStop: s0,
              toStop: s1,
              shapePoints: [_origin],
            )
            .hasReliableShape,
        isFalse,
      );
    });

    test('rejects shape when a stop is more than 30m away from the polyline', () {
      final shiftedShape = _straightShapeEast(
        start: _offsetMeters(_origin, northMeters: 50),
        totalMeters: 1000,
        stepMeters: 200,
      );
      final result = validator.validate(
        fromStop: s0,
        toStop: s1,
        shapePoints: shiftedShape,
      );
      expect(result.isReliable, isFalse);
      expect(result.startStopDistanceMeters, greaterThan(30.0));
    });

    test('rejects shape when path/straight-line ratio exceeds 2.2', () {
      final detourShape = [
        _origin,
        _offsetMeters(_origin, northMeters: 450),
        _offsetMeters(_origin, northMeters: 900),
        _offsetMeters(_origin, northMeters: 900, eastMeters: 350),
        _offsetMeters(_origin, northMeters: 900, eastMeters: 700),
        _offsetMeters(_origin, northMeters: 900, eastMeters: 1000),
        _offsetMeters(_origin, northMeters: 450, eastMeters: 1000),
        _offsetMeters(_origin, eastMeters: 1000),
      ];
      final result = validator.validate(
        fromStop: s0,
        toStop: s1,
        shapePoints: detourShape,
      );
      expect(result.isReliable, isFalse);
      expect(result.lengthRatio, greaterThan(2.2));
    });

    test('rejects incomplete/truncated shape with ratio < 1.0', () {
      final shortShape = _straightShapeEast(
        start: _offsetMeters(_origin, eastMeters: 20),
        totalMeters: 960,
        stepMeters: 200,
      );
      final result = validator.validate(
        fromStop: s0,
        toStop: s1,
        shapePoints: shortShape,
      );
      expect(result.isReliable, isFalse);
      expect(result.lengthRatio, lessThan(1.0));
    });

    test('rejects shape with consecutive point gap > 500m', () {
      final gappedShape = [
        _origin,
        _offsetMeters(_origin, eastMeters: 150),
        _offsetMeters(_origin, eastMeters: 800),
        _offsetMeters(_origin, eastMeters: 1000),
      ];
      final result = validator.validate(
        fromStop: s0,
        toStop: s1,
        shapePoints: gappedShape,
      );
      expect(result.isReliable, isFalse);
      expect(result.maxPointGapMeters, greaterThan(500.0));
    });
  });

  group('Progress interpolation & fallback estimators', () {
    final s0 = _stop(id: 'S0', seq: 1, location: _origin, arrival: t0, departure: t0);
    final s1 = _stop(
      id: 'S1',
      seq: 2,
      location: _offsetMeters(_origin, eastMeters: 1000),
      arrival: t0.add(const Duration(seconds: 300)),
      departure: t0.add(const Duration(seconds: 300)),
    );
    final goodShape = _straightShapeEast(
      start: _origin,
      totalMeters: 1000,
      stepMeters: 200,
    );

    test('interpolates accurately along a reliable shape within 40m', () async {
      final tracker = LiveTripTracker(
        stops: [s0, s1],
        segmentShapes: [goodShape],
      );
      tracker.start();
      _boardAtStop(tracker, location: _origin, timestamp: t0, speedMps: 5.0);

      final p25 = _offsetMeters(_origin, eastMeters: 250, northMeters: 15);
      tracker.processGpsSample(GpsSample(
        lat: p25.latitude,
        lon: p25.longitude,
        accuracyMeters: 8.0,
        timestamp: t0.add(const Duration(seconds: 95)),
        speedMps: 6.0,
      ));
      expect(tracker.currentUpdate.delaySource, DelaySource.shapeInterpolated);
      expect(tracker.currentUpdate.isAtStop, isFalse);
      expect(tracker.currentUpdate.segmentProgress, closeTo(0.25, 0.01));
      expect(tracker.currentUpdate.delaySeconds, 20);

      final p75 = _offsetMeters(_origin, eastMeters: 750, northMeters: -10);
      tracker.processGpsSample(GpsSample(
        lat: p75.latitude,
        lon: p75.longitude,
        accuracyMeters: 8.0,
        timestamp: t0.add(const Duration(seconds: 255)),
        speedMps: 6.0,
      ));
      expect(tracker.currentUpdate.delaySource, DelaySource.shapeInterpolated);
      expect(tracker.currentUpdate.segmentProgress, closeTo(0.75, 0.01));
      expect(tracker.currentUpdate.delaySeconds, 30);

      await tracker.dispose();
    });

    test('uses HoldLastDelayEstimator by default when shape is unreliable',
        () async {
      final tracker = LiveTripTracker(
        stops: [s0, s1],
        segmentShapes: [null],
      );
      tracker.start();
      _boardAtStop(
        tracker,
        location: _origin,
        timestamp: t0.add(const Duration(seconds: 40)),
        speedMps: 5.0,
      );

      final mid = _offsetMeters(_origin, eastMeters: 500);
      tracker.processGpsSample(GpsSample(
        lat: mid.latitude,
        lon: mid.longitude,
        accuracyMeters: 8.0,
        timestamp: t0.add(const Duration(seconds: 210)),
        speedMps: 6.0,
      ));
      expect(tracker.currentUpdate.delaySource, DelaySource.heldLastDelay);
      expect(tracker.currentUpdate.delaySeconds, 40);

      await tracker.dispose();
    });

    test('uses StraightLineEstimator when configured as fallback', () async {
      final tracker = LiveTripTracker(
        stops: [s0, s1],
        segmentShapes: [null],
        fallbackEstimator: const StraightLineEstimator(),
      );
      tracker.start();
      _boardAtStop(tracker, location: _origin, timestamp: t0, speedMps: 5.0);

      final mid = _offsetMeters(_origin, eastMeters: 500, northMeters: 20);
      tracker.processGpsSample(GpsSample(
        lat: mid.latitude,
        lon: mid.longitude,
        accuracyMeters: 8.0,
        timestamp: t0.add(const Duration(seconds: 165)),
        speedMps: 6.0,
      ));
      expect(
          tracker.currentUpdate.delaySource, DelaySource.straightLineFallback);
      expect(tracker.currentUpdate.segmentProgress, closeTo(0.50, 0.01));
      expect(tracker.currentUpdate.delaySeconds, 15);

      await tracker.dispose();
    });
  });

  group('Runtime detour detection, anomaly warnings & continue confirmation',
      () {
    final s0 = _stop(id: 'S0', seq: 1, location: _origin, arrival: t0, departure: t0);
    final s1Loc = _offsetMeters(_origin, eastMeters: 1000);
    final s1 = _stop(
      id: 'S1',
      seq: 2,
      location: s1Loc,
      arrival: t0.add(const Duration(seconds: 300)),
      departure: t0.add(const Duration(seconds: 300)),
    );
    final s2Loc = _offsetMeters(_origin, eastMeters: 2000);
    final s2 = _stop(
      id: 'S2',
      seq: 3,
      location: s2Loc,
      arrival: t0.add(const Duration(seconds: 600)),
      departure: t0.add(const Duration(seconds: 600)),
    );
    final shape0 = _straightShapeEast(start: _origin, totalMeters: 1000);
    final shape1 = _straightShapeEast(start: s1Loc, totalMeters: 1000);

    test(
      'brief excursion recovers; sustained > 50m detour raises detourDetected anomaly and latches fallback until a forward stop geofence',
      () async {
        final tracker = LiveTripTracker(
          stops: [s0, s1, s2],
          segmentShapes: [shape0, shape1],
        );
        tracker.start();
        _boardAtStop(
          tracker,
          location: _origin,
          timestamp: t0.add(const Duration(seconds: 10)),
          speedMps: 5.0,
        );

        final onShape1 = _offsetMeters(_origin, eastMeters: 100);
        tracker.processGpsSample(GpsSample(
          lat: onShape1.latitude,
          lon: onShape1.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 30)),
          speedMps: 6.0,
        ));
        expect(tracker.currentUpdate.delaySource, DelaySource.shapeInterpolated);
        expect(tracker.currentUpdate.activeAnomaly, isNull);

        // Brief excursion (< 15s) -> does not latch.
        final off1 = _offsetMeters(_origin, eastMeters: 200, northMeters: 80);
        tracker.processGpsSample(GpsSample(
          lat: off1.latitude,
          lon: off1.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 40)),
          speedMps: 6.0,
        ));
        final off2 = _offsetMeters(_origin, eastMeters: 250, northMeters: 80);
        tracker.processGpsSample(GpsSample(
          lat: off2.latitude,
          lon: off2.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 50)),
          speedMps: 6.0,
        ));
        expect(tracker.currentUpdate.isOffRoute, isFalse);

        final recovered = _offsetMeters(_origin, eastMeters: 300, northMeters: 5);
        tracker.processGpsSample(GpsSample(
          lat: recovered.latitude,
          lon: recovered.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 55)),
          speedMps: 6.0,
        ));
        expect(tracker.currentUpdate.delaySource, DelaySource.shapeInterpolated);

        // Sustained detour (>= 15s) -> raises anomaly & stays tracking.
        final det1 = _offsetMeters(_origin, eastMeters: 400, northMeters: 85);
        tracker.processGpsSample(GpsSample(
          lat: det1.latitude,
          lon: det1.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 100)),
          speedMps: 6.0,
        ));
        final det2 = _offsetMeters(_origin, eastMeters: 500, northMeters: 90);
        tracker.processGpsSample(GpsSample(
          lat: det2.latitude,
          lon: det2.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 120)),
          speedMps: 6.0,
        ));
        expect(tracker.state, TrackerState.tracking);
        expect(tracker.currentUpdate.isOffRoute, isTrue);
        expect(tracker.currentUpdate.delaySource, DelaySource.heldLastDelay);
        expect(tracker.currentUpdate.activeAnomaly, TrackingAnomaly.detourDetected);

        // User taps "Még kövess (terelés)" -> clears anomaly, stays in fallback,
        // and skips bypassed S1 cleanly when arriving at S2.
        tracker.confirmContinueTracking(isDetour: true);
        expect(tracker.state, TrackerState.tracking);
        expect(tracker.currentUpdate.activeAnomaly, isNull);
        expect(tracker.currentUpdate.isOffRoute, isTrue);

        // Reaches S2 directly (S1 skipped on detour).
        tracker.processGpsSample(GpsSample(
          lat: s2Loc.latitude,
          lon: s2Loc.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 620)),
          speedMps: 4.0,
        ));
        expect(tracker.currentUpdate.currentStopIndex, 2);
        expect(tracker.currentUpdate.currentStop?.stopId, 'S2');
        expect(tracker.currentUpdate.isOffRoute, isFalse);
        expect(tracker.currentUpdate.activeAnomaly, isNull);
        expect(tracker.currentUpdate.delaySeconds, 20);

        await tracker.dispose();
      },
    );

    test(
      'low speed between stops > 60s and checkInactivity raise anomaly WITHOUT stopping tracking',
      () async {
        final tracker = LiveTripTracker(stops: [s0, s1]);
        tracker.start();
        _boardAtStop(tracker, location: _origin, timestamp: t0, speedMps: 4.0);

        final mid = _offsetMeters(_origin, eastMeters: 300);
        tracker.processGpsSample(GpsSample(
          lat: mid.latitude,
          lon: mid.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 60)),
          speedMps: 0.5,
        ));
        tracker.processGpsSample(GpsSample(
          lat: mid.latitude,
          lon: mid.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 120)),
          speedMps: 0.5,
        ));
        expect(tracker.currentUpdate.activeAnomaly, isNull);

        tracker.processGpsSample(GpsSample(
          lat: mid.latitude,
          lon: mid.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 125)),
          speedMps: 0.5,
        ));
        expect(tracker.state, TrackerState.tracking);
        expect(
          tracker.currentUpdate.activeAnomaly,
          TrackingAnomaly.lowSpeedBetweenStops,
        );

        // User confirms continue -> clears anomaly.
        tracker.confirmContinueTracking(isDetour: true);
        expect(tracker.currentUpdate.activeAnomaly, isNull);

        // Reset and test timer-driven checkInactivity when GPS stops arriving.
        tracker.start();
        _boardAtStop(tracker, location: _origin, timestamp: t0, speedMps: 4.0);
        tracker.processGpsSample(GpsSample(
          lat: mid.latitude,
          lon: mid.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 30)),
          speedMps: 8.0,
        ));
        tracker.checkInactivity(t0.add(const Duration(seconds: 95)));
        expect(tracker.state, TrackerState.tracking);
        expect(
          tracker.currentUpdate.activeAnomaly,
          TrackingAnomaly.lowSpeedBetweenStops,
        );

        await tracker.dispose();
      },
    );

    test(
      'moving away from next stop raises movingAwayFromRoute anomaly WITHOUT stopping tracking',
      () async {
        final tracker = LiveTripTracker(stops: [s0, s1]);
        tracker.start();
        _boardAtStop(tracker, location: _origin, timestamp: t0, speedMps: 5.0);

        final approach = _offsetMeters(_origin, eastMeters: 400);
        tracker.processGpsSample(GpsSample(
          lat: approach.latitude,
          lon: approach.longitude,
          accuracyMeters: 5.0,
          timestamp: t0.add(const Duration(seconds: 40)),
          speedMps: 5.0,
        ));

        for (final pair in [(360.0, 50), (320.0, 60), (280.0, 70)]) {
          final p = _offsetMeters(_origin, eastMeters: pair.$1);
          tracker.processGpsSample(GpsSample(
            lat: p.latitude,
            lon: p.longitude,
            accuracyMeters: 5.0,
            timestamp: t0.add(Duration(seconds: pair.$2)),
            speedMps: 4.0,
          ));
        }

        expect(tracker.state, TrackerState.tracking);
        expect(
          tracker.currentUpdate.activeAnomaly,
          TrackingAnomaly.movingAwayFromRoute,
        );

        await tracker.dispose();
      },
    );

    test('does NOT raise lowSpeed anomaly while dwelling inside a stop geofence',
        () async {
      final tracker = LiveTripTracker(stops: [s0, s1]);
      tracker.start();
      _boardAtStop(tracker, location: _origin, timestamp: t0, speedMps: 4.0);

      tracker.processGpsSample(GpsSample(
        lat: _origin.latitude,
        lon: _origin.longitude,
        accuracyMeters: 5.0,
        timestamp: t0.add(const Duration(seconds: 90)),
        speedMps: 0.0,
      ));
      tracker.checkInactivity(t0.add(const Duration(seconds: 180)));
      expect(tracker.state, TrackerState.tracking);
      expect(tracker.currentUpdate.isAtStop, isTrue);
      expect(tracker.currentUpdate.activeAnomaly, isNull);

      await tracker.dispose();
    });
  });
}
