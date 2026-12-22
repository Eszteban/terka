import 'lat_lng.dart';

/// A single GPS position sample fed into the live trip tracker.
class GpsSample {
  final double lat;
  final double lon;
  final double accuracyMeters;
  final DateTime timestamp;

  /// Optional instantaneous speed in meters per second.
  /// When `null`, the tracker derives speed from the previous accepted sample.
  final double? speedMps;

  const GpsSample({
    required this.lat,
    required this.lon,
    required this.accuracyMeters,
    required this.timestamp,
    this.speedMps,
  });

  LatLng get location => LatLng(lat, lon);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is GpsSample &&
        other.lat == lat &&
        other.lon == lon &&
        other.accuracyMeters == accuracyMeters &&
        other.timestamp == timestamp &&
        other.speedMps == speedMps;
  }

  @override
  int get hashCode => Object.hash(lat, lon, accuracyMeters, timestamp, speedMps);

  @override
  String toString() =>
      'GpsSample(lat: $lat, lon: $lon, accuracy: ${accuracyMeters}m, speed: $speedMps, time: $timestamp)';
}
