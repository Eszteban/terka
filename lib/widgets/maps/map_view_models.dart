part of 'map_view.dart';

class _VehicleMarkerData {
  final String markerId;
  final String tripGtfsId;
  final String serviceDate;
  final LatLng point;
  final double headingDegrees;
  final String serviceLabel;
  final bool serviceLabelUsesSpanFont;
  final String routeShortName;
  final bool routeShortNameUsesSpanFont;
  final String mode;
  final Color markerColor;
  final Color markerTextColor;
  final Color markerOutlineHeadingColor;
  final Map<String, dynamic> rawVehicle;

  const _VehicleMarkerData({
    required this.markerId,
    required this.tripGtfsId,
    required this.serviceDate,
    required this.point,
    required this.headingDegrees,
    required this.serviceLabel,
    required this.serviceLabelUsesSpanFont,
    required this.routeShortName,
    required this.routeShortNameUsesSpanFont,
    required this.mode,
    required this.markerColor,
    required this.markerTextColor,
    required this.markerOutlineHeadingColor,
    required this.rawVehicle,
  });
}

class _MapStopData {
  final String stopId;
  final String name;
  final LatLng point;
  final double? bearing;

  const _MapStopData({
    required this.stopId,
    required this.name,
    required this.point,
    this.bearing,
  });
}
