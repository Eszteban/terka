import 'lat_lng.dart';
import 'trip_stop.dart';

/// Detailed result produced by [ShapeSegmentValidator].
class ShapeValidationResult {
  final bool isReliable;
  final String? failureReason;
  final double? startStopDistanceMeters;
  final double? endStopDistanceMeters;
  final double? shapeLengthMeters;
  final double? straightLineDistanceMeters;
  final double? lengthRatio;
  final double? maxPointGapMeters;
  final double startAlongTrackMeters;
  final double endAlongTrackMeters;

  const ShapeValidationResult({
    required this.isReliable,
    this.failureReason,
    this.startStopDistanceMeters,
    this.endStopDistanceMeters,
    this.shapeLengthMeters,
    this.straightLineDistanceMeters,
    this.lengthRatio,
    this.maxPointGapMeters,
    this.startAlongTrackMeters = 0.0,
    this.endAlongTrackMeters = 0.0,
  });

  @override
  String toString() =>
      'ShapeValidationResult(isReliable: $isReliable, reason: $failureReason, '
      'startDist: $startStopDistanceMeters, endDist: $endStopDistanceMeters, '
      'ratio: $lengthRatio, maxGap: $maxPointGapMeters)';
}

/// Pre-validated segment connecting two consecutive stops (`fromStop -> toStop`).
class TripSegment {
  final int index;
  final TripStop fromStop;
  final TripStop toStop;
  final List<LatLng>? shapePoints;
  final List<double> cumulativeShapeDistancesMeters;
  final bool hasReliableShape;
  final ShapeValidationResult validationResult;

  TripSegment({
    required this.index,
    required this.fromStop,
    required this.toStop,
    List<LatLng>? shapePoints,
    List<double> cumulativeShapeDistancesMeters = const [],
    required this.hasReliableShape,
    required this.validationResult,
  })  : shapePoints = shapePoints == null ? null : List.unmodifiable(shapePoints),
        cumulativeShapeDistancesMeters =
            List.unmodifiable(cumulativeShapeDistancesMeters);

  double get startAlongTrackMeters => validationResult.startAlongTrackMeters;
  double get endAlongTrackMeters => validationResult.endAlongTrackMeters;
  double get totalShapeLengthMeters =>
      cumulativeShapeDistancesMeters.isEmpty
          ? 0.0
          : cumulativeShapeDistancesMeters.last;
}
