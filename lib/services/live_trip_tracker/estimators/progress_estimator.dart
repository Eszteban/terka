import '../geo/geo_math.dart';
import '../models/gps_sample.dart';
import '../models/tracker_models.dart';
import '../models/trip_segment.dart';

/// Strategy interface for estimating normalized progress (`0.0`–`1.0`) between
/// two consecutive stops. Returns `null` when no reliable estimate is available.
abstract interface class ProgressEstimator {
  DelaySource get delaySource;

  double? estimateProgress({
    required TripSegment segment,
    required GpsSample sample,
  });
}

/// Projects the GPS sample onto a pre-validated segment shape polyline.
class ShapeProgressEstimator implements ProgressEstimator {
  final double maxDistanceFromShapeMeters;

  const ShapeProgressEstimator({
    this.maxDistanceFromShapeMeters = 40.0,
  });

  @override
  DelaySource get delaySource => DelaySource.shapeInterpolated;

  @override
  double? estimateProgress({
    required TripSegment segment,
    required GpsSample sample,
  }) {
    if (!segment.hasReliableShape) return null;
    final shapePoints = segment.shapePoints;
    if (shapePoints == null || shapePoints.length < 2) return null;

    final projection = GeoMath.projectPointOntoPolyline(
      sample.location,
      shapePoints,
      segment.cumulativeShapeDistancesMeters,
    );
    if (projection == null ||
        projection.distanceMeters > maxDistanceFromShapeMeters) {
      return null;
    }

    final span = segment.endAlongTrackMeters - segment.startAlongTrackMeters;
    if (span <= 0.0) return null;

    return ((projection.alongTrackMeters - segment.startAlongTrackMeters) / span)
        .clamp(0.0, 1.0);
  }
}

/// Fallback estimator that signals the tracker to hold `lastConfirmedDelay`.
class HoldLastDelayEstimator implements ProgressEstimator {
  const HoldLastDelayEstimator();

  @override
  DelaySource get delaySource => DelaySource.heldLastDelay;

  @override
  double? estimateProgress({
    required TripSegment segment,
    required GpsSample sample,
  }) {
    return null;
  }
}

/// Fallback estimator that projects the GPS sample onto the straight line
/// connecting `fromStop` and `toStop`.
class StraightLineEstimator implements ProgressEstimator {
  final double? maxPerpendicularDistanceMeters;

  const StraightLineEstimator({
    this.maxPerpendicularDistanceMeters,
  });

  @override
  DelaySource get delaySource => DelaySource.straightLineFallback;

  @override
  double? estimateProgress({
    required TripSegment segment,
    required GpsSample sample,
  }) {
    final from = segment.fromStop.location;
    final to = segment.toStop.location;
    if (GeoMath.haversineMeters(from, to) < 1e-6) return null;

    final projection = GeoMath.projectPointOntoSegment(
      sample.location,
      from,
      to,
    );

    if (maxPerpendicularDistanceMeters != null &&
        projection.distanceMeters > maxPerpendicularDistanceMeters!) {
      return null;
    }

    return projection.t.clamp(0.0, 1.0);
  }
}
