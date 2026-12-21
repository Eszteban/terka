part of 'map_view.dart';

extension _MapViewInitialization on _MapViewState {
  Future<void> _loadLastLocation() async {
    final prefs = await SharedPreferences.getInstance();
    final lat = prefs.getDouble(_MapViewState._lastLatKey);
    final lon = prefs.getDouble(_MapViewState._lastLonKey);
    final zoom = prefs.getDouble(_MapViewState._lastZoomKey);
    if (lat != null && lon != null) {
      _lastStoredLocation = LatLng(lat, lon);
      if (zoom != null) {
        _lastStoredZoom = zoom;
      }
    }
  }

  Future<void> _saveLastLocation(double lat, double lon, [double? zoom]) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_MapViewState._lastLatKey, lat);
    await prefs.setDouble(_MapViewState._lastLonKey, lon);
    if (zoom != null) {
      await prefs.setDouble(_MapViewState._lastZoomKey, zoom);
    }
  }

  Future<void> _tryInitialGpsFocus() async {
    if (!_isMapReady || _MapViewState._didTryInitialGpsFocus) {
      return;
    }
    _MapViewState._didTryInitialGpsFocus = true;

    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      if (_lastStoredLocation != null && _isMapReady) {
        _animateCameraTo(
          _lastStoredLocation!,
          targetZoom: _lastStoredZoom ?? _MapViewState._initialGpsZoom,
          duration: const Duration(milliseconds: 450),
        );
      }
      return;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      if (_lastStoredLocation != null && _isMapReady) {
        _animateCameraTo(
          _lastStoredLocation!,
          targetZoom: _lastStoredZoom ?? _MapViewState._initialGpsZoom,
          duration: const Duration(milliseconds: 450),
        );
      }
      return;
    }

    _startPositionTracking();

    final lastKnown = await Geolocator.getLastKnownPosition();
    if (lastKnown != null) {
      if (!mounted) {
        return;
      }
      await _saveLastLocation(
        lastKnown.latitude,
        lastKnown.longitude,
        _MapViewState._initialGpsZoom,
      );
      if (_isMapReady) {
        _animateCameraTo(
          LatLng(lastKnown.latitude, lastKnown.longitude),
          targetZoom: _MapViewState._initialGpsZoom,
          duration: const Duration(milliseconds: 450),
        );
        _scheduleVehicleRefresh();
      }
      return;
    }

    try {
      final current = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 4),
        ),
      );
      if (!mounted) {
        return;
      }
      await _saveLastLocation(
        current.latitude,
        current.longitude,
        _MapViewState._initialGpsZoom,
      );
      if (_isMapReady) {
        _animateCameraTo(
          LatLng(current.latitude, current.longitude),
          targetZoom: _MapViewState._initialGpsZoom,
          duration: const Duration(milliseconds: 450),
        );
        _scheduleVehicleRefresh();
      }
    } catch (_) {
      if (_lastStoredLocation != null && _isMapReady) {
        _animateCameraTo(
          _lastStoredLocation!,
          targetZoom: _lastStoredZoom ?? _MapViewState._initialGpsZoom,
          duration: const Duration(milliseconds: 450),
        );
      }
      // Fallback to default map center when quick GPS lookup fails.
    }
  }

  void _startPositionTracking() async {
    if (_positionSubscription != null) return;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return;
      }

      final lastKnown = await Geolocator.getLastKnownPosition();
      if (!mounted) return;
      if (lastKnown != null && _currentPosition == null) {
        refreshState(() {
          _currentPosition = lastKnown;
        });
      }

      _positionSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 3,
        ),
      ).listen(
        (Position position) {
          refreshState(() {
            _currentPosition = position;
          });
        },
        onError: (error) {
          debugPrint('[Map Debug] Position stream error: $error');
        },
      );
    } catch (e) {
      debugPrint('[Map Debug] Error starting position tracking: $e');
    }
  }
}
