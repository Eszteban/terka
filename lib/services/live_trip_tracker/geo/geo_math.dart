import 'dart:math' as math;

import '../models/lat_lng.dart';

/// Projection of a point onto a single line segment `[start, end]`.
class SegmentProjection {
  final LatLng projectedPoint;
  final double distanceMeters;

  /// Normalized parameter along the segment clamped to `[0.0, 1.0]`.
  final double t;

  const SegmentProjection({
    required this.projectedPoint,
    required this.distanceMeters,
    required this.t,
  });
}

/// Projection of a point onto a polyline.
class PolylineProjection {
  final LatLng projectedPoint;
  final double distanceMeters;
  final double alongTrackMeters;
  final double totalLengthMeters;
  final int segmentIndex;

  const PolylineProjection({
    required this.projectedPoint,
    required this.distanceMeters,
    required this.alongTrackMeters,
    required this.totalLengthMeters,
    required this.segmentIndex,
  });

  double get progress {
    if (totalLengthMeters <= 0.0) return 0.0;
    return (alongTrackMeters / totalLengthMeters).clamp(0.0, 1.0);
  }
}

/// Pure-Dart spherical and local-tangent geographic calculations.
class GeoMath {
  static const double earthRadiusMeters = 6371000.0;

  const GeoMath._();

  static double _degToRad(double degrees) => degrees * math.pi / 180.0;

  /// Great-circle Haversine distance between two coordinates in meters.
  static double haversineMeters(LatLng a, LatLng b) {
    final lat1 = _degToRad(a.latitude);
    final lat2 = _degToRad(b.latitude);
    final dLat = _degToRad(b.latitude - a.latitude);
    final dLon = _degToRad(b.longitude - a.longitude);

    final sinHalfLat = math.sin(dLat / 2.0);
    final sinHalfLon = math.sin(dLon / 2.0);

    final h = (sinHalfLat * sinHalfLat +
            math.cos(lat1) * math.cos(lat2) * sinHalfLon * sinHalfLon)
        .clamp(0.0, 1.0);
    final c = 2.0 * math.asin(math.sqrt(h));
    return earthRadiusMeters * c;
  }

  /// Returns cumulative Haversine distances along [points], starting at `0.0`.
  static List<double> computeCumulativeDistances(List<LatLng> points) {
    if (points.isEmpty) return const [];
    final distances = List<double>.filled(points.length, 0.0);
    for (var i = 1; i < points.length; i++) {
      distances[i] = distances[i - 1] + haversineMeters(points[i - 1], points[i]);
    }
    return distances;
  }

  /// Projects [point] onto segment `[start, end]` using a local equirectangular
  /// tangent plane centered at the segment midpoint latitude, then measures
  /// the resulting distance with Haversine.
  static SegmentProjection projectPointOntoSegment(
    LatLng point,
    LatLng start,
    LatLng end,
  ) {
    final refLatRad = _degToRad((start.latitude + end.latitude) / 2.0);
    final cosRefLat = math.cos(refLatRad);

    final ax = _degToRad(start.longitude) * cosRefLat * earthRadiusMeters;
    final ay = _degToRad(start.latitude) * earthRadiusMeters;
    final bx = _degToRad(end.longitude) * cosRefLat * earthRadiusMeters;
    final by = _degToRad(end.latitude) * earthRadiusMeters;
    final px = _degToRad(point.longitude) * cosRefLat * earthRadiusMeters;
    final py = _degToRad(point.latitude) * earthRadiusMeters;

    final abx = bx - ax;
    final aby = by - ay;
    final abLenSq = abx * abx + aby * aby;

    final double t;
    if (abLenSq <= 1e-12) {
      t = 0.0;
    } else {
      final rawT = ((px - ax) * abx + (py - ay) * aby) / abLenSq;
      t = rawT.clamp(0.0, 1.0);
    }

    final projected = LatLng(
      start.latitude + t * (end.latitude - start.latitude),
      start.longitude + t * (end.longitude - start.longitude),
    );
    final distance = haversineMeters(point, projected);

    return SegmentProjection(
      projectedPoint: projected,
      distanceMeters: distance,
      t: t,
    );
  }

  /// Projects [point] onto the closest sub-segment of [polyline].
  /// Returns `null` if [polyline] is empty.
  static PolylineProjection? projectPointOntoPolyline(
    LatLng point,
    List<LatLng> polyline, [
    List<double>? cumulativeDistances,
  ]) {
    if (polyline.isEmpty) return null;

    if (polyline.length == 1) {
      final single = polyline.first;
      return PolylineProjection(
        projectedPoint: single,
        distanceMeters: haversineMeters(point, single),
        alongTrackMeters: 0.0,
        totalLengthMeters: 0.0,
        segmentIndex: 0,
      );
    }

    final cumDist = (cumulativeDistances != null &&
            cumulativeDistances.length == polyline.length)
        ? cumulativeDistances
        : computeCumulativeDistances(polyline);
    final totalLength = cumDist.last;

    var bestDistance = double.infinity;
    var bestAlongTrack = 0.0;
    var bestPoint = polyline.first;
    var bestSegmentIndex = 0;

    for (var i = 0; i < polyline.length - 1; i++) {
      final projection = projectPointOntoSegment(
        point,
        polyline[i],
        polyline[i + 1],
      );
      if (projection.distanceMeters < bestDistance) {
        bestDistance = projection.distanceMeters;
        bestPoint = projection.projectedPoint;
        bestSegmentIndex = i;
        final segLength = cumDist[i + 1] - cumDist[i];
        bestAlongTrack = cumDist[i] + projection.t * segLength;
      }
    }

    return PolylineProjection(
      projectedPoint: bestPoint,
      distanceMeters: bestDistance,
      alongTrackMeters: bestAlongTrack,
      totalLengthMeters: totalLength,
      segmentIndex: bestSegmentIndex,
    );
  }
}
