import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:terka/models/stop_point.dart';
import 'package:terka/models/trip_stop_time.dart';
import 'package:terka/services/live_trip_tracker/adapters/terka_trip_tracker_adapter.dart';
import 'package:terka/services/live_trip_tracker/live_trip_tracker.dart';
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

String _encodePolyline(List<LatLng> points) {
  final buf = StringBuffer();
  var prevLat = 0;
  var prevLon = 0;

  void encodeValue(int value) {
    var v = value < 0 ? ~(value << 1) : (value << 1);
    while (v >= 0x20) {
      buf.writeCharCode((0x20 | (v & 0x1f)) + 63);
      v >>= 5;
    }
    buf.writeCharCode(v + 63);
  }

  for (final p in points) {
    final lat = (p.latitude * 1e5).round();
    final lon = (p.longitude * 1e5).round();
    encodeValue(lat - prevLat);
    encodeValue(lon - prevLon);
    prevLat = lat;
    prevLon = lon;
  }
  return buf.toString();
}

void main() {
  group('TerkaTripTrackerAdapter timezone & GTFS post-midnight conversion', () {
    test('converts CET (winter) and CEST (summer) secondsOfDay accurately to UTC',
        () {
      // 2026-01-15 (CET = UTC+1): 10:00:00 -> 09:00:00Z
      final winter = TerkaTripTrackerAdapter.resolveScheduleTime(
        rawValue: 10 * 3600,
        serviceDay: '2026-01-15',
      );
      expect(winter, DateTime.utc(2026, 1, 15, 9, 0, 0));

      // 2026-07-15 (CEST = UTC+2): 10:00:00 -> 08:00:00Z
      final summer = TerkaTripTrackerAdapter.resolveScheduleTime(
        rawValue: 10 * 3600,
        serviceDay: '2026-07-15',
      );
      expect(summer, DateTime.utc(2026, 7, 15, 8, 0, 0));
    });

    test('handles post-midnight GTFS times (25:10:00 / 90600s) and year rollover',
        () {
      // 2026-07-15 + 90600s (25:10:00) -> 2026-07-16 01:10 CEST -> 2026-07-15 23:10Z
      final summerSeconds = TerkaTripTrackerAdapter.resolveScheduleTime(
        rawValue: 90600,
        serviceDay: '2026-07-15',
      );
      expect(summerSeconds, DateTime.utc(2026, 7, 15, 23, 10, 0));

      // Same time as GTFS string
      final summerString = TerkaTripTrackerAdapter.resolveScheduleTime(
        rawValue: '25:10:00',
        serviceDay: '2026-07-15',
      );
      expect(summerString, DateTime.utc(2026, 7, 15, 23, 10, 0));

      // New Year's Eve rollover (CET = UTC+1): 2026-12-31 + 25:10:00 -> 2027-01-01 01:10 CET -> 2027-01-01 00:10Z
      final nye = TerkaTripTrackerAdapter.resolveScheduleTime(
        rawValue: '25:10:00',
        serviceDay: '2026-12-31',
      );
      expect(nye, DateTime.utc(2027, 1, 1, 0, 10, 0));
    });
  });

  group('TerkaTripTrackerAdapter trip conversion & polyline splitting', () {
    LatLng round5(LatLng p) => LatLng(
          (p.latitude * 1e5).round() / 1e5,
          (p.longitude * 1e5).round() / 1e5,
        );

    final s0Loc = round5(_origin);
    final s1Loc = round5(_offsetMeters(_origin, eastMeters: 600));
    final s2Loc = round5(_offsetMeters(_origin, eastMeters: 1200));

    final fullShape = [
      for (var d = 0.0; d <= 1200.0; d += 200.0)
        round5(_offsetMeters(_origin, eastMeters: d)),
    ];

    test('adapts trip map, cleans names, sorts by sequence, and splits reliable segments',
        () {
      final trip = <String, dynamic>{
        'stoptimes': [
          {
            'stopSequence': 2,
            'scheduledArrival': 86340, // 23:59:00
            'scheduledDeparture': 86400, // 24:00:00
            'realtime': true,
            'stop': {
              'id': 'S1',
              'name': '<b>Középső</b>',
              'lat': s1Loc.latitude,
              'lon': s1Loc.longitude,
              'platformCode': '1',
            },
          },
          {
            'stopSequence': 1,
            'scheduledArrival': 86100, // 23:55:00
            'scheduledDeparture': 86100,
            'realtime': false,
            'stop': {
              'id': 'S0',
              'name': 'Induló',
              'lat': s0Loc.latitude,
              'lon': s0Loc.longitude,
              'platformCode': 'A',
            },
          },
          {
            'stopSequence': 3,
            'scheduledArrival': 87000, // 24:10:00 (next day 00:10 CET)
            'scheduledDeparture': 87000,
            'realtime': false,
            'stop': {
              'id': 'S2',
              'name': 'Végállomás',
              'lat': s2Loc.latitude,
              'lon': s2Loc.longitude,
              'platformCode': '2',
            },
          },
        ],
        'tripGeometry': {
          'points': _encodePolyline(fullShape),
        },
      };

      final adapted = TerkaTripTrackerAdapter.fromTripMap(
        trip: trip,
        serviceDay: '2026-12-22',
      );

      expect(adapted.stops.map((s) => s.stopId).toList(), ['S0', 'S1', 'S2']);
      expect(adapted.stops[1].name, 'Középső');
      expect(adapted.stops[0].arrivalTime, DateTime.utc(2026, 12, 22, 22, 55));
      expect(adapted.stops[1].departureTime, DateTime.utc(2026, 12, 22, 23, 0));
      expect(adapted.stops[2].arrivalTime, DateTime.utc(2026, 12, 22, 23, 10));
      expect(adapted.segmentShapes, isNotNull);
      expect(adapted.segmentShapes!.length, 2);

      final tracker = LiveTripTracker(
        stops: adapted.stops,
        segmentShapes: adapted.segmentShapes,
      );
      expect(
        tracker.segments[0].hasReliableShape,
        isTrue,
        reason: tracker.segments[0].validationResult.toString(),
      );
      expect(
        tracker.segments[1].hasReliableShape,
        isTrue,
        reason: tracker.segments[1].validationResult.toString(),
      );
      tracker.dispose();
    });

    test('returns null segmentShapes when tripGeometry is missing', () {
      final trip = <String, dynamic>{
        'stoptimes': [
          {
            'scheduledArrival': 36000,
            'scheduledDeparture': 36000,
            'stop': {
              'id': 'S0',
              'name': 'A',
              'lat': s0Loc.latitude,
              'lon': s0Loc.longitude,
              'platformCode': '',
            },
          },
          {
            'scheduledArrival': 36300,
            'scheduledDeparture': 36300,
            'stop': {
              'id': 'S1',
              'name': 'B',
              'lat': s1Loc.latitude,
              'lon': s1Loc.longitude,
              'platformCode': '',
            },
          },
        ],
      };

      final adapted = TerkaTripTrackerAdapter.fromTripMap(
        trip: trip,
        serviceDay: '2026-12-22',
      );
      expect(adapted.stops.length, 2);
      expect(adapted.segmentShapes, isNull);
    });

    test('fromStopTimes converts typed TripStopTime list and skips stops without coords',
        () {
      final items = [
        TripStopTime(
          stop: StopPoint(
            id: 'S0',
            name: 'Start',
            platformCode: '1',
            lat: s0Loc.latitude,
            lon: s0Loc.longitude,
          ),
          scheduledArrival: 36000,
          scheduledDeparture: 36060,
          isRealtime: false,
        ),
        const TripStopTime(
          stop: StopPoint(
            id: 'NO_COORD',
            name: 'Broken',
            platformCode: '',
          ),
          scheduledArrival: 36120,
          scheduledDeparture: 36120,
          isRealtime: false,
        ),
        TripStopTime(
          stop: StopPoint(
            id: 'S1',
            name: 'End',
            platformCode: '2',
            lat: s1Loc.latitude,
            lon: s1Loc.longitude,
          ),
          scheduledArrival: 36300,
          scheduledDeparture: 36300,
          isRealtime: false,
        ),
      ];

      final adapted = TerkaTripTrackerAdapter.fromStopTimes(
        stopTimes: items,
        serviceDay: '2026-12-22',
        shapePoints: fullShape.take(4).toList(),
      );

      expect(adapted.stops.map((s) => s.stopId).toList(), ['S0', 'S1']);
      expect(adapted.segmentShapes, isNotNull);
      expect(adapted.segmentShapes!.length, 1);
    });
  });

  group('LiveGpsSource settings & conversion', () {
    test('builds AndroidSettings with adaptive interval and distanceFilter',
        () {
      final source = LiveGpsSource();
      const config = LiveTripTrackerConfig();

      final waitingSettings = source.buildLocationSettings(
        config.waitingForBoardingSampling,
        targetPlatformOverride: TargetPlatform.android,
        isWebOverride: false,
      );
      expect(waitingSettings, isA<AndroidSettings>());
      final waitingAndroid = waitingSettings as AndroidSettings;
      expect(waitingAndroid.intervalDuration, const Duration(seconds: 12));
      expect(waitingAndroid.distanceFilter, 20);

      final trackingSettings = source.buildLocationSettings(
        config.trackingSampling,
        targetPlatformOverride: TargetPlatform.android,
        isWebOverride: false,
      );
      expect(trackingSettings, isA<AndroidSettings>());
      final trackingAndroid = trackingSettings as AndroidSettings;
      expect(trackingAndroid.intervalDuration, const Duration(seconds: 4));
      expect(trackingAndroid.distanceFilter, 15);
    });

    test('converts Position to GpsSample preserving valid speed and nulling negative speed',
        () {
      final ts = DateTime.utc(2026, 12, 22, 10, 0, 0);
      final pos = Position(
        latitude: 47.4979,
        longitude: 19.0402,
        timestamp: ts,
        accuracy: 11.5,
        altitude: 100.0,
        altitudeAccuracy: 5.0,
        heading: 90.0,
        headingAccuracy: 10.0,
        speed: 7.2,
        speedAccuracy: 1.0,
      );
      final sample = LiveGpsSource.positionToGpsSample(pos);
      expect(sample.lat, 47.4979);
      expect(sample.lon, 19.0402);
      expect(sample.accuracyMeters, 11.5);
      expect(sample.timestamp, ts);
      expect(sample.speedMps, 7.2);

      final noSpeedPos = Position(
        latitude: 47.4979,
        longitude: 19.0402,
        timestamp: ts,
        accuracy: 11.5,
        altitude: 100.0,
        altitudeAccuracy: 5.0,
        heading: 90.0,
        headingAccuracy: 10.0,
        speed: -1.0,
        speedAccuracy: 0.0,
      );
      expect(LiveGpsSource.positionToGpsSample(noSpeedPos).speedMps, isNull);
    });
  });
}
