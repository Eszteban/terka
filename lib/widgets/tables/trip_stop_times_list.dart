import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import '../../services/live_trip_tracker/live_trip_tracker.dart'
    show RecordedStopTiming;
import '../../utils/trip_details_utils.dart';
import 'package:terka/theme/app_texts.dart';
import '../realtime_time_text.dart';
import '../alerts_section.dart';
import '../../models/trip_stop_time.dart';
import 'package:terka/theme/app_tokens.dart';

class TripStopTimesList extends StatefulWidget {
  final List<TripStopTime> stopTimes;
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

  const TripStopTimesList({
    super.key,
    required this.stopTimes,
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
  State<TripStopTimesList> createState() => _TripStopTimesListState();
}

class _TripStopTimesListState extends State<TripStopTimesList> {
  bool _showAllPassedStops = false;
  final Set<int> _expandedAlertIndices = <int>{};

  RecordedStopTiming? _findRecordedTiming(int originalIndex, String stopId) {
    final byIndex = widget.liveRecordedStopTimings[originalIndex];
    if (byIndex != null && (stopId.isEmpty || byIndex.stopId == stopId)) {
      return byIndex;
    }
    if (stopId.isNotEmpty) {
      for (final timing in widget.liveRecordedStopTimings.values) {
        if (timing.stopId == stopId) return timing;
      }
    }
    return byIndex;
  }

  @override
  Widget build(BuildContext context) {
    int lastPassedIndex = -1;
    for (int i = 0; i < widget.stopTimes.length; i++) {
      if (TripDetailsUtils.isPassedStop(widget.stopTimes[i], widget.serviceDay)) {
        lastPassedIndex = i;
      }
    }

    int effectiveLastPassedIndex = lastPassedIndex;
    if (widget.isLiveTrackingActive &&
        widget.liveCurrentStopIndex != null &&
        widget.liveCurrentStopIndex! >= 0 &&
        effectiveLastPassedIndex > widget.liveCurrentStopIndex!) {
      effectiveLastPassedIndex =
          math.min(effectiveLastPassedIndex, widget.liveCurrentStopIndex!);
    }

    final hasEarlierPassedStops = effectiveLastPassedIndex >= 1;
    final hiddenCount = effectiveLastPassedIndex;
    final startOffset =
        (!hasEarlierPassedStops || _showAllPassedStops) ? 0 : effectiveLastPassedIndex;
    final visibleStopTimes = startOffset == 0
        ? widget.stopTimes
        : widget.stopTimes.sublist(startOffset);

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasEarlierPassedStops)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
            child: InkWell(
              onTap: () {
                setState(() {
                  _showAllPassedStops = !_showAllPassedStops;
                });
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _showAllPassedStops ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 20,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      _showAllPassedStops
                          ? AppTexts.tripHidePassedStops
                          : AppTexts.tripShowPassedStops(hiddenCount),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      AppTexts.tripStopColumn,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    AppTexts.stopTimeLabel,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            ...visibleStopTimes.asMap().entries.map((entry) {
              final originalIndex = startOffset + entry.key;
              final stopTime = entry.value;
              final stop = stopTime.stop;
              final stopName = TripDetailsUtils.plainText(stop.name);
              final stopId = stop.id;
              final platformCode = stop.platformCode;

              final hasLiveIndex = widget.isLiveTrackingActive &&
                  widget.liveCurrentStopIndex != null &&
                  widget.liveCurrentStopIndex! >= 0;

              // Single active highlight: current stop while stopped in its geofence,
              // otherwise only the upcoming next stop while in transit.
              final isHighlightedAtStop = hasLiveIndex &&
                  widget.liveIsAtStop &&
                  originalIndex == widget.liveCurrentStopIndex;

              final isHighlightedNextStop = widget.isLiveTrackingActive &&
                  !widget.liveIsAtStop &&
                  ((widget.liveNextStopId != null &&
                          widget.liveNextStopId!.isNotEmpty &&
                          stopId == widget.liveNextStopId) ||
                      (hasLiveIndex &&
                          originalIndex == widget.liveCurrentStopIndex! + 1));

              final isHighlighted =
                  isHighlightedAtStop || isHighlightedNextStop;

              final passedStop = hasLiveIndex
                  ? originalIndex < widget.liveCurrentStopIndex!
                  : TripDetailsUtils.isPassedStop(stopTime, widget.serviceDay);

              final alertsList = stop.alerts;
              final hasAlerts = alertsList != null && alertsList.any((a) {
                if (a is! Map) return false;
                final header = a['alertHeaderText']?.toString().trim() ?? '';
                final desc = a['alertDescriptionText']?.toString().trim() ?? '';
                return header.isNotEmpty || desc.isNotEmpty;
              });
              final isAlertExpanded =
                  hasAlerts && _expandedAlertIndices.contains(originalIndex);

              final LatLng? point = (stop.lat != null && stop.lon != null)
                  ? LatLng(stop.lat!, stop.lon!)
                  : null;

              final scheduledArr = stopTime.scheduledArrival;
              final scheduledDep = stopTime.scheduledDeparture;

              int? arrDelay = stopTime.arrivalDelay;
              int? depDelay = stopTime.departureDelay;
              int? realtimeArr = (scheduledArr != null && arrDelay != null)
                  ? scheduledArr + arrDelay
                  : stopTime.realtimeArrival;
              int? realtimeDep = (scheduledDep != null && depDelay != null)
                  ? scheduledDep + depDelay
                  : stopTime.realtimeDeparture;
              bool isRealtime = stopTime.isRealtime;

              if (widget.isLiveTrackingActive) {
                final recorded = _findRecordedTiming(originalIndex, stopId);
                if (recorded != null) {
                  if (recorded.arrivalDelaySeconds != null &&
                      scheduledArr != null) {
                    arrDelay = recorded.arrivalDelaySeconds;
                    realtimeArr = scheduledArr + arrDelay!;
                    isRealtime = true;
                  }
                  if (recorded.departureDelaySeconds != null &&
                      scheduledDep != null) {
                    depDelay = recorded.departureDelaySeconds;
                    realtimeDep = scheduledDep + depDelay!;
                    isRealtime = true;
                  }
                } else if (hasLiveIndex &&
                    originalIndex > widget.liveCurrentStopIndex! &&
                    widget.liveDelaySeconds != null) {
                  final liveDelay = widget.liveDelaySeconds!;
                  if (scheduledArr != null) {
                    arrDelay = liveDelay;
                    realtimeArr = scheduledArr + liveDelay;
                    isRealtime = true;
                  }
                  if (scheduledDep != null) {
                    depDelay = liveDelay;
                    realtimeDep = scheduledDep + liveDelay;
                    isRealtime = true;
                  }
                }
              }

              final isSameTime =
                  realtimeArr != null &&
                  realtimeDep != null &&
                  realtimeArr == realtimeDep &&
                  scheduledArr == scheduledDep;

              final String? customTooltipMsg = (scheduledArr != null && scheduledDep != null && scheduledArr != scheduledDep)
                  ? AppTexts.tripScheduledTimeRange(
                      TripDetailsUtils.formatEpoch(scheduledArr, widget.serviceDay),
                      TripDetailsUtils.formatEpoch(scheduledDep, widget.serviceDay),
                    )
                  : null;

              final String? restrictionText = stopTime.pickupType?.toUpperCase() == 'NONE'
                  ? AppTexts.alightingOnly
                  : stopTime.dropoffType?.toUpperCase() == 'NONE'
                      ? AppTexts.boardingOnly
                      : null;

              Widget timeCell;
              if (realtimeArr == null && realtimeDep == null) {
                timeCell = const Text('-');
              } else if (realtimeArr == null) {
                timeCell = RealtimeTimeText(
                  scheduled: scheduledDep,
                  realtime: realtimeDep,
                  delay: depDelay,
                  isRealtime: isRealtime,
                  passedStop: passedStop,
                  serviceDay: widget.serviceDay,
                  tooltipType: 'departure',
                  customTooltip: customTooltipMsg,
                );
              } else if (realtimeDep == null) {
                timeCell = RealtimeTimeText(
                  scheduled: scheduledArr,
                  realtime: realtimeArr,
                  delay: arrDelay,
                  isRealtime: isRealtime,
                  passedStop: passedStop,
                  serviceDay: widget.serviceDay,
                  tooltipType: 'alignment',
                  customTooltip: customTooltipMsg,
                );
              } else if (isSameTime) {
                timeCell = RealtimeTimeText(
                  scheduled: scheduledDep,
                  realtime: realtimeDep,
                  delay: depDelay,
                  isRealtime: isRealtime,
                  passedStop: passedStop,
                  serviceDay: widget.serviceDay,
                  customTooltip: customTooltipMsg,
                );
              } else {
                timeCell = Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RealtimeTimeText(
                      scheduled: scheduledArr,
                      realtime: realtimeArr,
                      delay: arrDelay,
                      isRealtime: isRealtime,
                      passedStop: passedStop,
                      serviceDay: widget.serviceDay,
                      suffix: '-',
                      tooltipType: 'arrival',
                      customTooltip: customTooltipMsg,
                    ),
                    const SizedBox(height: AppSpacing.none),
                    RealtimeTimeText(
                      scheduled: scheduledDep,
                      realtime: realtimeDep,
                      delay: depDelay,
                      isRealtime: isRealtime,
                      passedStop: passedStop,
                      serviceDay: widget.serviceDay,
                      suffix: '',
                      tooltipType: 'departure',
                      customTooltip: customTooltipMsg,
                    ),
                  ],
                );
              }

              final stopNameStyle = TextStyle(
                decoration: stopId.isNotEmpty
                    ? TextDecoration.underline
                    : TextDecoration.none,
                fontWeight: isHighlighted ? FontWeight.bold : FontWeight.normal,
                color: isHighlighted ? colorScheme.primary : null,
              );

              final liveIcon = isHighlightedAtStop
                  ? Padding(
                      padding: const EdgeInsets.only(right: AppSpacing.xs),
                      child: Icon(
                        Icons.place_rounded,
                        size: 16,
                        color: colorScheme.primary,
                      ),
                    )
                  : isHighlightedNextStop
                      ? Padding(
                          padding: const EdgeInsets.only(right: AppSpacing.xs),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 15,
                            color: colorScheme.primary,
                          ),
                        )
                      : null;

              final labelRow = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ?liveIcon,
                  Flexible(
                    child: Text(
                      stopName,
                      style: stopNameStyle,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (platformCode.isNotEmpty) ...[
                    const SizedBox(width: AppSpacing.xs),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                        vertical: AppSpacing.none,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        platformCode,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ],
              );

              final stopWidget = stopId.isNotEmpty
                  ? InkWell(
                      onTap: () => widget.onStopTap(
                        stopId: stopId,
                        stopName: stopName,
                        initialStopPoint: point,
                      ),
                      child: labelRow,
                    )
                  : labelRow;

              final contentWidget = restrictionText != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        stopWidget,
                        const SizedBox(height: AppSpacing.none),
                        Text(
                          restrictionText,
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  : stopWidget;

              final rowBgColor = isHighlighted
                  ? colorScheme.primaryContainer.withValues(alpha: 0.35)
                  : isAlertExpanded
                      ? AppColors.orange.withValues(alpha: 0.06)
                      : AppColors.transparent;

              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: rowBgColor,
                  border: Border(
                    bottom: BorderSide(
                      color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                        child: Row(
                          children: [
                            Expanded(child: contentWidget),
                            if (hasAlerts) ...[
                              const SizedBox(width: AppSpacing.xs),
                              Material(
                                color: isAlertExpanded
                                    ? AppColors.orange.withValues(alpha: 0.16)
                                    : AppColors.transparent,
                                borderRadius: BorderRadius.circular(999),
                                child: InkWell(
                                  key: Key('stop_alert_toggle_$originalIndex'),
                                  borderRadius: BorderRadius.circular(999),
                                  onTap: () {
                                    setState(() {
                                      if (isAlertExpanded) {
                                        _expandedAlertIndices.remove(originalIndex);
                                      } else {
                                        _expandedAlertIndices.add(originalIndex);
                                      }
                                    });
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 4,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.warning_amber_rounded,
                                          color: AppColors.orange,
                                          size: 18,
                                        ),
                                        Icon(
                                          isAlertExpanded
                                              ? Icons.expand_less_rounded
                                              : Icons.expand_more_rounded,
                                          color: AppColors.orange,
                                          size: 16,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(width: AppSpacing.sm),
                            Align(
                              alignment: Alignment.centerRight,
                              child: timeCell,
                            ),
                          ],
                        ),
                      ),
                    ),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: isAlertExpanded && hasAlerts
                          ? Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.md,
                                0,
                                AppSpacing.md,
                                AppSpacing.sm,
                              ),
                              child: AlertsSection(
                                alerts: alertsList,
                                inline: true,
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ],
    );
  }
}
