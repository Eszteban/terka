part of 'map_view.dart';

extension _MapViewOverlays on _MapViewState {
  Widget _buildVehicleInfoCard(_VehicleMarkerData vehicle) {
    final trip = vehicle.rawVehicle['trip'] is Map
        ? vehicle.rawVehicle['trip'] as Map<String, dynamic>
        : null;
    final route = trip != null && trip['route'] is Map
        ? trip['route'] as Map<String, dynamic>
        : null;

    return VehicleInfoCard.fromVehicleMap(
      vehicle: vehicle.rawVehicle,
      trip: trip,
      route: route,
      markerColor: vehicle.markerColor,
      markerTextColor: vehicle.markerTextColor,
      onTap: () {
        _consumeNextMapTapClose();
        _openTripDetails(vehicle);
      },
    );
  }

  Widget _buildVehicleDot(
    _VehicleMarkerData vehicle, {
    bool isSelected = false,
  }) {
    return MapVehicleDot(
      markerColor: vehicle.markerColor,
      markerTextColor: vehicle.markerTextColor,
      headingDegrees: vehicle.headingDegrees,
      isSelected: isSelected,
      mode: vehicle.mode,
      showModeIcon: _showVehicleModeIcons,
    );
  }

  Widget _buildMapStopDot(double? bearing, {bool isSelected = false}) {
    return MapStopDot(bearing: bearing, isSelected: isSelected);
  }

  Widget _buildStopInfoCard(_MapStopData stop) {
    final info = _selectedStopQuickInfo;
    final stopName = info?.stopName.trim().isNotEmpty == true
        ? info!.stopName.trim()
        : stop.name;

    return StopInfoCard(
      stopName: stopName,
      lines: info?.lines ?? const <TripStopQuickRoute>[],
      upcomingDepartures:
          info?.upcomingDepartures ?? const <TripStopQuickDeparture>[],
      isLoading: _isLoadingSelectedStopQuickInfo,
      onTap: () {
        _consumeNextMapTapClose();
        _openStopDetails(stop);
      },
    );
  }
}
