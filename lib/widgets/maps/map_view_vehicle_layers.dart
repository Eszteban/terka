part of 'map_view.dart';

extension _MapViewVehicleLayers on _MapViewState {
  List<Widget> _buildMapStopLayers() {
    final layers = <Widget>[];

    if (widget.hideGeneralStopsAndVehicles) {
      return layers;
    }

    if (_nearbyStops.isNotEmpty) {
      layers.add(
        MarkerLayer(
          markers: _nearbyStops
              .where((stop) => _selectedStopMarkerId != stop.stopId)
              .map(
                (stop) => Marker(
                  key: ValueKey(stop.stopId),
                  point: stop.point,
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleStopLabel(stop),
                    child: _buildMapStopDot(stop.bearing),
                  ),
                ),
              )
              .toList(),
        ),
      );
    }

    return layers;
  }

  List<Widget> _buildMapVehicleLayers() {
    final layers = <Widget>[];

    if (widget.hideGeneralStopsAndVehicles) {
      return layers;
    }

    // Filter vehicles if selectedRouteName is specified (Vonal kirajzolásánál csak az adott vonalon közlekedő járatok!)
    var vehiclesList = _vehicleMarkers;
    if (widget.selectedRouteName != null) {
      final targetRouteName = plainTextFromHtml(widget.selectedRouteName!).trim().toLowerCase();
      vehiclesList = _vehicleMarkers.where((v) {
        final vehicleRoute = plainTextFromHtml(v.routeShortName).trim().toLowerCase();
        return vehicleRoute == targetRouteName;
      }).toList();
    } else {
      vehiclesList = _vehicleMarkers
          .where((v) => isModeEnabled(v.mode, _enabledVehicleCategories))
          .toList();
    }

    if (vehiclesList.isNotEmpty) {
      final boxSize =
          _showVehicleModeIcons ? MapVehicleDot.markerBoxSize : MapVehicleDot.size;
      layers.add(
        MarkerLayer(
          markers: vehiclesList
              .where((vehicle) => _selectedVehicleMarkerId != vehicle.markerId)
              .map(
                (vehicle) => Marker(
                  point: vehicle.point,
                  width: boxSize,
                  height: boxSize,
                  alignment: Alignment.center,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleVehicleLabel(vehicle.markerId),
                    child: _buildVehicleDot(vehicle),
                  ),
                ),
              )
              .toList(),
        ),
      );
    }

    return layers;
  }

  List<Widget> _buildSelectedStopOverlayLayers(RouteMapData? routeData) {
    final layers = <Widget>[];
    if (_selectedStopMarkerId == null) return layers;

    final accentColor = Theme.of(context).colorScheme.primary;
    final safePadding = _popupSafeAreaPadding(context);

    // Check in nearbyStops
    final selectedNearby =
        _nearbyStops.where((s) => s.stopId == _selectedStopMarkerId).toList();
    if (selectedNearby.isNotEmpty) {
      final stop = selectedNearby.first;
      layers.add(
        MapPopupOverlayLayer(
          key: ValueKey('selected_${stop.stopId}'),
          anchorPoint: stop.point,
          auraRadius: 18.0,
          accentColor: accentColor,
          dotHitSize: 38.0,
          safeAreaPadding: safePadding,
          dotWidget: _buildMapStopDot(stop.bearing, isSelected: true),
          content: _buildStopInfoCard(stop),
          onConsumeMapTap: _consumeNextMapTapClose,
          onDotTap: () => _toggleStopLabel(stop),
          onRecenterRequested: () => _recenterOnPopup(
            stop.point,
            isVehicle: false,
          ),
        ),
      );
      return layers;
    }

    // Check in routeData stops
    if (routeData != null) {
      final selectedRouteStops = routeData.stops
          .where((s) => s.stopId == _selectedStopMarkerId)
          .toList();
      if (selectedRouteStops.isNotEmpty) {
        final stop = selectedRouteStops.first;
        layers.add(
          MapPopupOverlayLayer(
            key: ValueKey('selected_route_${stop.stopId}'),
            anchorPoint: stop.point,
            auraRadius: 18.0,
            accentColor: accentColor,
            dotHitSize: 38.0,
            safeAreaPadding: safePadding,
            dotWidget: _buildMapStopDot(stop.bearing, isSelected: true),
            content: _buildRouteStopInfoCard(stop),
            onConsumeMapTap: _consumeNextMapTapClose,
            onDotTap: () => _toggleRouteStopLabel(stop),
            onRecenterRequested: () => _recenterOnPopup(
              stop.point,
              isVehicle: false,
            ),
          ),
        );
      }
    }

    return layers;
  }

  List<Widget> _buildSelectedVehicleOverlayLayers() {
    final layers = <Widget>[];
    if (_selectedVehicleMarkerId == null) return layers;

    final selectedVehicles = _vehicleMarkers
        .where((v) => v.markerId == _selectedVehicleMarkerId)
        .toList();
    if (selectedVehicles.isNotEmpty) {
      final vehicle = selectedVehicles.first;
      layers.add(
        MapPopupOverlayLayer(
          key: ValueKey('selected_veh_${vehicle.markerId}'),
          anchorPoint: vehicle.point,
          auraRadius: 24.0,
          accentColor: vehicle.markerColor,
          dotHitSize: _showVehicleModeIcons
              ? MapVehicleDot.markerBoxSize
              : MapVehicleDot.size,
          safeAreaPadding: _popupSafeAreaPadding(context),
          dotWidget: _buildVehicleDot(vehicle, isSelected: true),
          content: _buildVehicleInfoCard(vehicle),
          onConsumeMapTap: _consumeNextMapTapClose,
          onDotTap: () => _toggleVehicleLabel(vehicle.markerId),
          onRecenterRequested: () => _recenterOnPopup(
            vehicle.point,
            isVehicle: true,
          ),
        ),
      );
    }

    return layers;
  }
}
