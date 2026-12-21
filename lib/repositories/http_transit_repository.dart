import '../models/trip_stop_quick_info.dart';
import '../services/transit_api_service.dart';
import '../services/graphql/graphql_queries.dart';
import '../utils/stop_details_utils.dart';
import 'transit_repository.dart';

class HttpTransitRepository implements TransitRepository {
  final TransitApiService _apiService;

  const HttpTransitRepository({
    required TransitApiService apiService,
  }) : _apiService = apiService;

  @override
  Future<Map<String, dynamic>?> fetchTripDetails({
    required String tripId,
    required String serviceDay,
  }) async {
    final rawData = await _apiService.fetchTripDetails(
      tripId: tripId,
      serviceDay: serviceDay,
    );
    if (rawData == null) return null;
    final tripNode = rawData['trip'];
    return tripNode is Map ? tripNode.cast<String, dynamic>() : null;
  }

  @override
  Future<Map<String, dynamic>?> fetchRouteDetails({
    required String routeId,
  }) async {
    final rawData = await _apiService.fetchRouteDetails(
      routeId: routeId,
    );
    if (rawData == null) return null;
    final routeNode = rawData['route'];
    return routeNode is Map ? routeNode.cast<String, dynamic>() : null;
  }

  @override
  Future<TripStopQuickInfo?> fetchStopQuickInfo({
    required String stopId,
    required String fallbackName,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final rawData = await _apiService.fetchStopQuickInfo(
      stopId: stopId,
      timeout: timeout,
    );
    if (rawData == null || rawData['stop'] is! Map) {
      return null;
    }

    final stop = rawData['stop'] as Map;
    return TripStopQuickInfo.fromGraphqlStopMap(
      stop,
      stopId: stopId,
      fallbackName: fallbackName,
    );
  }

  @override
Future<List<Map<String, dynamic>>?> fetchStopDetails({
  required List<String> stopIds,
  required DateTime selectedDate,
}) async {
  // 1. Adat-előkészítés (Átköltözött a szervizből!)
  final budapestMidnight = StopDetailsUtils.budapestMidnightUtc(
    selectedDate.year, selectedDate.month, selectedDate.day,
  );
  final startEpoch = budapestMidnight.millisecondsSinceEpoch ~/ 1000 - const Duration(hours: 3).inSeconds;
  final expandedIds = StopDetailsUtils.expandStopIdVariants(stopIds);
  final query = buildStopDetailsQuery(expandedIds);
  
  final variables = {
    'startTime': startEpoch,
    'number': 2147483647,
    'timeRange': const Duration(hours: 27).inSeconds,
  };

  // 2. Nyers hívás a szerviz felé
  final data = await _apiService.fetchStopDetailsRaw(query: query, variables: variables);
  if (data == null) return null;

  // 3. Válasz kicsomagolása (Átköltözött a szervizből!)
  final stops = <Map<String, dynamic>>[];
  for (var i = 0; i < expandedIds.length; i++) {
    final item = data['stop$i'];
    if (item is Map) {
      stops.add(item.cast<String, dynamic>());
    }
  }
  return stops;
}

  @override
  Future<Map<String, dynamic>?> fetchRoutePlans({
    required Map<String, dynamic> originalVariables,
    required String nextPageCursor,
  }) {
    final variables = Map<String, dynamic>.from(originalVariables);
    variables['pageCursor'] = nextPageCursor;

    return _apiService.fetchRoutePlans(
      query: planQuery,
      variables: variables,
    );
  }

  @override
  Future<Map<String, dynamic>?> searchRoutePlans({
    required Map<String, dynamic> variables,
  }) {
    return _apiService.fetchRoutePlans(
      query: planQuery,
      variables: variables,
    );
  }
}
