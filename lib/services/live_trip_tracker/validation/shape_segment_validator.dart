import '../geo/geo_math.dart';
import '../models/lat_lng.dart';
import '../models/tracker_models.dart';
import '../models/trip_segment.dart';
import '../models/trip_stop.dart';

/// Validates whether a segment's optional shape polyline is reliable enough
/// for shape-based progress interpolation between two consecutive stops.
class ShapeSegmentValidator {
  static const double _ratioEpsilon = 1e-6;

  final ShapeValidatorConfig config;

  const ShapeSegmentValidator({
    this.config = const ShapeValidatorConfig(),
  });

  /// Evaluates [shapePoints] against [fromStop] and [toStop].
  ShapeValidationResult validate({
    required TripStop fromStop,
    required TripStop toStop,
    required List<LatLng>? shapePoints,
    List<double>? cumulativeDistances,
  }) {
    if (shapePoints == null || shapePoints.length < 2) {
      return const ShapeValidationResult(
        isReliable: false,
        failureReason: 'Missing or insufficient shape points',
      );
    }

    final cumDist = (cumulativeDistances != null &&
            cumulativeDistances.length == shapePoints.length)
        ? cumulativeDistances
        : GeoMath.computeCumulativeDistances(shapePoints);

    var maxGap = 0.0;
    for (var i = 1; i < cumDist.length; i++) {
      final gap = cumDist[i] - cumDist[i - 1];
      if (gap > maxGap) {
        maxGap = gap;
      }
    }

    final shapeLength = cumDist.last;
    final straightLine =
        GeoMath.haversineMeters(fromStop.location, toStop.location);

    if (maxGap > config.maxConsecutivePointGapMeters) {
      return ShapeValidationResult(
        isReliable: false,
        failureReason:
            'Shape contains gap (${maxGap.toStringAsFixed(1)}m) exceeding '
            'maxConsecutivePointGapMeters (${config.maxConsecutivePointGapMeters}m)',
        shapeLengthMeters: shapeLength,
        straightLineDistanceMeters: straightLine,
        lengthRatio: straightLine > 0 ? shapeLength / straightLine : null,
        maxPointGapMeters: maxGap,
      );
    }

    final startProjection = GeoMath.projectPointOntoPolyline(
      fromStop.location,
      shapePoints,
      cumDist,
    );
    final endProjection = GeoMath.projectPointOntoPolyline(
      toStop.location,
      shapePoints,
      cumDist,
    );

    if (startProjection == null || endProjection == null) {
      return const ShapeValidationResult(
        isReliable: false,
        failureReason: 'Unable to project stops onto shape',
      );
    }

    if (startProjection.distanceMeters > config.maxStopToShapeDistanceMeters ||
        endProjection.distanceMeters > config.maxStopToShapeDistanceMeters) {
      return ShapeValidationResult(
        isReliable: false,
        failureReason:
            'Stop distance to shape exceeds ${config.maxStopToShapeDistanceMeters}m '
            '(start: ${startProjection.distanceMeters.toStringAsFixed(1)}m, '
            'end: ${endProjection.distanceMeters.toStringAsFixed(1)}m)',
        startStopDistanceMeters: startProjection.distanceMeters,
        endStopDistanceMeters: endProjection.distanceMeters,
        shapeLengthMeters: shapeLength,
        straightLineDistanceMeters: straightLine,
        lengthRatio: straightLine > 0 ? shapeLength / straightLine : null,
        maxPointGapMeters: maxGap,
        startAlongTrackMeters: startProjection.alongTrackMeters,
        endAlongTrackMeters: endProjection.alongTrackMeters,
      );
    }

    if (endProjection.alongTrackMeters <= startProjection.alongTrackMeters) {
      return ShapeValidationResult(
        isReliable: false,
        failureReason: 'Shape direction is reversed or degenerate for stops',
        startStopDistanceMeters: startProjection.distanceMeters,
        endStopDistanceMeters: endProjection.distanceMeters,
        shapeLengthMeters: shapeLength,
        straightLineDistanceMeters: straightLine,
        lengthRatio: straightLine > 0 ? shapeLength / straightLine : null,
        maxPointGapMeters: maxGap,
        startAlongTrackMeters: startProjection.alongTrackMeters,
        endAlongTrackMeters: endProjection.alongTrackMeters,
      );
    }

    if (straightLine <= 0.0) {
      return ShapeValidationResult(
        isReliable: false,
        failureReason: 'Straight-line distance between stops must be positive',
        startStopDistanceMeters: startProjection.distanceMeters,
        endStopDistanceMeters: endProjection.distanceMeters,
        shapeLengthMeters: shapeLength,
        straightLineDistanceMeters: straightLine,
        maxPointGapMeters: maxGap,
        startAlongTrackMeters: startProjection.alongTrackMeters,
        endAlongTrackMeters: endProjection.alongTrackMeters,
      );
    }

    final ratio = shapeLength / straightLine;
    if (ratio < config.minLengthRatio - _ratioEpsilon ||
        ratio > config.maxLengthRatio + _ratioEpsilon) {
      return ShapeValidationResult(
        isReliable: false,
        failureReason:
            'Shape length ratio (${ratio.toStringAsFixed(3)}) outside '
            '[${config.minLengthRatio}, ${config.maxLengthRatio}]',
        startStopDistanceMeters: startProjection.distanceMeters,
        endStopDistanceMeters: endProjection.distanceMeters,
        shapeLengthMeters: shapeLength,
        straightLineDistanceMeters: straightLine,
        lengthRatio: ratio,
        maxPointGapMeters: maxGap,
        startAlongTrackMeters: startProjection.alongTrackMeters,
        endAlongTrackMeters: endProjection.alongTrackMeters,
      );
    }

    return ShapeValidationResult(
      isReliable: true,
      startStopDistanceMeters: startProjection.distanceMeters,
      endStopDistanceMeters: endProjection.distanceMeters,
      shapeLengthMeters: shapeLength,
      straightLineDistanceMeters: straightLine,
      lengthRatio: ratio,
      maxPointGapMeters: maxGap,
      startAlongTrackMeters: startProjection.alongTrackMeters,
      endAlongTrackMeters: endProjection.alongTrackMeters,
    );
  }

  /// Precomputes cumulative shape distances, validates the shape, and wraps
  /// everything in an immutable [TripSegment].
  TripSegment buildSegment({
    required int index,
    required TripStop fromStop,
    required TripStop toStop,
    List<LatLng>? shapePoints,
  }) {
    final cumDist = (shapePoints == null || shapePoints.isEmpty)
        ? const <double>[]
        : GeoMath.computeCumulativeDistances(shapePoints);
    final result = validate(
      fromStop: fromStop,
      toStop: toStop,
      shapePoints: shapePoints,
      cumulativeDistances: cumDist,
    );
    return TripSegment(
      index: index,
      fromStop: fromStop,
      toStop: toStop,
      shapePoints: shapePoints,
      cumulativeShapeDistancesMeters: cumDist,
      hasReliableShape: result.isReliable,
      validationResult: result,
    );
  }
}
