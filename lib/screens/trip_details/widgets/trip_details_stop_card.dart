import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../injection_container.dart';
import '../../../models/trip_stop_quick_info.dart';
import '../../../repositories/transit_repository.dart';
import '../../../widgets/maps/route_map_data.dart';
import '../../../widgets/maps/stop_info_card.dart';

class TripDetailsStopCard extends StatefulWidget {
  final RouteStopMarker stop;
  final void Function({
    required String stopId,
    required String stopName,
    required LatLng? initialStopPoint,
  }) onOpenStopDetails;

  const TripDetailsStopCard({
    super.key,
    required this.stop,
    required this.onOpenStopDetails,
  });

  @override
  State<TripDetailsStopCard> createState() => _TripDetailsStopCardState();
}

class _TripDetailsStopCardState extends State<TripDetailsStopCard> {
  final TransitRepository _transitRepository = sl<TransitRepository>();
  TripStopQuickInfo? _selectedStopQuickInfo;
  bool _isLoadingSelectedStopQuickInfo = false;
  String? _selectedStopQuickInfoStopId;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  @override
  void didUpdateWidget(covariant TripDetailsStopCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.stop.stopId != oldWidget.stop.stopId) {
      _loadInfo();
    }
  }

  Future<void> _loadInfo() async {
    final stopId = widget.stop.stopId?.trim() ?? '';
    final fallbackName = widget.stop.label;
    if (stopId.isEmpty) return;

    setState(() {
      _isLoadingSelectedStopQuickInfo = true;
      _selectedStopQuickInfoStopId = stopId;
      _selectedStopQuickInfo = null;
    });

    try {
      final info = await _transitRepository.fetchStopQuickInfo(
        stopId: stopId,
        fallbackName: fallbackName,
      );

      if (!mounted || _selectedStopQuickInfoStopId != stopId) {
        return;
      }

      setState(() {
        _isLoadingSelectedStopQuickInfo = false;
        _selectedStopQuickInfo = info ??
            TripStopQuickInfo(
              stopId: stopId,
              stopName: fallbackName,
              lines: const [],
            );
      });
    } catch (_) {
      if (!mounted || _selectedStopQuickInfoStopId != stopId) {
        return;
      }
      setState(() {
        _isLoadingSelectedStopQuickInfo = false;
        _selectedStopQuickInfo = TripStopQuickInfo(
          stopId: stopId,
          stopName: fallbackName,
          lines: const [],
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final stopId = widget.stop.stopId?.trim() ?? '';
    final stopName = _selectedStopQuickInfo?.stopName.trim().isNotEmpty == true
        ? _selectedStopQuickInfo!.stopName.trim()
        : widget.stop.label;

    return StopInfoCard(
      stopName: stopName,
      lines: _selectedStopQuickInfo?.lines ?? const <TripStopQuickRoute>[],
      upcomingDepartures: _selectedStopQuickInfo?.upcomingDepartures ??
          const <TripStopQuickDeparture>[],
      isLoading: _isLoadingSelectedStopQuickInfo && stopId.isNotEmpty,
      onTap: stopId.isEmpty
          ? null
          : () {
              widget.onOpenStopDetails(
                stopId: stopId,
                stopName: stopName,
                initialStopPoint: widget.stop.point,
              );
            },
    );
  }
}
