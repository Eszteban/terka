import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../app.dart' show forceTabletLayout;
import '../../core/router/app_router.dart';
import '../../widgets/layout/desktop_sidebar_wrapper.dart';
import '../../controllers/trip_details_cubit.dart';
import '../main/widgets/mobile_sheet_scope.dart';
import 'widgets/trip_details_mobile_sheet.dart';
import 'package:terka/theme/app_texts.dart';
import '../../utils/layout_provider.dart';
import 'widgets/trip_details_table_view.dart';
import 'widgets/trip_details_stop_card.dart';
import 'widgets/trip_live_tracking_bar.dart';
import 'package:terka/theme/app_tokens.dart';

class TripDetailsScreen extends StatelessWidget {
  final String tripId;
  final String serviceDay;
  final VoidCallback? onCloseRequested;
  final void Function(String stopId, String stopName)? onOpenStopDetailsRequested;

  const TripDetailsScreen({
    super.key,
    required this.tripId,
    required this.serviceDay,
    this.onCloseRequested,
    this.onOpenStopDetailsRequested,
  });

  @override
  Widget build(BuildContext context) {
    final isDesktop = LayoutProvider.isDesktop(context, breakpoint: 600);
    final view = TripDetailsView(
      tripId: tripId,
      serviceDay: serviceDay,
      onCloseRequested: onCloseRequested,
      onOpenStopDetailsRequested: onOpenStopDetailsRequested,
    );

    if (isDesktop) {
      return DesktopSidebarWrapper(child: SafeArea(bottom: false, child: view));
    }
    if (MobileSheetScope.maybeOf(context) != null) {
      return Material(type: MaterialType.transparency, child: view);
    }
    return Scaffold(body: view);
  }
}

class TripDetailsView extends StatefulWidget {
  final String tripId;
  final String serviceDay;
  final VoidCallback? onCloseRequested;
  final void Function(String stopId, String stopName)? onOpenStopDetailsRequested;

  const TripDetailsView({
    super.key,
    required this.tripId,
    required this.serviceDay,
    this.onCloseRequested,
    this.onOpenStopDetailsRequested,
  });

  @override
  State<TripDetailsView> createState() => _TripDetailsViewState();
}

class _TripDetailsViewState extends State<TripDetailsView> with RouteAware {
  static const double _desktopBreakpoint = 600;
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
      Future.delayed(const Duration(milliseconds: 350), () {
        if (mounted) {
          context.read<TripDetailsCubit>().forceRefreshMap();
        }
      });
    }
  }

  bool _useMobileMapSheet(BuildContext context) {
    return !LayoutProvider.isDesktop(context, breakpoint: _desktopBreakpoint);
  }

  bool _canShowLiveTrackingBar(BuildContext context, TripDetailsLoaded state) {
    if (forceTabletLayout) return false;
    return _useMobileMapSheet(context) || state.isLiveTrackingActive;
  }

  void _openStopDetails(BuildContext context, {
    required String stopId,
    required String stopName,
    LatLng? initialStopPoint,
  }) {
    if (widget.onOpenStopDetailsRequested != null) {
      widget.onOpenStopDetailsRequested!(stopId, stopName);
    } else {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      final encodedStopId = Uri.encodeComponent(stopId);
      context.push('/stop/$encodedStopId');
    }
  }

  void _handleBack(BuildContext context) {
    if (widget.onCloseRequested != null) {
      widget.onCloseRequested!();
    } else {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        context.go('/');
      }
    }
  }

  Widget _buildHeader(BuildContext context, bool isRefreshing) {
    final title = AppTexts.tripDetails;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => _handleBack(context),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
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
                : () => context.read<TripDetailsCubit>().refresh(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = _useMobileMapSheet(context);

    return BlocListener<TripDetailsCubit, TripDetailsState>(
      listenWhen: (previous, current) {
        final prevErr =
            previous is TripDetailsLoaded ? previous.liveTrackingError : null;
        final currErr =
            current is TripDetailsLoaded ? current.liveTrackingError : null;
        return currErr != null && currErr != prevErr;
      },
      listener: (context, state) {
        if (state is TripDetailsLoaded && state.liveTrackingError != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(state.liveTrackingError!),
              behavior: SnackBarBehavior.floating,
            ),
          );
          context.read<TripDetailsCubit>().clearLiveTrackingError();
        }
      },
      child: isMobile
          ? _buildBody(context)
          : Column(
              children: [
                BlocBuilder<TripDetailsCubit, TripDetailsState>(
                  builder: (context, state) {
                    final isRefreshing =
                        state is TripDetailsLoaded && state.isRefreshing;
                    return _buildHeader(context, isRefreshing);
                  },
                ),
                BlocBuilder<TripDetailsCubit, TripDetailsState>(
                  builder: (context, state) {
                    if (state is! TripDetailsLoaded ||
                        !_canShowLiveTrackingBar(context, state)) {
                      return const SizedBox.shrink();
                    }
                    final cubit = context.read<TripDetailsCubit>();
                    return TripLiveTrackingBar(
                      state: state,
                      onStart: () => cubit.startLiveTracking(),
                      onStop: () => cubit.stopLiveTracking(),
                      onContinueDetour: () =>
                          cubit.confirmContinueLiveTracking(isDetour: true),
                      onDismissStopBanner: cubit.dismissLiveStopReason,
                      onDismissBatteryHint: cubit.dismissBatteryOptimizationHint,
                    );
                  },
                ),
                Flexible(
                  child: _buildBody(context),
                ),
              ],
            ),
    );
  }

  Widget _buildBody(BuildContext context) {
    return BlocConsumer<TripDetailsCubit, TripDetailsState>(
      listenWhen: (previous, current) {
        if (current is TripDetailsError) {
          return previous is! TripDetailsError ||
              previous.message != current.message;
        }
        if (current is TripDetailsLoaded) {
          final prevRefreshError =
              previous is TripDetailsLoaded ? previous.refreshError : null;
          return current.refreshError != null &&
              current.refreshError != prevRefreshError;
        }
        return false;
      },
      listener: (context, state) {
        if (state is TripDetailsLoaded && state.refreshError != null) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppTexts.stopErrorUpdate(state.refreshError!))),
          );
        } else if (state is TripDetailsError) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppTexts.tripNotFound(widget.tripId))),
          );
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
          } else {
            context.go('/');
          }
        }
      },
      builder: (context, state) {
        final isMobile = _useMobileMapSheet(context);

        if (state is TripDetailsLoading) {
          if (isMobile) {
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
                                onPressed: () => _handleBack(context),
                              ),
                              const SizedBox(width: AppSpacing.xs),
                              Expanded(
                                child: Text(
                                  AppTexts.tripDetails,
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
                      onPressed: () => _handleBack(context),
                    ),
                  ),
                ),
              ],
            );
          }
          return const Center(child: CircularProgressIndicator());
        }

        if (state is TripDetailsError) {
          return const SizedBox.shrink();
        }

        if (state is TripDetailsLoaded) {
          final trip = state.trip;
          final liveCurrentStopIndex =
              state.liveCurrentStopIndex >= 0 ? state.liveCurrentStopIndex : null;
          if (isMobile) {
            final cubit = context.read<TripDetailsCubit>();
            return TripDetailsMobileSheet(
              trip: trip,
              tripId: widget.tripId,
              serviceDay: widget.serviceDay,
              onBack: () => _handleBack(context),
              isRefreshing: state.isRefreshing,
              onRefresh: () => cubit.refresh(),
              liveTrackingBar: _canShowLiveTrackingBar(context, state)
                  ? TripLiveTrackingBar(
                      state: state,
                      onStart: () => cubit.startLiveTracking(),
                      onStop: () => cubit.stopLiveTracking(),
                      onContinueDetour: () =>
                          cubit.confirmContinueLiveTracking(isDetour: true),
                      onDismissStopBanner: cubit.dismissLiveStopReason,
                      onDismissBatteryHint:
                          cubit.dismissBatteryOptimizationHint,
                    )
                  : null,
              isLiveTrackingActive: state.isLiveTrackingActive,
              liveCurrentStopIndex: liveCurrentStopIndex,
              liveNextStopId: state.liveNextStop?.stopId,
              liveIsAtStop: state.liveIsAtStop,
              liveDelaySeconds: state.liveDelaySeconds,
              liveRecordedStopTimings: state.liveRecordedStopTimings,
              onStopTap: ({
                required stopId,
                required stopName,
                required initialStopPoint,
              }) {
                _openStopDetails(
                  context,
                  stopId: stopId,
                  stopName: stopName,
                  initialStopPoint: initialStopPoint,
                );
              },
              stopInfoCardBuilder: (context, stop) => TripDetailsStopCard(
                stop: stop,
                onOpenStopDetails: ({
                  required stopId,
                  required stopName,
                  required initialStopPoint,
                }) {
                  _openStopDetails(
                    context,
                    stopId: stopId,
                    stopName: stopName,
                    initialStopPoint: initialStopPoint,
                  );
                },
              ),
            );
          }

          return TripDetailsTableView(
            trip: trip,
            serviceDay: widget.serviceDay,
            isLiveTrackingActive: state.isLiveTrackingActive,
            liveCurrentStopIndex: liveCurrentStopIndex,
            liveNextStopId: state.liveNextStop?.stopId,
            liveIsAtStop: state.liveIsAtStop,
            liveDelaySeconds: state.liveDelaySeconds,
            liveRecordedStopTimings: state.liveRecordedStopTimings,
            onStopTap: ({
              required stopId,
              required stopName,
              required initialStopPoint,
            }) {
              _openStopDetails(
                context,
                stopId: stopId,
                stopName: stopName,
                initialStopPoint: initialStopPoint,
              );
            },
          );
        }
        return const SizedBox.shrink();
      },
    );
  }
}
