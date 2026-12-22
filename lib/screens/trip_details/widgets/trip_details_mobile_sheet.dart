import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import '../../../services/live_trip_tracker/live_trip_tracker.dart'
    show RecordedStopTiming;
import '../../../utils/trip_details_utils.dart';
import 'package:terka/theme/app_texts.dart';
import '../../../widgets/maps/plan_map_view.dart';
import '../../../widgets/maps/route_map_data.dart';
import '../../../widgets/line_badge.dart';
import '../../../widgets/alerts_section.dart';
import '../../../widgets/tables/trip_stop_times_list.dart';
import '../../../models/trip_stop_time.dart';
import '../../main/widgets/mobile_sheet_scope.dart';
import 'trip_details_additional_info.dart';
import 'package:terka/theme/app_tokens.dart';

class TripDetailsMobileSheet extends StatelessWidget {
  static const double _mobileSheetMinSize = 0.16;
  static const double _mobileSheetInitialSize = 0.24;
  static const double _mobileSheetMaxSize = 0.9;

  final Map<String, dynamic> trip;
  final String tripId;
  final String serviceDay;
  final VoidCallback? onBack;
  final bool isRefreshing;
  final VoidCallback? onRefresh;
  final Widget? liveTrackingBar;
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
  final Widget Function(BuildContext, RouteStopMarker) stopInfoCardBuilder;

  const TripDetailsMobileSheet({
    super.key,
    required this.trip,
    required this.tripId,
    required this.serviceDay,
    this.onBack,
    this.isRefreshing = false,
    this.onRefresh,
    this.liveTrackingBar,
    this.isLiveTrackingActive = false,
    this.liveCurrentStopIndex,
    this.liveNextStopId,
    this.liveIsAtStop = false,
    this.liveDelaySeconds,
    this.liveRecordedStopTimings = const {},
    required this.onStopTap,
    required this.stopInfoCardBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final routeData = TripDetailsUtils.buildTripRouteMapData(trip);
    final route = TripDetailsUtils.route(trip);
    final routeColor = TripDetailsUtils.hexColor(route['color']?.toString() ?? '0A84FF');
    final routeTextColor = TripDetailsUtils.hexColor(
      route['textColor']?.toString() ?? 'FFFFFF',
    );
    final vehicleMarker = TripDetailsUtils.buildTripVehicleMarker(trip, tripId);
    final stopTimes = TripDetailsUtils.stopTimes(trip)
        .map((json) => TripStopTime.fromJson(json))
        .toList();
    final rawTripHeadsign = trip['tripHeadsign']?.toString() ?? '-';
    final tripHeadsign = TripDetailsUtils.plainText(rawTripHeadsign);
    final rawTripShortName = trip['tripShortName']?.toString() ?? '-';
    final tripShortName = TripDetailsUtils.plainText(rawTripShortName);
    final rawLineLabel = route['shortName']?.toString() ?? '-';
    final lineLabel = TripDetailsUtils.plainText(rawLineLabel);
    final lineLabelUsesSpanFont = TripDetailsUtils.containsSpanMarkup(
      rawLineLabel,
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

    final sheetScope = MobileSheetScope.maybeOf(context);
    if (sheetScope != null) {
      return _buildSheetInnerContent(
        context,
        sheetScope.scrollController,
        lineLabel: lineLabel,
        routeColor: routeColor,
        routeTextColor: routeTextColor,
        lineLabelUsesSpanFont: lineLabelUsesSpanFont,
        tripShortName: tripShortName,
        tripHeadsign: tripHeadsign,
        combinedAlerts: combinedAlerts,
        stopTimes: stopTimes,
      );
    }

    final screenHeight = MediaQuery.of(context).size.height;
    final topSafeInset = MediaQuery.of(context).viewPadding.top;
    final controlsBottomInset = screenHeight * _mobileSheetInitialSize + 24;

    return Stack(
      children: [
        Positioned.fill(
          child: PlanMapView(
            routeData: routeData,
            controlsBottomInset: controlsBottomInset,
            fitPadding: EdgeInsets.fromLTRB(
              48,
              topSafeInset + 48,
              48,
              controlsBottomInset + 120,
            ),
            showStopLabels: false,
            useBaseMapStopIcon: true,
            vehicleMarker: vehicleMarker,
            enableVehicleInfoLabelTap: vehicleMarker != null,
            vehicleInfoCardBuilder: vehicleMarker == null
                ? null
                : (context) => TripDetailsUtils.buildVehicleTapInfoCard(
                      trip: trip,
                      routeColor: routeColor,
                      routeTextColor: routeTextColor,
                    ),
            enableStopInfoLabelTap: true,
            stopInfoCardBuilder: stopInfoCardBuilder,
          ),
        ),
        DraggableScrollableSheet(
          initialChildSize: _mobileSheetInitialSize,
          minChildSize: _mobileSheetMinSize,
          maxChildSize: _mobileSheetMaxSize,
          snap: true,
          snapSizes: const [_mobileSheetInitialSize, 0.5, _mobileSheetMaxSize],
          builder: (context, scrollController) {
            final colorScheme = Theme.of(context).colorScheme;
            return ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.getSurface(context).withValues(alpha: 0.84),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                    border: Border.all(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Material(
                    color: AppColors.transparent,
                    child: _buildSheetInnerContent(
                      context,
                      scrollController,
                      lineLabel: lineLabel,
                      routeColor: routeColor,
                      routeTextColor: routeTextColor,
                      lineLabelUsesSpanFont: lineLabelUsesSpanFont,
                      tripShortName: tripShortName,
                      tripHeadsign: tripHeadsign,
                      combinedAlerts: combinedAlerts,
                      stopTimes: stopTimes,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSheetInnerContent(
    BuildContext context,
    ScrollController scrollController, {
    required String lineLabel,
    required Color routeColor,
    required Color routeTextColor,
    required bool lineLabelUsesSpanFont,
    required String tripShortName,
    required String tripHeadsign,
    required List<dynamic> combinedAlerts,
    required List<TripStopTime> stopTimes,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        SingleChildScrollView(
          controller: scrollController,
          physics: const ClampingScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.none,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Center(
                  child: Text(
                    AppTexts.tripSwipeInstruction,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (onBack != null)
                      IconButton(
                        key: const Key('trip_sheet_back_button'),
                        icon: const Icon(Icons.arrow_back),
                        visualDensity: VisualDensity.compact,
                        tooltip: AppTexts.back,
                        onPressed: onBack,
                      ),
                    LineBadge(
                      lineLabel: lineLabel,
                      routeColor: routeColor,
                      routeTextColor: routeTextColor,
                      useSpanFont: lineLabelUsesSpanFont,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        tripShortName,
                        style: Theme.of(context).textTheme.titleMedium,
                        softWrap: true,
                      ),
                    ),
                    if (onRefresh != null)
                      IconButton(
                        icon: isRefreshing
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.refresh_rounded),
                        visualDensity: VisualDensity.compact,
                        tooltip: AppTexts.isHungarian ? 'Frissítés' : 'Refresh',
                        onPressed: isRefreshing ? null : onRefresh,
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
                if (liveTrackingBar != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  liveTrackingBar!,
                ],
                const SizedBox(height: AppSpacing.md),
                AlertsSection(alerts: combinedAlerts),
                const SizedBox(height: AppSpacing.sm),
              ],
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.none,
              AppSpacing.md,
              AppSpacing.xl,
            ),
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
