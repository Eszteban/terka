import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/theme/app_tokens.dart';

import '../../../widgets/forms/autocomplete_search_field.dart';
import '../../../widgets/maps/map_view.dart';
import '../../../widgets/maps/route_map_data.dart';
import '../../../widgets/navigation/mobile_bottom_capsule.dart';
import 'unified_search_overlay.dart';

enum MobileActiveSheet { none, plan, news, profile }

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

class _MainMobileMapLayoutState extends State<MainMobileMapLayout> {
  static const double _capsuleControlsInset = 82.0;

  static const double _infoSheetMinSize = 0.12;
  static const double _infoSheetMidSize = 0.55;
  static const double _infoSheetInitialSize = 0.86;
  static const double _infoSheetMaxSize = 0.93;

  static const double _planSheetMinSize = 0.22;
  static const double _planSheetInitialSize = 0.58;
  static const double _planSheetMaxSize = 0.92;

  final FocusNode _searchFocusNode = FocusNode();
  bool _isSearchFocused = false;
  bool _isDismissingSheet = false;
  String? _lastOpenedPlannerQueryKey;

  @override
  void initState() {
    super.initState();
    _maybeAutoOpenPlanner();
  }

  @override
  void didUpdateWidget(covariant MainMobileMapLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeSheet != oldWidget.activeSheet) {
      _isDismissingSheet = false;
    }
    if (!widget.hasPlannerQueryParams) {
      _lastOpenedPlannerQueryKey = null;
    } else if (widget.activeSheet == MobileActiveSheet.none &&
        widget.plannerQueryKey != oldWidget.plannerQueryKey) {
      _maybeAutoOpenPlanner();
    }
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
    _searchFocusNode.dispose();
    super.dispose();
  }

  ({IconData icon, String title}) _sheetHeaderMeta() {
    switch (widget.activeSheet) {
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
    final showHighlightCard = widget.searchHighlightPoint != null &&
        widget.searchHighlightName != null &&
        widget.activeSheet == MobileActiveSheet.none &&
        !_isSearchFocused;

    return PopScope(
      canPop: !_isSearchFocused && widget.activeSheet == MobileActiveSheet.none,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_isSearchFocused) {
          _searchFocusNode.unfocus();
        } else if (widget.activeSheet != MobileActiveSheet.none) {
          widget.onDismissSheet();
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableHeight = constraints.maxHeight;
          final double controlsBottomInset;
          if (widget.activeSheet == MobileActiveSheet.plan) {
            controlsBottomInset =
                (availableHeight * _planSheetMinSize - viewPadding.bottom)
                    .clamp(_capsuleControlsInset, double.infinity);
          } else {
            controlsBottomInset = _capsuleControlsInset;
          }

          final routeFitPadding = EdgeInsets.fromLTRB(
            48,
            viewPadding.top + 84,
            48,
            controlsBottomInset + 64,
          );

          final isInfoSheet = widget.activeSheet == MobileActiveSheet.news ||
              widget.activeSheet == MobileActiveSheet.profile;
          final sheetInitialSize =
              isInfoSheet ? _infoSheetInitialSize : _planSheetInitialSize;
          final sheetMinSize =
              isInfoSheet ? _infoSheetMinSize : _planSheetMinSize;
          final sheetMaxSize =
              isInfoSheet ? _infoSheetMaxSize : _planSheetMaxSize;
          final sheetSnapSizes = isInfoSheet
              ? const [
                  _infoSheetMinSize,
                  _infoSheetMidSize,
                  _infoSheetInitialSize,
                ]
              : const [
                  _planSheetMinSize,
                  _planSheetInitialSize,
                  _planSheetMaxSize,
                ];

          final headerMeta = _sheetHeaderMeta();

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
              if (widget.activeSheet != MobileActiveSheet.none)
                NotificationListener<DraggableScrollableNotification>(
                  onNotification: (notification) {
                    if (isInfoSheet &&
                        notification.extent <= 0.16 &&
                        !_isDismissingSheet) {
                      _isDismissingSheet = true;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          widget.onDismissSheet();
                        }
                      });
                    }
                    return false;
                  },
                  child: DraggableScrollableSheet(
                    key: ValueKey(widget.activeSheet),
                    initialChildSize: sheetInitialSize,
                    minChildSize: sheetMinSize,
                    maxChildSize: sheetMaxSize,
                    snap: true,
                    snapSizes: sheetSnapSizes,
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
                              child: Column(
                                children: [
                                  SingleChildScrollView(
                                    controller: scrollController,
                                    physics: const ClampingScrollPhysics(),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 10,
                                            bottom: 6,
                                          ),
                                          child: Container(
                                            width: 40,
                                            height: 4,
                                            decoration: BoxDecoration(
                                              color: colorScheme.outlineVariant,
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                          ),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(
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
                                                color: colorScheme.primary,
                                              ),
                                              const SizedBox(
                                                width: AppSpacing.sm,
                                              ),
                                              Expanded(
                                                child: Text(
                                                  headerMeta.title,
                                                  style: theme
                                                      .textTheme.titleSmall
                                                      ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (widget.activeSheet ==
                                                  MobileActiveSheet.plan)
                                                IconButton(
                                                  icon: const Icon(
                                                    Icons.edit_rounded,
                                                    size: 20,
                                                  ),
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  tooltip: AppTexts.isHungarian
                                                      ? 'Tervezés szerkesztése'
                                                      : 'Edit route',
                                                  onPressed: () =>
                                                      widget.onOpenRoutePlanner(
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
                                                    VisualDensity.compact,
                                                tooltip: AppTexts.back,
                                                onPressed:
                                                    widget.onDismissSheet,
                                              ),
                                            ],
                                          ),
                                        ),
                                        Divider(
                                          height: 1,
                                          thickness: 1,
                                          color: colorScheme.outlineVariant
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
              if (showSearchOverlay)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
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
                        onSuggestionSelected: widget.onSearchSuggestionSelected,
                        onPlanRouteTap: (query) {
                          widget.onOpenRoutePlanner(
                            initialToText: query.isNotEmpty ? query : null,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              if (keyboardInset <= 100)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: MobileBottomCapsule(
                    selectedIndex: widget.selectedTabIndex,
                    onSelectTab: widget.onTabSelected,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
