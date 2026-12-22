import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import '../../../services/live_trip_tracker/live_trip_tracker.dart'
    show RecordedStopTiming;
import '../../../utils/trip_details_utils.dart';
import '../../../widgets/line_badge.dart';
import '../../../widgets/alerts_section.dart';
import '../../../widgets/tables/trip_stop_times_list.dart';
import '../../../models/trip_stop_time.dart';
import 'trip_details_additional_info.dart';
import 'package:terka/theme/app_tokens.dart';

class TripDetailsTableView extends StatelessWidget {
  final Map<String, dynamic> trip;
  final String serviceDay;
  final bool isLiveTrackingActive;
  final int? liveCurrentStopIndex;
  final String? liveNextStopId;
  final bool liveIsAtStop;
  final int? liveDelaySeconds;
  final Map<int, RecordedStopTiming> liveRecordedStopTimings;
  final void Function({
    required String stopId,
    required String stopName,
    required LatLng? initialStopPoint,
  }) onStopTap;

  const TripDetailsTableView({
    super.key,
    required this.trip,
    required this.serviceDay,
    this.isLiveTrackingActive = false,
    this.liveCurrentStopIndex,
    this.liveNextStopId,
    this.liveIsAtStop = false,
    this.liveDelaySeconds,
    this.liveRecordedStopTimings = const {},
    required this.onStopTap,
  });

  @override
  Widget build(BuildContext context) {
    final stopTimes = TripDetailsUtils.stopTimes(trip)
        .map((json) => TripStopTime.fromJson(json))
        .toList();
    final route = TripDetailsUtils.route(trip);
    final rawTripHeadsign = trip['tripHeadsign']?.toString() ?? '-';
    final tripHeadsign = TripDetailsUtils.plainText(rawTripHeadsign);
    final title = TripDetailsUtils.plainText(trip['tripShortName']?.toString() ?? '-');
    final rawLineLabel = route['shortName']?.toString() ?? '-';
    final lineLabel = TripDetailsUtils.plainText(rawLineLabel);
    final lineLabelUsesSpanFont = TripDetailsUtils.containsSpanMarkup(rawLineLabel);
    final routeColor = TripDetailsUtils.hexColor(route['color']?.toString() ?? '0A84FF');
    final routeTextColor = TripDetailsUtils.hexColor(
      route['textColor']?.toString() ?? 'FFFFFF',
    );

    final combinedAlerts = <dynamic>[];
    final seenIds = <String>{};
    if (trip['alerts'] is List) {
      for (final alert in trip['alerts']) {
        if (alert is Map) {
          final id = alert['id']?.toString() ?? '';
          if (id.isEmpty || seenIds.add(id)) {
            combinedAlerts.add(alert);
          }
        }
      }
    }
    if (route['alerts'] is List) {
      for (final alert in route['alerts']) {
        if (alert is Map) {
          final id = alert['id']?.toString() ?? '';
          if (id.isEmpty || seenIds.add(id)) {
            combinedAlerts.add(alert);
          }
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LineBadge(
                    lineLabel: lineLabel,
                    routeColor: routeColor,
                    routeTextColor: routeTextColor,
                    useSpanFont: lineLabelUsesSpanFont,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      title,
                      softWrap: true,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                tripHeadsign,
                softWrap: true,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: AlertsSection(alerts: combinedAlerts),
        ),
        Flexible(
          fit: FlexFit.loose,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TripStopTimesList(
                  stopTimes: stopTimes,
                  serviceDay: serviceDay,
                  isLiveTrackingActive: isLiveTrackingActive,
                  liveCurrentStopIndex: liveCurrentStopIndex,
                  liveNextStopId: liveNextStopId,
                  liveIsAtStop: liveIsAtStop,
                  liveDelaySeconds: liveDelaySeconds,
                  liveRecordedStopTimings: liveRecordedStopTimings,
                  onStopTap: onStopTap,
                ),
                TripDetailsAdditionalInfo(
                  trip: trip,
                  serviceDay: serviceDay,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
