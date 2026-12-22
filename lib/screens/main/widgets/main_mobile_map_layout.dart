import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';

import '../../../widgets/forms/autocomplete_search_field.dart';
import '../../../widgets/maps/map_view.dart';
import '../../../widgets/maps/route_map_data.dart';
import '../../../widgets/navigation/mobile_bottom_capsule.dart';
import 'mobile_sheet_scope.dart';
import 'unified_search_overlay.dart';

enum MobileActiveSheet { none, plan, news, profile, trip, stop, route }

/// Mobil nézetű állandó térképközpontú héj lebegő üveghatású keresősávval,
/// felhúzható Hírek / Profil / Útvonaltervek sheet-tel és lebegő alsó kapszulával.
class MainMobileMapLayout extends StatefulWidget {
  final MobileActiveSheet activeSheet;
  final int selectedTabIndex;
  final Widget sheetContent;
  final Map<String, String> plannerQueryParams;
  final String plannerQueryKey;
  final bool hasPlannerQueryParams;

  final RouteMapData routeOverlayData;
  final RouteVehicleMarker? routeVehicleMarker;
  final bool hideGeneralStopsAndVehicles;
  final LatLng? searchHighlightPoint;
  final String? searchHighlightName;
  final LatLng? stopHighlightPoint;
  final String? selectedRouteName;

  final Function(String, String)? onOpenTripDetailsRequested;
  final Function(String, String?, LatLng?, List<String>?)?
      onOpenStopDetailsRequested;
  final void Function(String stopName, LatLng stopPoint, [String? stopId])?
      onPlanRouteToStop;
  final void Function(String name, LatLng point, bool isDestination)?
      onPlanRouteFromMap;

  final VoidCallback onClearSearchHighlight;
  final ValueChanged<int> onTabSelected;
  final VoidCallback onDismissSheet;
  final ValueChanged<SuggestionEntry> onSearchSuggestionSelected;
  final void Function({
    String? initialToText,
    Map<String, String>? initialParams,
  }) onOpenRoutePlanner;

  const MainMobileMapLayout({
    super.key,
    required this.activeSheet,
    required this.selectedTabIndex,
    required this.sheetContent,
    required this.plannerQueryParams,
    required this.plannerQueryKey,
    required this.hasPlannerQueryParams,
    required this.routeOverlayData,
    this.routeVehicleMarker,
    this.hideGeneralStopsAndVehicles = false,
    this.searchHighlightPoint,
    this.searchHighlightName,
    this.stopHighlightPoint,
    this.selectedRouteName,
    this.onOpenTripDetailsRequested,
    this.onOpenStopDetailsRequested,
    this.onPlanRouteToStop,
    this.onPlanRouteFromMap,
    required this.onClearSearchHighlight,
    required this.onTabSelected,
    required this.onDismissSheet,
    required this.onSearchSuggestionSelected,
    required this.onOpenRoutePlanner,
  });

  @override
  State<MainMobileMapLayout> createState() => _MainMobileMapLayoutState();
}

class _MainMobileMapLayoutState extends State<MainMobileMapLayout>
    with TickerProviderStateMixin {
  static const double _capsuleControlsInset = 82.0;

  static const double _infoSheetMinSize = 0.12;
  static const double _infoSheetMidSize = 0.55;
  static const double _infoSheetInitialSize = 0.86;
  static const double _infoSheetMaxSize = 0.93;

  static const double _planSheetMinSize = 0.22;
  static const double _planSheetInitialSize = 0.58;
  static const double _planSheetMaxSize = 0.92;

  static const double _tripSheetMinSize = 0.16;
  static const double _tripSheetMidSize = 0.55;
  static const double _tripSheetInitialSize = 0.28;
  static const double _tripSheetMaxSize = 0.90;

  static const double _stopSheetMinSize = 0.20;
  static const double _stopSheetMidSize = 0.62;
  static const double _stopSheetInitialSize = 0.34;
  static const double _stopSheetMaxSize = 0.92;

  final FocusNode _searchFocusNode = FocusNode();
  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  late final AnimationController _sheetSlideController;
  late final Animation<Offset> _sheetSlideAnimation;

  MobileActiveSheet _displayedSheet = MobileActiveSheet.none;
  bool _isAnimatingOut = false;
  bool _isSearchFocused = false;
  bool _isDismissingSheet = false;
  String? _lastOpenedPlannerQueryKey;

  bool _isDetailSheet(MobileActiveSheet sheet) {
    return sheet == MobileActiveSheet.trip ||
        sheet == MobileActiveSheet.stop ||
        sheet == MobileActiveSheet.route;
  }

  bool _isInfoSheet(MobileActiveSheet sheet) {
    return sheet == MobileActiveSheet.news ||
        sheet == MobileActiveSheet.profile;
  }

  ({double initial, double min, double max, List<double> snapSizes})
      _sheetMetrics(MobileActiveSheet sheet) {
    switch (sheet) {
      case MobileActiveSheet.news:
      case MobileActiveSheet.profile:
        return (
          initial: _infoSheetInitialSize,
          min: _infoSheetMinSize,
          max: _infoSheetMaxSize,
          snapSizes: const [
            _infoSheetMinSize,
            _infoSheetMidSize,
            _infoSheetInitialSize,
          ],
        );
      case MobileActiveSheet.plan:
        return (
          initial: _planSheetInitialSize,
          min: _planSheetMinSize,
          max: _planSheetMaxSize,
          snapSizes: const [
            _planSheetMinSize,
            _planSheetInitialSize,
            _planSheetMaxSize,
          ],
        );
      case MobileActiveSheet.trip:
      case MobileActiveSheet.route:
        return (
          initial: _tripSheetInitialSize,
          min: _tripSheetMinSize,
          max: _tripSheetMaxSize,
          snapSizes: const [
            _tripSheetMinSize,
            _tripSheetInitialSize,
            _tripSheetMidSize,
            _tripSheetMaxSize,
          ],
        );
      case MobileActiveSheet.stop:
        return (
          initial: _stopSheetInitialSize,
          min: _stopSheetMinSize,
          max: _stopSheetMaxSize,
          snapSizes: const [
            _stopSheetMinSize,
            _stopSheetInitialSize,
            _stopSheetMidSize,
            _stopSheetMaxSize,
          ],
        );
      case MobileActiveSheet.none:
        return (
          initial: _planSheetInitialSize,
          min: _planSheetMinSize,
          max: _planSheetMaxSize,
          snapSizes: const [
            _planSheetMinSize,
            _planSheetInitialSize,
            _planSheetMaxSize,
          ],
        );
    }
  }

  @override
  void initState() {
    super.initState();
    _displayedSheet = widget.activeSheet;
    _sheetSlideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 210),
      value: widget.activeSheet != MobileActiveSheet.none ? 1.0 : 0.0,
    );
    _sheetSlideAnimation = Tween<Offset>(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _sheetSlideController,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    );
    _sheetSlideController.addStatusListener((status) {
      if (status == AnimationStatus.dismissed &&
          mounted &&
          widget.activeSheet == MobileActiveSheet.none) {
        setState(() {
          _displayedSheet = MobileActiveSheet.none;
          _isAnimatingOut = false;
        });
      }
    });
    _maybeAutoOpenPlanner();
  }

  @override
  void didUpdateWidget(covariant MainMobileMapLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeSheet != oldWidget.activeSheet) {
      _isDismissingSheet = false;
      if (widget.activeSheet != MobileActiveSheet.none) {
        _isAnimatingOut = false;
        if (_displayedSheet == MobileActiveSheet.none ||
            oldWidget.activeSheet == MobileActiveSheet.none) {
          _displayedSheet = widget.activeSheet;
          _sheetSlideController.forward(
            from: _sheetSlideController.value == 1.0
                ? 0.0
                : _sheetSlideController.value,
          );
        } else if (_displayedSheet != widget.activeSheet) {
          _displayedSheet = widget.activeSheet;
          final targetExtent = _sheetMetrics(widget.activeSheet).initial;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _sheetController.isAttached) {
              _sheetController.animateTo(
                targetExtent,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
              );
            }
          });
        }
      } else if (_displayedSheet != MobileActiveSheet.none &&
          !_isAnimatingOut) {
        _isAnimatingOut = true;
        _sheetSlideController.reverse();
      }
    }
    if (!widget.hasPlannerQueryParams) {
      _lastOpenedPlannerQueryKey = null;
    } else if (widget.activeSheet == MobileActiveSheet.none &&
        widget.plannerQueryKey != oldWidget.plannerQueryKey) {
      _maybeAutoOpenPlanner();
    }
  }

  void _animateDismissThen(VoidCallback action) {
    if (_displayedSheet == MobileActiveSheet.none || _isAnimatingOut) {
      action();
      return;
    }
    _isAnimatingOut = true;
    _sheetSlideController.reverse().whenComplete(() {
      if (mounted) {
        action();
      }
    });
  }

  void _maybeAutoOpenPlanner() {
    if (widget.activeSheet == MobileActiveSheet.none &&
        widget.hasPlannerQueryParams &&
        widget.plannerQueryKey != _lastOpenedPlannerQueryKey) {
      _lastOpenedPlannerQueryKey = widget.plannerQueryKey;
      final paramsCopy = Map<String, String>.from(widget.plannerQueryParams);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.activeSheet == MobileActiveSheet.none) {
          widget.onOpenRoutePlanner(initialParams: paramsCopy);
        }
      });
    }
  }

  @override
  void dispose() {
    _sheetSlideController.dispose();
    _sheetController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  ({IconData icon, String title}) _sheetHeaderMeta(MobileActiveSheet sheet) {
    switch (sheet) {
      case MobileActiveSheet.plan:
        return (
          icon: Icons.directions_rounded,
          title: AppTexts.isHungarian ? 'Útvonaltervek' : 'Route results',
        );
      case MobileActiveSheet.news:
        return (
          icon: Icons.newspaper_rounded,
          title: AppTexts.mainMavNews,
        );
      case MobileActiveSheet.profile:
        return (
          icon: Icons.person_rounded,
          title: AppTexts.mainProfile,
        );
      case MobileActiveSheet.trip:
      case MobileActiveSheet.stop:
      case MobileActiveSheet.route:
      case MobileActiveSheet.none:
        return (
          icon: Icons.directions_rounded,
          title: AppTexts.mainRoutePlanning,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final viewPadding = MediaQuery.of(context).viewPadding;
    final keyboardInset = MediaQuery.of(context).viewInsets.bottom;

    final showSearchOverlay = widget.activeSheet == MobileActiveSheet.none ||
        widget.activeSheet == MobileActiveSheet.plan;
    final showBottomCapsule =
        keyboardInset <= 100 && !_isDetailSheet(widget.activeSheet);
    final showHighlightCard = widget.searchHighlightPoint != null &&
        widget.searchHighlightName != null &&
        widget.activeSheet == MobileActiveSheet.none &&
        !_isSearchFocused;

    return PopScope(
      canPop: !_isSearchFocused &&
          (widget.activeSheet == MobileActiveSheet.none ||
              _isDetailSheet(widget.activeSheet)),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isSearchFocused) {
          _searchFocusNode.unfocus();
        } else if (widget.activeSheet != MobileActiveSheet.none &&
            !_isDetailSheet(widget.activeSheet)) {
          _animateDismissThen(widget.onDismissSheet);
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight = constraints.maxHeight;
          final double controlsBottomInset;
          final EdgeInsets routeFitPadding;
          if (widget.activeSheet == MobileActiveSheet.plan) {
            controlsBottomInset =
                (availableHeight * _planSheetMinSize - viewPadding.bottom)
                    .clamp(_capsuleControlsInset, double.infinity);
            routeFitPadding = EdgeInsets.fromLTRB(
              48,
              viewPadding.top + 84,
              48,
              controlsBottomInset + 64,
            );
          } else if (_isDetailSheet(widget.activeSheet)) {
            final initialH =
                availableHeight * _sheetMetrics(widget.activeSheet).initial;
            controlsBottomInset = (initialH - viewPadding.bottom + 12)
                .clamp(24.0, double.infinity);
            routeFitPadding = EdgeInsets.fromLTRB(
              40,
              viewPadding.top + 36,
              40,
              initialH + 48,
            );
          } else {
            controlsBottomInset = _capsuleControlsInset;
            routeFitPadding = EdgeInsets.fromLTRB(
              48,
              viewPadding.top + 84,
              48,
              controlsBottomInset + 64,
            );
          }

          final activeDisplaySheet = _displayedSheet;
          final metrics = _sheetMetrics(activeDisplaySheet);
          final isInfoSheet = _isInfoSheet(activeDisplaySheet);
          final isDetailDisplayed = _isDetailSheet(activeDisplaySheet);
          final headerMeta = _sheetHeaderMeta(activeDisplaySheet);

          return Stack(
            children: [
              Positioned.fill(
                child: MapView(
                  controlsBottomInset: controlsBottomInset,
                  routeFitPadding: routeFitPadding,
                  routeOverlayData: widget.routeOverlayData,
                  routeVehicleMarker: widget.routeVehicleMarker,
                  onOpenTripDetailsRequested: widget.onOpenTripDetailsRequested,
                  onOpenStopDetailsRequested: widget.onOpenStopDetailsRequested,
                  hideGeneralStopsAndVehicles:
                      widget.hideGeneralStopsAndVehicles,
                  searchHighlightPoint: widget.searchHighlightPoint,
                  stopHighlightPoint: widget.stopHighlightPoint,
                  onPlanRouteToStop: widget.onPlanRouteToStop,
                  onPlanRouteFromMap: widget.onPlanRouteFromMap,
                  selectedRouteName: widget.selectedRouteName,
                ),
              ),
              if (_isSearchFocused)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => _searchFocusNode.unfocus(),
                  ),
                ),
              if (showHighlightCard)
                Positioned(
                  top: viewPadding.top + 74,
                  left: AppSpacing.lg,
                  right: AppSpacing.lg,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isDark
                              ? colorScheme.surface.withValues(alpha: 0.78)
                              : colorScheme.surface.withValues(alpha: 0.84),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: colorScheme.outlineVariant.withValues(
                              alpha: isDark ? 0.35 : 0.45,
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.black.withValues(
                                alpha: isDark ? 0.28 : 0.12,
                              ),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Material(
                          color: AppColors.transparent,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.lg,
                              vertical: AppSpacing.sm,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary
                                        .withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.place_rounded,
                                    color: colorScheme.primary,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.searchHighlightName!,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        AppTexts.isHungarian
                                            ? 'Kiválasztott hely'
                                            : 'Selected location',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colorScheme.onSurfaceVariant
                                              .withValues(alpha: 0.75),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.directions_rounded,
                                    color: colorScheme.primary,
                                  ),
                                  onPressed: () {
                                    widget.onPlanRouteToStop?.call(
                                      widget.searchHighlightName!,
                                      widget.searchHighlightPoint!,
                                    );
                                  },
                                  tooltip: AppTexts.isHungarian
                                      ? 'Útvonaltervezés ide'
                                      : 'Plan route here',
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: widget.onClearSearchHighlight,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (activeDisplaySheet != MobileActiveSheet.none)
                SlideTransition(
                  position: _sheetSlideAnimation,
                  child: NotificationListener<DraggableScrollableNotification>(
                    onNotification: (notification) {
                      if (isInfoSheet &&
                          notification.extent <= 0.16 &&
                          !_isDismissingSheet) {
                        _isDismissingSheet = true;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) {
                            _animateDismissThen(widget.onDismissSheet);
                          }
                        });
                      }
                      return false;
                    },
                    child: DraggableScrollableSheet(
                      controller: _sheetController,
                      initialChildSize: metrics.initial,
                      minChildSize: metrics.min,
                      maxChildSize: metrics.max,
                      snap: true,
                      snapSizes: metrics.snapSizes,
                      builder: (context, scrollController) {
                        final sheetColor = isDark
                            ? colorScheme.surface.withValues(alpha: 0.86)
                            : colorScheme.surface.withValues(alpha: 0.88);
                        final sheetBorderColor =
                            colorScheme.outlineVariant.withValues(
                          alpha: isDark ? 0.35 : 0.45,
                        );

                        return ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(28),
                          ),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 16.0, sigmaY: 16.0),
                            child: Container(
                              decoration: BoxDecoration(
                                color: sheetColor,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(28),
                                ),
                                border: Border(
                                  top: BorderSide(color: sheetBorderColor),
                                  left: BorderSide(color: sheetBorderColor),
                                  right: BorderSide(color: sheetBorderColor),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.black.withValues(
                                      alpha: isDark ? 0.35 : 0.14,
                                    ),
                                    blurRadius: 18,
                                    offset: const Offset(0, -4),
                                  ),
                                ],
                              ),
                              child: Material(
                                color: AppColors.transparent,
                                child: isDetailDisplayed
                                    ? MobileSheetScope(
                                        scrollController: scrollController,
                                        child: widget.sheetContent,
                                      )
                                    : Column(
                                        children: [
                                          SingleChildScrollView(
                                            controller: scrollController,
                                            physics:
                                                const ClampingScrollPhysics(),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                    top: 10,
                                                    bottom: 6,
                                                  ),
                                                  child: Container(
                                                    width: 40,
                                                    height: 4,
                                                    decoration: BoxDecoration(
                                                      color: colorScheme
                                                          .outlineVariant,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                        999,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.fromLTRB(
                                                    AppSpacing.lg,
                                                    0,
                                                    AppSpacing.sm,
                                                    AppSpacing.xs,
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      Icon(
                                                        headerMeta.icon,
                                                        size: 20,
                                                        color:
                                                            colorScheme.primary,
                                                      ),
                                                      const SizedBox(
                                                        width: AppSpacing.sm,
                                                      ),
                                                      Expanded(
                                                        child: Text(
                                                          headerMeta.title,
                                                          style: theme
                                                              .textTheme
                                                              .titleSmall
                                                              ?.copyWith(
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ),
                                                      if (activeDisplaySheet ==
                                                          MobileActiveSheet
                                                              .plan)
                                                        IconButton(
                                                          icon: const Icon(
                                                            Icons.edit_rounded,
                                                            size: 20,
                                                          ),
                                                          visualDensity:
                                                              VisualDensity
                                                                  .compact,
                                                          tooltip: AppTexts
                                                                  .isHungarian
                                                              ? 'Tervezés szerkesztése'
                                                              : 'Edit route',
                                                          onPressed: () =>
                                                              widget
                                                                  .onOpenRoutePlanner(
                                                            initialParams: widget
                                                                .plannerQueryParams,
                                                          ),
                                                        ),
                                                      IconButton(
                                                        icon: const Icon(
                                                          Icons.close_rounded,
                                                          size: 20,
                                                        ),
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        tooltip: AppTexts.back,
                                                        onPressed: () =>
                                                            _animateDismissThen(
                                                          widget.onDismissSheet,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Divider(
                                                  height: 1,
                                                  thickness: 1,
                                                  color: colorScheme
                                                      .outlineVariant
                                                      .withValues(alpha: 0.3),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Expanded(child: widget.sheetContent),
                                        ],
                                      ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !showSearchOverlay,
                  child: AnimatedSlide(
                    offset: showSearchOverlay
                        ? Offset.zero
                        : const Offset(0, -1.2),
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: showSearchOverlay ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lg,
                            AppSpacing.md,
                            AppSpacing.lg,
                            0,
                          ),
                          child: UnifiedSearchOverlay(
                            focusNode: _searchFocusNode,
                            onFocusChanged: (focused) {
                              if (mounted && focused != _isSearchFocused) {
                                setState(() {
                                  _isSearchFocused = focused;
                                });
                              }
                            },
                            onSuggestionSelected:
                                widget.onSearchSuggestionSelected,
                            onPlanRouteTap: (query) {
                              widget.onOpenRoutePlanner(
                                initialToText: query.isNotEmpty ? query : null,
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !showBottomCapsule,
                  child: AnimatedSlide(
                    offset: showBottomCapsule
                        ? Offset.zero
                        : const Offset(0, 1.3),
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    child: AnimatedOpacity(
                      opacity: showBottomCapsule ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      child: MobileBottomCapsule(
                        selectedIndex: widget.selectedTabIndex,
                        onSelectTab: (index) {
                          if (index == 0 &&
                              widget.activeSheet != MobileActiveSheet.none &&
                              !_isDetailSheet(widget.activeSheet)) {
                            _animateDismissThen(() => widget.onTabSelected(0));
                          } else {
                            widget.onTabSelected(index);
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
