import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terka/models/trip_stop_quick_info.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/widgets/maps/map_popup_overlay.dart';
import 'package:terka/widgets/maps/stop_info_card.dart';

void main() {
  setUp(() {
    AppTexts.setLanguage(AppLanguage.hu);
  });

  test('TripStopQuickInfo.fromGraphqlStopMap filters to next 2 hours, sorts, and caps at 4',
      () {
    // 2026-07-01 10:00 UTC -> 12:00 CEST (UTC+2) in Budapest
    final serviceDayUtc = DateTime.utc(2026, 6, 30, 22, 0); // midnight CEST
    final serviceDayEpoch = serviceDayUtc.millisecondsSinceEpoch ~/ 1000;
    final nowUtc = DateTime.utc(2026, 7, 1, 10, 0); // 12:00 CEST -> 43200s after midnight

    Map<String, dynamic> depEntry({
      required String tripId,
      required String shortName,
      required String headsign,
      required int depSecondsAfterMidnight,
      String pickupType = 'SCHEDULED',
      bool realtime = true,
      int delay = 0,
    }) {
      return {
        'realtime': realtime,
        'pickupType': pickupType,
        'dropoffType': 'SCHEDULED',
        'scheduledDeparture': depSecondsAfterMidnight - delay,
        'realtimeDeparture': depSecondsAfterMidnight,
        'departureDelay': delay,
        'serviceDay': serviceDayEpoch,
        'headsign': headsign,
        'trip': {
          'gtfsId': tripId,
          'tripHeadsign': headsign,
          'route': {
            'shortName': shortName,
            'mode': 'TRAM',
            'color': 'FFD800',
            'textColor': '000000',
          },
        },
      };
    }

    final stopMap = {
      'name': 'Blaha Lujza tér',
      'routes': [
        {
          'gtfsId': 'r4',
          'shortName': '4',
          'mode': 'TRAM',
          'color': 'FFD800',
          'textColor': '000000',
        },
      ],
      'stoptimesForPatterns': [
        {
          'times': [
            // Past (11:50) -> excluded
            depEntry(tripId: 'past', shortName: '4', headsign: 'Régi', depSecondsAfterMidnight: 42600),
            // Dropoff only -> excluded
            depEntry(tripId: 'drop', shortName: '4', headsign: 'Leszállás', depSecondsAfterMidnight: 43500, pickupType: 'NONE'),
            // Too far (> 2h: 14:05) -> excluded
            depEntry(tripId: 'far', shortName: '4', headsign: 'Messze', depSecondsAfterMidnight: 50700),
            // Valid entries (unsorted)
            depEntry(tripId: 't3', shortName: '6', headsign: 'Móricz', depSecondsAfterMidnight: 44400), // 12:20
            depEntry(tripId: 't1', shortName: '4', headsign: 'Újbuda', depSecondsAfterMidnight: 43260), // 12:01
            depEntry(tripId: 't5', shortName: '4', headsign: 'Ötödik', depSecondsAfterMidnight: 48000), // 13:20
            depEntry(tripId: 't2', shortName: '6', headsign: 'Széll', depSecondsAfterMidnight: 43920, delay: 120), // 12:12
            depEntry(tripId: 't4', shortName: '4', headsign: 'Negyedik', depSecondsAfterMidnight: 47400), // 13:10
            // Duplicate of t1 -> deduped
            depEntry(tripId: 't1', shortName: '4', headsign: 'Újbuda', depSecondsAfterMidnight: 43260),
          ],
        },
      ],
    };

    final info = TripStopQuickInfo.fromGraphqlStopMap(
      stopMap,
      stopId: 'stop1',
      fallbackName: 'Fallback',
      nowUtc: nowUtc,
    );

    expect(info.stopName, 'Blaha Lujza tér');
    expect(info.lines.length, 1);
    expect(info.upcomingDepartures.length, 4);
    expect(info.upcomingDepartures.map((d) => d.headsign).toList(), [
      'Újbuda',
      'Széll',
      'Móricz',
      'Negyedik',
    ]);
    expect(info.upcomingDepartures[0].formattedTime, '12:01');
    expect(info.upcomingDepartures[1].formattedTime, '12:12');
    expect(info.upcomingDepartures[1].delaySeconds, 120);
    expect(info.upcomingDepartures[3].formattedTime, '13:10');
  });

  testWidgets('StopInfoCard renders departures and standalone BackdropFilter',
      (tester) async {
    final nowUtc = DateTime.utc(2026, 7, 1, 10, 0);
    final departures = [
      TripStopQuickDeparture(
        lineLabel: '4',
        usesSpanFont: false,
        backgroundColor: Colors.amber,
        textColor: Colors.black,
        headsign: 'Újbuda',
        departureTime: nowUtc.add(const Duration(seconds: 20)),
        formattedTime: '12:00',
        isRealtime: true,
        delaySeconds: 0,
      ),
      TripStopQuickDeparture(
        lineLabel: '6',
        usesSpanFont: false,
        backgroundColor: Colors.amber,
        textColor: Colors.black,
        headsign: 'Széll Kálmán tér',
        departureTime: nowUtc.add(const Duration(minutes: 12)),
        formattedTime: '12:12',
        isRealtime: true,
        delaySeconds: 120,
      ),
      TripStopQuickDeparture(
        lineLabel: '923',
        usesSpanFont: false,
        backgroundColor: Colors.black,
        textColor: Colors.white,
        headsign: 'Békásmegyer',
        departureTime: nowUtc.add(const Duration(minutes: 85)),
        formattedTime: '13:25',
        isRealtime: false,
        delaySeconds: 0,
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StopInfoCard(
            stopName: 'Blaha Lujza tér',
            lines: const [],
            upcomingDepartures: departures,
            nowUtc: nowUtc,
          ),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('Következő indulások'), findsOneWidget);
    expect(find.text('most'), findsOneWidget);
    expect(find.text('12 p'), findsOneWidget);
    expect(find.text('13:25'), findsOneWidget);
  });

  testWidgets('StopInfoCard shows empty 2-hour message and omits BackdropFilter when embedded',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MapPopupGlassScope(
            child: StopInfoCard(
              stopName: 'Csendes megálló',
              lines: [],
              upcomingDepartures: [],
            ),
          ),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('2 órán belül nem indul járat'), findsOneWidget);
  });
}
