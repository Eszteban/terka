import 'lat_lng.dart';

/// A scheduled stop belonging to a trip, ordered by [stopSequence].
class TripStop {
  final String stopId;
  final int stopSequence;
  final double lat;
  final double lon;
  final DateTime arrivalTime;
  final DateTime departureTime;
  final String? name;

  const TripStop({
    required this.stopId,
    required this.stopSequence,
    required this.lat,
    required this.lon,
    required this.arrivalTime,
    required this.departureTime,
    this.name,
  });

  LatLng get location => LatLng(lat, lon);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TripStop &&
        other.stopId == stopId &&
        other.stopSequence == stopSequence &&
        other.lat == lat &&
        other.lon == lon &&
        other.arrivalTime == arrivalTime &&
        other.departureTime == departureTime &&
        other.name == name;
  }

  @override
  int get hashCode => Object.hash(
        stopId,
        stopSequence,
        lat,
        lon,
        arrivalTime,
        departureTime,
        name,
      );

  @override
  String toString() =>
      'TripStop(stopId: $stopId, seq: $stopSequence, lat: $lat, lon: $lon, name: $name)';
}
