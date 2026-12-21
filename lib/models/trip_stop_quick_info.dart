import 'dart:ui';

import '../utils/stop_details_utils.dart';
import '../utils/transit_color_resolver.dart';

class TripStopQuickRoute {
  final String id;
  final String label;
  final bool usesSpanFont;
  final Color backgroundColor;
  final Color textColor;

  const TripStopQuickRoute({
    required this.id,
    required this.label,
    required this.usesSpanFont,
    required this.backgroundColor,
    required this.textColor,
  });
}

class TripStopQuickDeparture {
  final String lineLabel;
  final bool usesSpanFont;
  final Color backgroundColor;
  final Color textColor;
  final String headsign;
  final DateTime departureTime;
  final String formattedTime;
  final bool isRealtime;
  final int delaySeconds;

  const TripStopQuickDeparture({
    required this.lineLabel,
    required this.usesSpanFont,
    required this.backgroundColor,
    required this.textColor,
    required this.headsign,
    required this.departureTime,
    required this.formattedTime,
    required this.isRealtime,
    required this.delaySeconds,
  });
}

class TripStopQuickInfo {
  final String stopId;
  final String stopName;
  final List<TripStopQuickRoute> lines;
  final List<TripStopQuickDeparture> upcomingDepartures;

  const TripStopQuickInfo({
    required this.stopId,
    required this.stopName,
    required this.lines,
    this.upcomingDepartures = const [],
  });

  factory TripStopQuickInfo.fromGraphqlStopMap(
    Map<dynamic, dynamic> stop, {
    required String stopId,
    required String fallbackName,
    DateTime? nowUtc,
    int maxDepartures = 4,
  }) {
    final routes = stop['routes'];
    final routeMap = <String, TripStopQuickRoute>{};
    if (routes is List) {
      for (final route in routes) {
        if (route is Map && route['gtfsId'] != null) {
          final id = route['gtfsId'].toString().trim();
          if (id.isEmpty) continue;

          var rawLabel = route['shortName']?.toString() ?? '';
          if (rawLabel.trim().isEmpty) {
            rawLabel = route['longName']?.toString() ?? '';
          }
          if (rawLabel.trim().isEmpty) continue;

          final label = StopDetailsUtils.plainText(rawLabel).trim();
          if (label.isEmpty || routeMap.containsKey(label)) continue;

          final mode = route['mode']?.toString() ?? 'BUS';
          final rawColor = route['color']?.toString() ?? '0A84FF';
          final rawTextColor = route['textColor']?.toString() ?? 'FFFFFF';
          routeMap[label] = TripStopQuickRoute(
            id: id,
            label: label,
            usesSpanFont: StopDetailsUtils.containsSpanMarkup(rawLabel),
            backgroundColor: TransitColorResolver.resolveRouteColor(
              rawHex: rawColor,
              mode: mode,
              fallback: TransitColorResolver.fallbackColorForMode(mode),
            ),
            textColor: ColorUtils.parseHex(rawTextColor, fallback: const Color(0xFFFFFFFF)),
          );
        }
      }
    }

    final lines = routeMap.values.toList()
      ..sort((a, b) => a.label.compareTo(b.label));

    final stopName = StopDetailsUtils.plainText(
      stop['name']?.toString().trim().isNotEmpty == true
          ? stop['name'].toString()
          : fallbackName,
    ).trim();

    final referenceUtc = (nowUtc ?? DateTime.now()).toUtc();
    final minInstant = referenceUtc.subtract(const Duration(seconds: 30));
    final maxInstant = referenceUtc.add(const Duration(hours: 2));

    final departures = <TripStopQuickDeparture>[];
    final seenKeys = <String>{};

    final patterns = stop['stoptimesForPatterns'];
    if (patterns is List) {
      for (final pattern in patterns) {
        if (pattern is! Map) continue;
        final times = pattern['times'] ?? pattern['stoptimes'];
        if (times is! List) continue;

        for (final entry in times) {
          if (entry is! Map) continue;
          final map = entry.cast<String, dynamic>();
          if (!StopDetailsUtils.isDepartureEntry(map)) continue;

          final serviceDay = StopDetailsUtils.asNum(map['serviceDay']);
          final depSeconds = StopDetailsUtils.asNum(map['realtimeDeparture']) ??
              StopDetailsUtils.asNum(map['scheduledDeparture']);
          final departureInstant = StopDetailsUtils.resolveDepartureInstant(
            serviceDay: serviceDay,
            secondsOfDay: depSeconds,
          );
          if (departureInstant == null) continue;
          if (departureInstant.isBefore(minInstant) ||
              departureInstant.isAfter(maxInstant)) {
            continue;
          }

          final trip = map['trip'] is Map ? map['trip'] as Map : null;
          final route = trip != null && trip['route'] is Map
              ? trip['route'] as Map
              : null;
          final tripId = trip?['gtfsId']?.toString() ?? '';
          final dedupeKey =
              '$tripId:${departureInstant.millisecondsSinceEpoch}';
          if (!seenKeys.add(dedupeKey)) continue;

          final rawLine = route?['shortName']?.toString() ?? '';
          final lineLabel = StopDetailsUtils.plainText(rawLine).trim();
          final mode = route?['mode']?.toString() ?? 'BUS';
          final rawColor = route?['color']?.toString() ?? '0A84FF';
          final rawTextColor = route?['textColor']?.toString() ?? 'FFFFFF';

          final rawHeadsign = map['headsign']?.toString().trim().isNotEmpty == true
              ? map['headsign'].toString()
              : (trip?['tripHeadsign']?.toString() ?? '');
          final headsign = StopDetailsUtils.plainText(rawHeadsign).trim();

          final budapestTime = StopDetailsUtils.toBudapestTime(departureInstant);
          final hh = budapestTime.hour.toString().padLeft(2, '0');
          final mm = budapestTime.minute.toString().padLeft(2, '0');

          final isRealtime = map['realtime'] == true;
          final delaySeconds =
              (StopDetailsUtils.asNum(map['departureDelay']) ?? 0).toInt();

          departures.add(
            TripStopQuickDeparture(
              lineLabel: lineLabel.isNotEmpty ? lineLabel : '-',
              usesSpanFont: StopDetailsUtils.containsSpanMarkup(rawLine),
              backgroundColor: TransitColorResolver.resolveRouteColor(
                rawHex: rawColor,
                mode: mode,
                fallback: TransitColorResolver.fallbackColorForMode(mode),
              ),
              textColor: ColorUtils.parseHex(
                rawTextColor,
                fallback: const Color(0xFFFFFFFF),
              ),
              headsign: headsign,
              departureTime: departureInstant,
              formattedTime: '$hh:$mm',
              isRealtime: isRealtime,
              delaySeconds: delaySeconds,
            ),
          );
        }
      }
    }

    departures.sort((a, b) => a.departureTime.compareTo(b.departureTime));
    final limitedDepartures = departures.length > maxDepartures
        ? departures.sublist(0, maxDepartures)
        : departures;

    return TripStopQuickInfo(
      stopId: stopId,
      stopName: stopName.isNotEmpty ? stopName : fallbackName,
      lines: lines,
      upcomingDepartures: limitedDepartures,
    );
  }
}
