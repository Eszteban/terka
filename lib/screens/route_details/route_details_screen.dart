import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../controllers/route_details_cubit.dart';
import '../../widgets/layout/screen_header.dart';
import 'package:terka/theme/app_texts.dart';
import '../../utils/stop_details_utils.dart';
import '../../utils/trip_details_utils.dart';
import '../../widgets/line_badge.dart';
import 'widgets/route_trip_card.dart';
import '../../widgets/layout/desktop_sidebar_wrapper.dart';
import '../../utils/layout_provider.dart';
import '../main/widgets/mobile_sheet_scope.dart';
import 'widgets/route_details_mobile_sheet.dart';
import 'package:terka/theme/app_tokens.dart';

class RouteDetailsScreen extends StatelessWidget {
  final String routeId;
  final VoidCallback? onCloseRequested;
  final void Function(String tripId, String serviceDay)? onOpenTripDetailsRequested;

  const RouteDetailsScreen({
    super.key,
    required this.routeId,
    this.onCloseRequested,
    this.onOpenTripDetailsRequested,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop = LayoutProvider.isDesktop(context, breakpoint: 600);
    final view = RouteDetailsView(
      routeId: routeId,
      onCloseRequested: onCloseRequested,
      onOpenTripDetailsRequested: onOpenTripDetailsRequested,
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

class RouteDetailsView extends StatefulWidget {
  final String routeId;
  final VoidCallback? onCloseRequested;
  final void Function(String tripId, String serviceDay)? onOpenTripDetailsRequested;

  const RouteDetailsView({
    super.key,
    required this.routeId,
    this.onCloseRequested,
    this.onOpenTripDetailsRequested,
  });

  @override
  State<RouteDetailsView> createState() => _RouteDetailsViewState();
}

class _RouteDetailsViewState extends State<RouteDetailsView> with RouteAware {
  static const double _desktopBreakpoint = 600;
  bool _isRouteSubscribed = false;

  bool _useMobileMapSheet(BuildContext context) {
    return !LayoutProvider.isDesktop(context, breakpoint: _desktopBreakpoint);
  }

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
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted) {
          context.read<RouteDetailsCubit>().forceRefreshMap();
        }
      });
    }
  }

  String _formatDateForActiveDates(DateTime date) {
    final yyyy = date.year.toString().padLeft(4, '0');
    final mm = date.month.toString().padLeft(2, '0');
    final dd = date.day.toString().padLeft(2, '0');
    return '$yyyy$mm$dd';
  }

  @override
  Widget build(BuildContext context) {
    final todayDateString = _formatDateForActiveDates(StopDetailsUtils.budapestToday());

    return BlocConsumer<RouteDetailsCubit, RouteDetailsState>(
      listener: (context, state) {
        if (state is RouteDetailsError) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppTexts.routeNotFound(widget.routeId))),
          );
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          } else {
            context.go('/');
          }
        }
      },
      builder: (context, state) {
        Widget headerTitleWidget = Text(AppTexts.routeDetailsTitle);
        if (state is RouteDetailsLoaded) {
          final shortName = state.routeData['shortName']?.toString();
          final longName = state.routeData['longName']?.toString();
          
          if (shortName != null && shortName.isNotEmpty) {
            final colorHex = state.routeData['color']?.toString() ?? '0A84FF';
            final textColorHex = state.routeData['textColor']?.toString() ?? 'FFFFFF';
            final plainShortName = TripDetailsUtils.plainText(shortName).trim();
            final useSpanFont = TripDetailsUtils.containsSpanMarkup(shortName);
            
            final badge = LineBadge(
              lineLabel: plainShortName,
              routeColor: StopDetailsUtils.hexColor(colorHex),
              routeTextColor: StopDetailsUtils.hexColor(textColorHex),
              useSpanFont: useSpanFont,
            );
            
            if (longName != null && longName.isNotEmpty) {
              final plainLongName = TripDetailsUtils.plainText(longName).trim();
              headerTitleWidget = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  badge,
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      plainLongName,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              );
            } else {
              headerTitleWidget = badge;
            }
          } else if (longName != null && longName.isNotEmpty) {
            headerTitleWidget = Text(TripDetailsUtils.plainText(longName).trim());
          }
        }

        final useMobileSheet = _useMobileMapSheet(context);
        final onBack = widget.onCloseRequested ??
            () {
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop();
              } else {
                context.go('/');
              }
            };
        void onRefresh() => context.read<RouteDetailsCubit>().refresh();

        if (useMobileSheet) {
          if (state is RouteDetailsLoading) {
            final sheetScope = MobileSheetScope.maybeOf(context);
            if (sheetScope != null) {
              return Column(
                children: [
                  SingleChildScrollView(
                    controller: sheetScope.scrollController,
                    physics: const ClampingScrollPhysics(),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.sm,
                        AppSpacing.md,
                        AppSpacing.sm,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.arrow_back),
                                visualDensity: VisualDensity.compact,
                                tooltip: AppTexts.back,
                                onPressed: onBack,
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Text(
                                  AppTexts.routeDetailsTitle,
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
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back),
                      tooltip: AppTexts.back,
                      onPressed: onBack,
                    ),
                  ),
                ),
              ],
            );
          }
          if (state is RouteDetailsLoaded) {
            return RouteDetailsMobileSheet(
              routeData: state.routeData,
              todayDateString: todayDateString,
              onBack: onBack,
              onRefresh: onRefresh,
              onOpenTripDetailsRequested: widget.onOpenTripDetailsRequested ??
                  (tripId, serviceDay) {
                    final encodedTripId = Uri.encodeComponent(tripId);
                    if (serviceDay.isNotEmpty) {
                      context.push('/trip/$encodedTripId?date=$serviceDay');
                    } else {
                      context.push('/trip/$encodedTripId');
                    }
                  },
            );
          }
          return const SizedBox.shrink();
        }

        return Column(
          children: [
            ScreenHeader(
              title: headerTitleWidget,
              onBack: onBack,
              actions: [
                IconButton(
                  icon: const Icon(Icons.refresh_rounded),
                  tooltip: AppTexts.isHungarian ? 'Frissítés' : 'Refresh',
                  onPressed: onRefresh,
                ),
              ],
            ),
            Flexible(
              child: state is RouteDetailsLoading
                  ? const Center(child: CircularProgressIndicator())
                  : state is RouteDetailsError
                      ? const SizedBox.shrink()
                      : state is RouteDetailsLoaded
                          ? _buildContent(context, state.routeData, todayDateString)
                          : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );
  }

  Widget _buildContent(BuildContext context, Map<String, dynamic> routeData, String todayDateString) {
    final patterns = routeData['patterns'];
    if (patterns is! List || patterns.isEmpty) {
      return Center(
        child: Text(AppTexts.noData),
      );
    }

    final allTrips = <Map<String, dynamic>>[];
    for (final pattern in patterns) {
      if (pattern is Map) {
        final trips = pattern['trips'];
        if (trips is List) {
          allTrips.addAll(trips.whereType<Map<String, dynamic>>());
        }
      }
    }

    if (allTrips.isEmpty) {
      return Center(
        child: Text(AppTexts.noData),
      );
    }

    // Sort trips: first trips with registered/live vehicles, then running today, then the rest.
    allTrips.sort((a, b) {
      final aVehicles = a['vehiclePositions'] as List?;
      final bVehicles = b['vehiclePositions'] as List?;
      final aHasVehicle = aVehicles != null && aVehicles.isNotEmpty;
      final bHasVehicle = bVehicles != null && bVehicles.isNotEmpty;
      if (aHasVehicle && !bHasVehicle) return -1;
      if (!aHasVehicle && bHasVehicle) return 1;

      final aActive = (a['activeDates'] as List?)?.contains(todayDateString) ?? false;
      final bActive = (b['activeDates'] as List?)?.contains(todayDateString) ?? false;
      if (aActive && !bActive) return -1;
      if (!aActive && bActive) return 1;

      final aName = a['tripShortName']?.toString() ?? a['tripHeadsign']?.toString() ?? '';
      final bName = b['tripShortName']?.toString() ?? b['tripHeadsign']?.toString() ?? '';
      return aName.compareTo(bName);
    });

    return ListView.builder(
      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xl),
      itemCount: allTrips.length,
      shrinkWrap: true,
      itemBuilder: (context, index) {
        final trip = allTrips[index];
        final activeDates = trip['activeDates'] as List?;
        final runsToday = activeDates?.contains(todayDateString) ?? false;

        return RouteTripCard(
          trip: trip,
          runsToday: runsToday,
          onTap: () {
            final tripId = trip['gtfsId']?.toString();
            if (tripId == null) return;

            final serviceDay = runsToday ? todayDateString : (activeDates?.isNotEmpty == true ? activeDates!.first.toString() : '');
            
            if (widget.onOpenTripDetailsRequested != null) {
              widget.onOpenTripDetailsRequested!(tripId, serviceDay);
            } else {
              final encodedTripId = Uri.encodeComponent(tripId);
              if (serviceDay.isNotEmpty) {
                context.push('/trip/$encodedTripId?date=$serviceDay');
              } else {
                context.push('/trip/$encodedTripId');
              }
            }
          },
        );
      },
    );
  }
}
