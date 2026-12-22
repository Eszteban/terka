import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../controllers/stop_details_cubit.dart';
import '../../utils/stop_details_utils.dart';
import '../../widgets/layout/desktop_sidebar_wrapper.dart';
import '../../widgets/layout/screen_header.dart';
import 'package:terka/theme/app_texts.dart';
import '../../utils/layout_provider.dart';
import '../main/widgets/mobile_sheet_scope.dart';

import 'widgets/stop_details_mobile_sheet.dart';
import 'widgets/stop_details_tabs.dart';

class StopDetailsScreen extends StatelessWidget {
  static const double desktopBreakpoint = 600;

  final String stopId;
  final String? initialStopName;
  final LatLng? initialStopPoint;
  final List<String>? groupedStopIds;
  final VoidCallback? onCloseRequested;
  final void Function(String stopName, LatLng stopPoint, [String? stopId])? onPlanRouteToStop;
  final bool closeAfterOpenTripRequest;

  const StopDetailsScreen({
    super.key,
    required this.stopId,
    this.initialStopName,
    this.initialStopPoint,
    this.groupedStopIds,
    this.onCloseRequested,
    this.onPlanRouteToStop,
    this.closeAfterOpenTripRequest = true,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop = LayoutProvider.isDesktop(context, breakpoint: 600);
    final view = StopDetailsView(
      stopId: stopId,
      initialStopName: initialStopName,
      initialStopPoint: initialStopPoint,
      onCloseRequested: onCloseRequested,
      onPlanRouteToStop: onPlanRouteToStop,
    );

    if (isDesktop) {
      return DesktopSidebarWrapper(child: SafeArea(child: view));
    }
    if (MobileSheetScope.maybeOf(context) != null) {
      return Material(type: MaterialType.transparency, child: view);
    }
    return Scaffold(body: view);
  }
}

class StopDetailsView extends StatefulWidget {
  final String stopId;
  final String? initialStopName;
  final LatLng? initialStopPoint;
  final VoidCallback? onCloseRequested;
  final void Function(String stopName, LatLng stopPoint, [String? stopId])? onPlanRouteToStop;

  const StopDetailsView({
    super.key,
    required this.stopId,
    this.initialStopName,
    this.initialStopPoint,
    this.onCloseRequested,
    this.onPlanRouteToStop,
  });

  @override
  State<StopDetailsView> createState() => _StopDetailsViewState();
}

class _StopDetailsViewState extends State<StopDetailsView> with RouteAware {
  static const String _spanFontFamily = 'MNR2007';
  static const double _spanFontScale = 28 / 16;
  bool _isRouteSubscribed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isRouteSubscribed) {
      final modalRoute = ModalRoute.of(context);
      if (modalRoute != null) {
        AppRouter.routeObserver.subscribe(this, modalRoute);
        _isRouteSubscribed = true;
      }
    }
  }

  @override
  void dispose() {
    if (_isRouteSubscribed) {
      AppRouter.routeObserver.unsubscribe(this);
      _isRouteSubscribed = false;
    }
    super.dispose();
  }

  @override
  void didPopNext() {
    if (mounted) {
      context.read<StopDetailsCubit>().forceRefreshMap();
    }
  }

  @override
  void didPushNext() {
    if (mounted) {
      context.read<StopDetailsCubit>().clearMapHighlight();
    }
  }



  Future<void> _pickDate(DateTime selectedDate) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(selectedDate.year, selectedDate.month, selectedDate.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (!mounted || picked == null) {
      return;
    }

    final normalized = DateTime.utc(picked.year, picked.month, picked.day);
    if (_isSameDate(selectedDate, normalized)) {
      return;
    }

    if (mounted) {
      context.read<StopDetailsCubit>().changeDate(normalized);
    }
  }

  bool _isSameDate(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  bool _isOnSelectedDate(Map<String, dynamic> departure, DateTime selectedDate) {
    final occurrence = StopDetailsUtils.resolveDepartureInstant(
      serviceDay: StopDetailsUtils.asNum(departure['serviceDay']),
      secondsOfDay: StopDetailsUtils.eventSecondsOfDay(departure),
    );
    if (occurrence == null) {
      return false;
    }
    final occurrenceBudapest = StopDetailsUtils.toBudapestTime(occurrence);
    return occurrenceBudapest.year == selectedDate.year &&
        occurrenceBudapest.month == selectedDate.month &&
        occurrenceBudapest.day == selectedDate.day;
  }

  void _handleBack(BuildContext context) {
    if (widget.onCloseRequested != null) {
      widget.onCloseRequested!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      context.go('/');
    }
  }

  void _handlePlanRouteToStop(
    BuildContext context,
    StopDetailsState state,
    String stopName,
  ) {
    if (widget.onPlanRouteToStop == null) return;
    final lat = state is StopDetailsLoaded
        ? StopDetailsUtils.asNum(state.stop['lat'])?.toDouble()
        : null;
    final lon = state is StopDetailsLoaded
        ? StopDetailsUtils.asNum(state.stop['lon'])?.toDouble()
        : null;
    final finalLat = lat ?? widget.initialStopPoint?.latitude;
    final finalLon = lon ?? widget.initialStopPoint?.longitude;

    if (finalLat != null && finalLon != null) {
      widget.onPlanRouteToStop!(
        stopName,
        LatLng(finalLat, finalLon),
        widget.stopId,
      );
      if (widget.onCloseRequested == null && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = !LayoutProvider.isDesktop(
      context,
      breakpoint: StopDetailsScreen.desktopBreakpoint,
    );

    return BlocConsumer<StopDetailsCubit, StopDetailsState>(
      listener: (context, state) {
        if (state is StopDetailsLoaded && state.refreshError != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppTexts.stopErrorUpdate(state.refreshError!))),
          );
        } else if (state is StopDetailsError) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppTexts.stopNotFound(widget.stopId))),
          );
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          } else {
            context.go('/');
          }
        }
      },
      builder: (context, state) {
        String stopName = widget.initialStopName?.trim().isNotEmpty == true
            ? widget.initialStopName!.trim()
            : AppTexts.stopDetailsLabel;
        bool stopNameUsesSpanFont = false;

        if (state is StopDetailsLoaded) {
          final rawStopName = state.stop['name']?.toString().trim().isNotEmpty == true
              ? state.stop['name'].toString()
              : stopName;
          stopName = StopDetailsUtils.plainText(rawStopName);
          stopNameUsesSpanFont = StopDetailsUtils.containsSpanMarkup(rawStopName);
        }

        final isRefreshing = state is StopDetailsLoaded && state.isRefreshing;

        if (isMobile) {
          return _buildBody(
            context,
            state,
            stopName: stopName,
            stopNameUsesSpanFont: stopNameUsesSpanFont,
            isRefreshing: isRefreshing,
          );
        }

        return Column(
          children: [
            ScreenHeader(
              title: Text(
                stopName,
                style: TextStyle(
                  fontFamily: stopNameUsesSpanFont ? _spanFontFamily : null,
                  fontSize: stopNameUsesSpanFont ? 20 * _spanFontScale : null,
                  leadingDistribution: stopNameUsesSpanFont ? TextLeadingDistribution.even : null,
                ),
              ),
              onBack: () => _handleBack(context),
              actions: [
                if (widget.onPlanRouteToStop != null)
                  IconButton(
                    icon: const Icon(Icons.directions),
                    tooltip: AppTexts.isHungarian ? 'Útvonaltervezés ide' : 'Plan route here',
                    onPressed: () =>
                        _handlePlanRouteToStop(context, state, stopName),
                  ),
                IconButton(
                  icon: isRefreshing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded),
                  tooltip: AppTexts.isHungarian ? 'Frissítés' : 'Refresh',
                  onPressed: isRefreshing
                      ? null
                      : () => context.read<StopDetailsCubit>().refresh(),
                ),
              ],
            ),
            Flexible(
              child: _buildBody(
                context,
                state,
                stopName: stopName,
                stopNameUsesSpanFont: stopNameUsesSpanFont,
                isRefreshing: isRefreshing,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    StopDetailsState state, {
    required String stopName,
    required bool stopNameUsesSpanFont,
    required bool isRefreshing,
  }) {
    final isMobile = !LayoutProvider.isDesktop(
      context,
      breakpoint: StopDetailsScreen.desktopBreakpoint,
    );

    if (state is StopDetailsLoading) {
      if (isMobile) {
        final sheetScope = MobileSheetScope.maybeOf(context);
        if (sheetScope != null) {
          return Column(
            children: [
              SingleChildScrollView(
                controller: sheetScope.scrollController,
                physics: const ClampingScrollPhysics(),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.outlineVariant,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back),
                            visualDensity: VisualDensity.compact,
                            tooltip: AppTexts.back,
                            onPressed: () => _handleBack(context),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              stopName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const Expanded(
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
          );
        }
        return Stack(
          children: [
            const Center(child: CircularProgressIndicator()),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8.0),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: AppTexts.back,
                  onPressed: () => _handleBack(context),
                ),
              ),
            ),
          ],
        );
      }
      return const Center(child: CircularProgressIndicator());
    }

    if (state is StopDetailsError) {
      return const SizedBox.shrink();
    }

    if (state is StopDetailsLoaded) {
      final stop = state.stop;
      final now = DateTime.now();
      final isTodayView = StopDetailsUtils.isSameBudapestDay(state.selectedDate, now);
      
      final allDepartures = StopDetailsUtils.departures(stop).where((d) => _isOnSelectedDate(d, state.selectedDate));
      final departures = (state.selectedLines.isEmpty
          ? allDepartures
          : allDepartures.where((d) {
              final trip = d['trip'];
              final route = trip is Map ? trip['route'] : null;
              final rawRouteShortName =
                  route is Map ? (route['shortName']?.toString() ?? '-') : '-';
              final routeShortName = StopDetailsUtils.plainText(rawRouteShortName);
              return state.selectedLines.contains(routeShortName);
            })).toList();
            
      final hasPast = isTodayView &&
          departures.any((d) => StopDetailsUtils.isPastDeparture(d, now));
      final arrivals = departures.where(StopDetailsUtils.isArrivalEntry).toList();
      final departuresOnly =
          departures.where(StopDetailsUtils.isDepartureEntry).toList();
      final hidePastInToday = isTodayView && !state.showPastDepartures;
      
      final visibleArrivals = hidePastInToday
          ? arrivals
              .where((d) => !StopDetailsUtils.isPastDeparture(d, now))
              .toList()
          : arrivals;
      final visibleDepartures = hidePastInToday
          ? departuresOnly
              .where((d) => !StopDetailsUtils.isPastDeparture(d, now))
              .toList()
          : departuresOnly;

      if (isMobile) {
        return StopDetailsMobileSheet(
          stop: stop,
          initialStopPoint: widget.initialStopPoint,
          initialStopName: widget.initialStopName,
          stopName: stopName,
          stopNameUsesSpanFont: stopNameUsesSpanFont,
          onBack: () => _handleBack(context),
          isRefreshing: isRefreshing,
          onRefresh: () => context.read<StopDetailsCubit>().refresh(),
          onPlanRouteToStop: widget.onPlanRouteToStop != null
              ? () => _handlePlanRouteToStop(context, state, stopName)
              : null,
          now: now,
          hasPast: hasPast,
          visibleArrivals: visibleArrivals,
          visibleDepartures: visibleDepartures,
          selectedDate: state.selectedDate,
          showPastDepartures: state.showPastDepartures,
          selectedLines: state.selectedLines,
          uniqueLines: state.uniqueLines,
          onLineSelected: (line, selected) {
            context.read<StopDetailsCubit>().toggleLine(line, selected);
          },
          onClearLineSelection: () {
            context.read<StopDetailsCubit>().clearSelectedLines();
          },
          onPickDate: () => _pickDate(state.selectedDate),
          onTogglePastDepartures: () {
            context.read<StopDetailsCubit>().toggleShowPastDepartures();
          },
          onStepSelectedDate: (dayDelta) {
            context.read<StopDetailsCubit>().stepSelectedDate(dayDelta);
          },
          onGoToToday: () {
            context.read<StopDetailsCubit>().goToToday();
          },
          onOpenTripDetails: ({required tripId, required serviceDay}) {
            if (widget.onCloseRequested == null && Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
            final encodedTripId = Uri.encodeComponent(tripId);
            context.push('/trip/$encodedTripId?date=$serviceDay');
          },
        );
      }

      return StopDetailsTabs(
        now: now,
        hasPast: hasPast,
        visibleArrivals: visibleArrivals,
        visibleDepartures: visibleDepartures,
        selectedDate: state.selectedDate,
        showPastDepartures: state.showPastDepartures,
        stop: stop,
        selectedLines: state.selectedLines,
        uniqueLines: state.uniqueLines,
        onLineSelected: (line, selected) {
          context.read<StopDetailsCubit>().toggleLine(line, selected);
        },
        onClearLineSelection: () {
          context.read<StopDetailsCubit>().clearSelectedLines();
        },
        onPickDate: () => _pickDate(state.selectedDate),
        onTogglePastDepartures: () {
          context.read<StopDetailsCubit>().toggleShowPastDepartures();
        },
        onStepSelectedDate: (dayDelta) {
          context.read<StopDetailsCubit>().stepSelectedDate(dayDelta);
        },
        onGoToToday: () {
          context.read<StopDetailsCubit>().goToToday();
        },
        onOpenTripDetails: ({required tripId, required serviceDay}) {
          if (widget.onCloseRequested == null && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          }
          final encodedTripId = Uri.encodeComponent(tripId);
          context.push('/trip/$encodedTripId?date=$serviceDay');
        },
      );
    }
    
    return const SizedBox.shrink();
  }
}
