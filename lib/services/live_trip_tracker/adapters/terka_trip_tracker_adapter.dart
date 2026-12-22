import 'dart:math' as math;

import '../../../models/trip_stop_time.dart';
import '../../../utils/stop_details_utils.dart';
import '../../../utils/trip_details_utils.dart';
import '../geo/geo_math.dart';
import '../models/lat_lng.dart';
import '../models/trip_stop.dart';

/// Prepared input bundle for [LiveTripTracker] produced by
/// [TerkaTripTrackerAdapter].
class AdaptedTripTrackerInput {
  final List<TripStop> stops;
  final List<List<LatLng>?>? segmentShapes;

  const AdaptedTripTrackerInput({
    required this.stops,
    required this.segmentShapes,
  });
}

/// Converts TERKA trip maps / [TripStopTime] lists and optional route polylines
/// into pure-Dart [LiveTripTracker] inputs, including `Europe/Budapest` DST and
/// GTFS post-midnight time conversion (e.g. `25:10:00` / `90600`).
class TerkaTripTrackerAdapter {
  const TerkaTripTrackerAdapter._();

  static final RegExp _gtfsTimePattern =
      RegExp(r'^(\d{1,3}):([0-5]\d)(?::([0-5]\d))?$');

  /// Converts a Budapest wall-clock time stored in a UTC [DateTime]'s calendar
  /// fields into the corresponding UTC instant, accounting for CET/CEST.
  static DateTime budapestWallClockToUtc(DateTime wallClockUtcFields) {
    final cestCandidate = wallClockUtcFields.subtract(const Duration(hours: 2));
    if (StopDetailsUtils.getBudapestOffsetHours(cestCandidate) == 2) {
      return cestCandidate;
    }
    return wallClockUtcFields.subtract(const Duration(hours: 1));
  }

  /// Resolves a schedule timestamp value into a UTC [DateTime] instant.
  ///
  /// Supports:
  /// - Epoch milliseconds (`> 9999999999`)
  /// - Epoch seconds (`> 2000000000`)
  /// - OTP/GTFS seconds since service-day midnight (including `>= 86400`, e.g. `90600` for `25:10:00`)
  /// - GTFS time strings (`"HH:MM"` or `"HH:MM:SS"`, including `HH >= 24`)
  static DateTime? resolveScheduleTime({
    required dynamic rawValue,
    required String serviceDay,
    num? stopServiceDayEpoch,
  }) {
    if (rawValue == null) return null;

    if (stopServiceDayEpoch != null &&
        rawValue is num &&
        rawValue <= 2000000000) {
      return StopDetailsUtils.resolveDepartureInstant(
        serviceDay: stopServiceDayEpoch,
        secondsOfDay: rawValue,
      );
    }

    final serviceDate = TripDetailsUtils.parseServiceDay(serviceDay);

    if (rawValue is num) {
      final intValue = rawValue.toInt();
      if (intValue > 9999999999) {
        return DateTime.fromMillisecondsSinceEpoch(intValue, isUtc: true);
      }
      if (intValue > 2000000000) {
        return DateTime.fromMillisecondsSinceEpoch(intValue * 1000, isUtc: true);
      }
      if (serviceDate == null) return null;

      final wallClock = DateTime.utc(
        serviceDate.year,
        serviceDate.month,
        serviceDate.day,
      ).add(Duration(seconds: intValue));
      return budapestWallClockToUtc(wallClock);
    }

    if (rawValue is String) {
      final trimmed = rawValue.trim();
      final match = _gtfsTimePattern.firstMatch(trimmed);
      if (match == null || serviceDate == null) return null;

      final hours = int.parse(match.group(1)!);
      final minutes = int.parse(match.group(2)!);
      final seconds = match.group(3) != null ? int.parse(match.group(3)!) : 0;
      final totalSeconds = hours * 3600 + minutes * 60 + seconds;

      final wallClock = DateTime.utc(
        serviceDate.year,
        serviceDate.month,
        serviceDate.day,
      ).add(Duration(seconds: totalSeconds));
      return budapestWallClockToUtc(wallClock);
    }

    return null;
  }

  /// Adapts a raw TERKA GraphQL trip map (`stoptimes`, `tripGeometry`).
  static AdaptedTripTrackerInput fromTripMap({
    required Map<String, dynamic> trip,
    required String serviceDay,
  }) {
    final rawStopTimes = TripDetailsUtils.stopTimes(trip);
    final stops = <TripStop>[];

    for (var i = 0; i < rawStopTimes.length; i++) {
      final raw = rawStopTimes[i];
      final parsed = TripStopTime.fromJson(raw);
      final lat = parsed.stop.lat;
      final lon = parsed.stop.lon;
      if (lat == null || lon == null) continue;

      final stopServiceDay = TripDetailsUtils.asNum(raw['serviceDay']);
      final rawArrival = parsed.scheduledArrival ?? parsed.scheduledDeparture;
      final rawDeparture = parsed.scheduledDeparture ?? parsed.scheduledArrival;
      final arrivalTime = resolveScheduleTime(
        rawValue: rawArrival,
        serviceDay: serviceDay,
        stopServiceDayEpoch: stopServiceDay,
      );
      final departureTime = resolveScheduleTime(
        rawValue: rawDeparture,
        serviceDay: serviceDay,
        stopServiceDayEpoch: stopServiceDay,
      );
      if (arrivalTime == null || departureTime == null) continue;

      final explicitSeq = raw['stopSequence'] ?? raw['stop_sequence'];
      final sequence = explicitSeq is num ? explicitSeq.toInt() : i + 1;

      final cleanedName = TripDetailsUtils.plainText(parsed.stop.name).trim();
      final name =
          cleanedName.isEmpty || cleanedName == '-' ? null : cleanedName;

      stops.add(
        TripStop(
          stopId: parsed.stop.id,
          stopSequence: sequence,
          lat: lat,
          lon: lon,
          arrivalTime: arrivalTime,
          departureTime: departureTime,
          name: name,
        ),
      );
    }

    _sortStops(stops);

    final decodedGeometry = TripDetailsUtils.tripGeometryPoints(trip);
    final shapePoints = decodedGeometry
        .map((p) => LatLng(p.latitude, p.longitude))
        .toList(growable: false);

    return AdaptedTripTrackerInput(
      stops: List.unmodifiable(stops),
      segmentShapes: splitPolylineIntoSegments(
        stops: stops,
        fullShape: shapePoints,
      ),
    );
  }

  /// Adapts a typed list of [TripStopTime] entries and optional full shape points.
  static AdaptedTripTrackerInput fromStopTimes({
    required List<TripStopTime> stopTimes,
    required String serviceDay,
    List<LatLng>? shapePoints,
    List<int>? stopSequences,
  }) {
    final stops = <TripStop>[];

    for (var i = 0; i < stopTimes.length; i++) {
      final item = stopTimes[i];
      final lat = item.stop.lat;
      final lon = item.stop.lon;
      if (lat == null || lon == null) continue;

      final rawArrival = item.scheduledArrival ?? item.scheduledDeparture;
      final rawDeparture = item.scheduledDeparture ?? item.scheduledArrival;
      final arrivalTime = resolveScheduleTime(
        rawValue: rawArrival,
        serviceDay: serviceDay,
      );
      final departureTime = resolveScheduleTime(
        rawValue: rawDeparture,
        serviceDay: serviceDay,
      );
      if (arrivalTime == null || departureTime == null) continue;

      final sequence = (stopSequences != null && i < stopSequences.length)
          ? stopSequences[i]
          : i + 1;

      final cleanedName = TripDetailsUtils.plainText(item.stop.name).trim();
      final name =
          cleanedName.isEmpty || cleanedName == '-' ? null : cleanedName;

      stops.add(
        TripStop(
          stopId: item.stop.id,
          stopSequence: sequence,
          lat: lat,
          lon: lon,
          arrivalTime: arrivalTime,
          departureTime: departureTime,
          name: name,
        ),
      );
    }

    _sortStops(stops);

    return AdaptedTripTrackerInput(
      stops: List.unmodifiable(stops),
      segmentShapes: shapePoints == null
          ? null
          : splitPolylineIntoSegments(stops: stops, fullShape: shapePoints),
    );
  }

  /// Splits a full trip polyline into per-segment slices `[stop_i -> stop_{i+1}]`
  /// using monotonic forward projection so loops and out-and-back routes match
  /// the right pass. Returns `null` when no usable shape slices can be produced.
  static List<List<LatLng>?>? splitPolylineIntoSegments({
    required List<TripStop> stops,
    required List<LatLng> fullShape,
  }) {
    if (stops.length < 2 || fullShape.length < 2) {
      return null;
    }

    final cumDist = GeoMath.computeCumulativeDistances(fullShape);
    final projections = <PolylineProjection?>[];

    var minSegmentIndex = 0;
    var minAlongTrack = 0.0;

    for (final stop in stops) {
      final proj = _projectMonotonicForward(
        point: stop.location,
        polyline: fullShape,
        cumDist: cumDist,
        minSegmentIndex: minSegmentIndex,
        minAlongTrackMeters: minAlongTrack,
      );
      projections.add(proj);
      if (proj != null) {
        minSegmentIndex = proj.segmentIndex;
        minAlongTrack = math.max(minAlongTrack, proj.alongTrackMeters);
      }
    }

    final segmentShapes = <List<LatLng>?>[];
    var hasAnyShape = false;

    for (var i = 0; i < stops.length - 1; i++) {
      final startProj = projections[i];
      final endProj = projections[i + 1];

      if (startProj == null ||
          endProj == null ||
          endProj.alongTrackMeters <= startProj.alongTrackMeters) {
        segmentShapes.add(null);
        continue;
      }

      final slice = <LatLng>[startProj.projectedPoint];
      for (var v = startProj.segmentIndex + 1;
          v <= endProj.segmentIndex && v < fullShape.length;
          v++) {
        _appendIfDistinct(slice, fullShape[v]);
      }
      _appendIfDistinct(slice, endProj.projectedPoint);

      if (slice.length >= 2) {
        segmentShapes.add(List.unmodifiable(slice));
        hasAnyShape = true;
      } else {
        segmentShapes.add(null);
      }
    }

    return hasAnyShape ? segmentShapes : null;
  }

  static PolylineProjection? _projectMonotonicForward({
    required LatLng point,
    required List<LatLng> polyline,
    required List<double> cumDist,
    required int minSegmentIndex,
    required double minAlongTrackMeters,
  }) {
    if (polyline.length < 2) return null;

    var bestDistance = double.infinity;
    PolylineProjection? bestProjection;

    final startIdx = minSegmentIndex.clamp(0, polyline.length - 2);
    for (var i = startIdx; i < polyline.length - 1; i++) {
      final segProj = GeoMath.projectPointOntoSegment(
        point,
        polyline[i],
        polyline[i + 1],
      );
      final segLen = cumDist[i + 1] - cumDist[i];
      final alongTrack = cumDist[i] + segProj.t * segLen;

      if (alongTrack + 1e-3 < minAlongTrackMeters) {
        continue;
      }

      if (segProj.distanceMeters < bestDistance) {
        bestDistance = segProj.distanceMeters;
        bestProjection = PolylineProjection(
          projectedPoint: segProj.projectedPoint,
          distanceMeters: segProj.distanceMeters,
          alongTrackMeters: alongTrack,
          totalLengthMeters: cumDist.last,
          segmentIndex: i,
        );
      }
    }

    return bestProjection;
  }

  static void _appendIfDistinct(List<LatLng> points, LatLng candidate) {
    if (points.isEmpty ||
        GeoMath.haversineMeters(points.last, candidate) > 0.01) {
      points.add(candidate);
    }
  }

  static void _sortStops(List<TripStop> stops) {
    stops.sort((a, b) {
      final seqCmp = a.stopSequence.compareTo(b.stopSequence);
      if (seqCmp != 0) return seqCmp;
      return a.arrivalTime.compareTo(b.arrivalTime);
    });
  }
}
