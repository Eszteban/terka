import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';

import '../../controllers/route_planner_cubit.dart';
import '../../controllers/map_cubit.dart';
import 'package:terka/theme/app_texts.dart';
import '../../widgets/navigation/top_navbar.dart';
import '../../widgets/forms/autocomplete_search_field.dart';
import '../../injection_container.dart';
import '../../utils/layout_provider.dart';
import 'widgets/main_desktop_map_layout.dart';
import 'widgets/main_mobile_map_layout.dart';
import 'widgets/mobile_route_planner_modal.dart';

class MainScreen extends StatefulWidget {
  final Widget child;

  const MainScreen({super.key, required this.child});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  late final RoutePlannerCubit _routePlannerCubit;
  late final MapCubit _mapCubit;

  @override
  void initState() {
    super.initState();
    _routePlannerCubit = sl<RoutePlannerCubit>();
    _mapCubit = sl<MapCubit>();
  }

  int _currentDesktopTabIndex(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/map')) return -1;
    if (location.startsWith('/news')) return 1;
    if (location.startsWith('/profile') ||
        location.startsWith('/tickets') ||
        location.startsWith('/pass-types') ||
        location.startsWith('/about')) {
      return 2;
    }
    return 0;
  }

  String _currentMobileSectionTitle(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/news')) {
      return AppTexts.mainMavNews;
    }
    if (location.startsWith('/profile') ||
        location.startsWith('/tickets') ||
        location.startsWith('/pass-types') ||
        location.startsWith('/about')) {
      return AppTexts.mainProfile;
    }
    return AppTexts.mainRoutePlanning;
  }

  void _onGeneralSearchSuggestionSelected(
    SuggestionEntry suggestion,
    BuildContext context,
  ) {
    if (suggestion.type == SuggestionType.route && suggestion.rawData != null) {
      final routeId = suggestion.rawData!['gtfsId']?.toString();
      if (routeId != null) {
        context.push('/route/$routeId');
      } else {
        context.go('/');
      }
      return;
    }

    if (suggestion.type == SuggestionType.stop && suggestion.id != null) {
      _mapCubit.setSearchHighlight(
        LatLng(suggestion.coordinates![1], suggestion.coordinates![0]),
        suggestion.name,
      );
      final encodedStopId = Uri.encodeComponent(suggestion.id!);
      context.push('/stop/$encodedStopId');
      return;
    }

    if (suggestion.coordinates != null && suggestion.coordinates!.length == 2) {
      _mapCubit.setSearchHighlight(
        LatLng(suggestion.coordinates![1], suggestion.coordinates![0]),
        suggestion.name,
      );
      context.go('/');
    }
  }

  void _planRouteToDestination(
    String name,
    LatLng coordinates, [
    String? stopId,
  ]) async {
    // For map markers routing shortcut
    final queryParams = <String, String>{};
    final destinationToken = stopId == null
        ? '$name::${coordinates.latitude},${coordinates.longitude}'
        : '$name::$stopId';

    queryParams['to'] = destinationToken;
    queryParams['toCoords'] =
        '${coordinates.longitude},${coordinates.latitude}';

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
        final permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.always ||
            permission == LocationPermission.whileInUse) {
          final position =
              await Geolocator.getLastKnownPosition() ??
              await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.high,
                  timeLimit: Duration(seconds: 2),
                ),
              );
          final locName = AppTexts.isHungarian
              ? 'Jelenlegi helyzet'
              : 'Current location';
          queryParams['from'] =
              '$locName::${position.latitude},${position.longitude}';
          queryParams['fromCoords'] =
              '${position.longitude},${position.latitude}';
        }
      }
    } catch (_) {}

    if (!mounted) return;

    context.go(Uri(path: '/', queryParameters: queryParams).toString());
  }

  void _planRouteFromMap(String name, LatLng coordinates, bool isDestination) {
    final queryParams = Map<String, String>.from(
      GoRouterState.of(context).uri.queryParameters,
    );
    final token = '$name::${coordinates.latitude},${coordinates.longitude}';
    final coordsStr = '${coordinates.longitude},${coordinates.latitude}';

    if (isDestination) {
      queryParams['to'] = token;
      queryParams['toCoords'] = coordsStr;
    } else {
      queryParams['from'] = token;
      queryParams['fromCoords'] = coordsStr;
    }

    if (!mounted) return;
    context.go(Uri(path: '/', queryParameters: queryParams).toString());
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<RoutePlannerCubit>.value(value: _routePlannerCubit),
        BlocProvider<MapCubit>.value(value: _mapCubit),
      ],
      child: Builder(
        builder: (context) {
          final isDesktop = LayoutProvider.isDesktop(context);
          final uri = GoRouterState.of(context).uri;
          final location = uri.path;
          final isMapFullscreen = location == '/map';
          final isMobileMapShellRoute =
              location == '/' ||
              location == '/plan' ||
              location == '/news' ||
              location == '/profile' ||
              location.startsWith('/trip/') ||
              location.startsWith('/stop/') ||
              location.startsWith('/route/');
          final MobileActiveSheet mobileActiveSheet;
          if (location.startsWith('/plan')) {
            mobileActiveSheet = MobileActiveSheet.plan;
          } else if (location.startsWith('/news')) {
            mobileActiveSheet = MobileActiveSheet.news;
          } else if (location.startsWith('/profile')) {
            mobileActiveSheet = MobileActiveSheet.profile;
          } else if (location.startsWith('/trip/')) {
            mobileActiveSheet = MobileActiveSheet.trip;
          } else if (location.startsWith('/stop/')) {
            mobileActiveSheet = MobileActiveSheet.stop;
          } else if (location.startsWith('/route/')) {
            mobileActiveSheet = MobileActiveSheet.route;
          } else {
            mobileActiveSheet = MobileActiveSheet.none;
          }
          final int mobileSelectedTabIndex;
          if (location.startsWith('/news')) {
            mobileSelectedTabIndex = 1;
          } else if (location.startsWith('/profile')) {
            mobileSelectedTabIndex = 2;
          } else {
            mobileSelectedTabIndex = 0;
          }

          return Scaffold(
            body: isDesktop
                ? Stack(
                    children: [
                      Positioned.fill(
                        child: BlocBuilder<MapCubit, MapState>(
                          builder: (context, mapState) {
                            return TerkaTabletLayout(
                              showMap: isMapFullscreen,
                              desktopRouteOverlayData:
                                  mapState.routeOverlayData,
                              desktopRouteVehicleMarker:
                                  mapState.routeVehicleMarker,
                              desktopSelectedMapPayload:
                                  mapState.selectedMapPayload,
                              sidebarContent: widget.child,
                              onClearDesktopRouteSelection:
                                  _mapCubit.clearDesktopRouteSelection,
                              onOpenTripDetailsRequested: (tripId, serviceDay) {
                                final encodedTripId = Uri.encodeComponent(
                                  tripId,
                                );
                                if (serviceDay.isNotEmpty) {
                                  context.push(
                                    '/trip/$encodedTripId?date=$serviceDay',
                                  );
                                } else {
                                  context.push('/trip/$encodedTripId');
                                }
                              },
                              onOpenStopDetailsRequested:
                                  (
                                    stopId,
                                    stopName,
                                    initialStopPoint,
                                    groupedStopIds,
                                  ) async {
                                    await context.push(
                                      '/stop/${Uri.encodeComponent(stopId)}',
                                    );
                                  },
                              desktopSelectedRouteColor:
                                  mapState.selectedRouteColor,
                              desktopSelectedRouteTextColor:
                                  mapState.selectedRouteTextColor,
                              desktopSelectedRouteName:
                                  mapState.selectedRouteName,
                              hideGeneralStopsAndVehicles:
                                  location.startsWith('/trip/') ||
                                  location.startsWith('/stop/') ||
                                  (mapState.selectedMapPayload != null &&
                                      mapState.selectedRouteName == null),
                              searchHighlightPoint:
                                  mapState.searchHighlightPoint,
                              searchHighlightName: mapState.searchHighlightName,
                              stopHighlightPoint: mapState.stopHighlightPoint,
                              onPlanRouteToStop: _planRouteToDestination,
                              onPlanRouteFromMap: _planRouteFromMap,
                              onSearchSuggestionSelected: (suggestion) {
                                _onGeneralSearchSuggestionSelected(
                                  suggestion,
                                  context,
                                );
                              },
                            );
                          },
                        ),
                      ),
                      TopNavbar(
                        isDesktop: isDesktop,
                        onHomeTap: () {
                          _mapCubit.clearDesktopRouteSelection();
                          context.go('/');
                        },
                        onNewsTap: () {
                          _mapCubit.clearDesktopRouteSelection();
                          context.go('/news');
                        },
                        onProfileTap: () {
                          _mapCubit.clearDesktopRouteSelection();
                          context.go('/profile');
                        },
                        selectedDesktopTabIndex: _currentDesktopTabIndex(
                          context,
                        ),
                        mobileCurrentSectionTitle:
                            _currentMobileSectionTitle(context),
                      ),
                    ],
                  )
                : isMobileMapShellRoute
                ? BlocBuilder<MapCubit, MapState>(
                    builder: (context, mapState) {
                      return MainMobileMapLayout(
                        activeSheet: mobileActiveSheet,
                        selectedTabIndex: mobileSelectedTabIndex,
                        plannerQueryParams: uri.queryParameters,
                        plannerQueryKey: uri.queryParameters.toString(),
                        hasPlannerQueryParams:
                            uri.queryParameters.containsKey('from') ||
                            uri.queryParameters.containsKey('to'),
                        sheetContent: widget.child,
                        routeOverlayData: mapState.routeOverlayData,
                        routeVehicleMarker: mapState.routeVehicleMarker,
                        onOpenTripDetailsRequested: (tripId, serviceDay) {
                          final encodedTripId = Uri.encodeComponent(tripId);
                          if (serviceDay.isNotEmpty) {
                            context.push('/trip/$encodedTripId?date=$serviceDay');
                          } else {
                            context.push('/trip/$encodedTripId');
                          }
                        },
                        onOpenStopDetailsRequested: (
                          stopId,
                          stopName,
                          initialStopPoint,
                          groupedStopIds,
                        ) async {
                          await context.push(
                            '/stop/${Uri.encodeComponent(stopId)}',
                          );
                        },
                        hideGeneralStopsAndVehicles:
                            (location.startsWith('/trip/') ||
                                location.startsWith('/stop/') ||
                                (mapState.selectedMapPayload != null &&
                                    mapState.selectedRouteName == null)),
                        searchHighlightPoint: mapState.searchHighlightPoint,
                        searchHighlightName: mapState.searchHighlightName,
                        stopHighlightPoint: mapState.stopHighlightPoint,
                        onPlanRouteToStop: _planRouteToDestination,
                        onPlanRouteFromMap: _planRouteFromMap,
                        selectedRouteName: mapState.selectedRouteName,
                        onClearSearchHighlight: () {
                          _mapCubit.clearSearchHighlight();
                        },
                        onTabSelected: (index) {
                          _mapCubit.clearDesktopRouteSelection();
                          switch (index) {
                            case 1:
                              context.go('/news');
                              break;
                            case 2:
                              context.go('/profile');
                              break;
                            default:
                              context.go('/');
                              break;
                          }
                        },
                        onDismissSheet: () {
                          _mapCubit.clearDesktopRouteSelection();
                          context.go('/');
                        },
                        onSearchSuggestionSelected: (suggestion) {
                          _onGeneralSearchSuggestionSelected(
                            suggestion,
                            context,
                          );
                        },
                        onOpenRoutePlanner: ({
                          String? initialToText,
                          Map<String, String>? initialParams,
                        }) async {
                          final params = initialParams ?? const <String, String>{};
                          final completed = await showMobileRoutePlannerModal(
                            context: context,
                            initialFrom: params['from'],
                            initialTo: params['to'],
                            initialFromCoords: params['fromCoords'],
                            initialToCoords: params['toCoords'],
                            initialToText: initialToText,
                            initialDate: params['date'],
                            initialTransfers: params['transfers'],
                            initialMaxWalk: params['maxWalk'],
                            initialModes: params['modes'],
                            initialTicketWatch: params['ticketWatch'],
                            onPlanCompleted: (result, queryParams) {
                              if (context.mounted) {
                                context.go(
                                  Uri(
                                    path: '/plan',
                                    queryParameters: queryParams,
                                  ).toString(),
                                );
                              }
                            },
                          );
                          if (!completed &&
                              context.mounted &&
                              location == '/' &&
                              (uri.queryParameters.containsKey('from') ||
                                  uri.queryParameters.containsKey('to'))) {
                            context.go('/');
                          }
                        },
                      );
                    },
                  )
                : widget.child,
          );
        },
      ),
    );
  }
}
