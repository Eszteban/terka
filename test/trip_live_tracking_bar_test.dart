import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terka/controllers/trip_details_cubit.dart';
import 'package:terka/models/stop_point.dart';
import 'package:terka/models/trip_stop_time.dart';
import 'package:terka/screens/trip_details/widgets/trip_live_tracking_bar.dart';
import 'package:terka/services/live_trip_tracker/live_trip_tracker.dart';
import 'package:terka/theme/terka_semantic_colors.dart';
import 'package:terka/widgets/tables/trip_stop_times_list.dart';

Widget _wrap(Widget child, {Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: ThemeData(
      brightness: brightness,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF8D4B20),
        brightness: brightness,
      ),
      extensions: [
        brightness == Brightness.dark
            ? TerkaSemanticColors.dark
            : TerkaSemanticColors.light,
      ],
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  final t0 = DateTime.utc(2026, 12, 22, 10, 0);
  final currentStop = TripStop(
    stopId: 'S1',
    stopSequence: 1,
    lat: 47.498,
    lon: 19.04,
    arrivalTime: t0,
    departureTime: t0,
    name: 'Keleti pályaudvar',
  );
  final nextStop = TripStop(
    stopId: 'S2',
    stopSequence: 2,
    lat: 47.5,
    lon: 19.05,
    arrivalTime: t0.add(const Duration(minutes: 3)),
    departureTime: t0.add(const Duration(minutes: 3)),
    name: 'Kelenföld',
  );

  group('formatLiveDelayText', () {
    test('formats null, early, on-time, and delayed seconds in Hungarian', () {
      expect(formatLiveDelayText(null), 'Késés számítása…');
      expect(formatLiveDelayText(-120), '2 perc sietés');
      expect(formatLiveDelayText(-60), '1 perc sietés');
      expect(formatLiveDelayText(-59), 'Pontos');
      expect(formatLiveDelayText(0), 'Pontos');
      expect(formatLiveDelayText(59), 'Pontos');
      expect(formatLiveDelayText(60), '+1 perc késés');
      expect(formatLiveDelayText(120), '+2 perc késés');
      expect(formatLiveDelayText(300), '+5 perc késés');
    });
  });

  group('TripLiveTrackingBar', () {
    testWidgets('shows start button when inactive and triggers onStart',
        (tester) async {
      var startTapped = false;

      await tester.pumpWidget(
        _wrap(
          TripLiveTrackingBar(
            state: TripDetailsLoaded(trip: const {}),
            onStart: () => startTapped = true,
            onStop: () {},
            onContinueDetour: () {},
            onDismissStopBanner: () {},
            onDismissBatteryHint: () {},
          ),
        ),
      );

      expect(find.text('Felszálltam – Élő követés'), findsOneWidget);
      await tester.tap(find.text('Felszálltam – Élő követés'));
      expect(startTapped, isTrue);
    });

    testWidgets(
        'shows waiting indicator and stop button in waitingForBoarding state',
        (tester) async {
      var stopTapped = false;

      await tester.pumpWidget(
        _wrap(
          TripLiveTrackingBar(
            state: TripDetailsLoaded(
              trip: const {},
              isLiveTrackingActive: true,
              liveTrackerState: TrackerState.waitingForBoarding,
              liveNextStop: nextStop,
            ),
            onStart: () {},
            onStop: () => stopTapped = true,
            onContinueDetour: () {},
            onDismissStopBanner: () {},
            onDismissBatteryHint: () {},
          ),
        ),
      );

      expect(find.text('Várakozás az elindulásra…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Következő: Kelenföld'), findsOneWidget);
      await tester.tap(find.text('Leállítás'));
      expect(stopTapped, isTrue);
    });

    testWidgets(
        'shows Megállóban when liveIsAtStop is true and Következő when in transit',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          TripLiveTrackingBar(
            state: TripDetailsLoaded(
              trip: const {},
              isLiveTrackingActive: true,
              liveTrackerState: TrackerState.tracking,
              liveIsAtStop: true,
              liveCurrentStop: currentStop,
              liveNextStop: nextStop,
              liveDelaySeconds: 0,
              liveDelaySource: DelaySource.stopGeofence,
            ),
            onStart: () {},
            onStop: () {},
            onContinueDetour: () {},
            onDismissStopBanner: () {},
            onDismissBatteryHint: () {},
          ),
        ),
      );

      expect(find.text('Megállóban: Keleti pályaudvar'), findsOneWidget);
      expect(find.text('Következő: Kelenföld'), findsNothing);

      await tester.pumpWidget(
        _wrap(
          TripLiveTrackingBar(
            state: TripDetailsLoaded(
              trip: const {},
              isLiveTrackingActive: true,
              liveTrackerState: TrackerState.tracking,
              liveIsAtStop: false,
              liveCurrentStop: currentStop,
              liveNextStop: nextStop,
              liveDelaySeconds: 120,
              liveDelaySource: DelaySource.shapeInterpolated,
            ),
            onStart: () {},
            onStop: () {},
            onContinueDetour: () {},
            onDismissStopBanner: () {},
            onDismissBatteryHint: () {},
          ),
          brightness: Brightness.dark,
        ),
      );

      expect(find.text('Következő: Kelenföld'), findsOneWidget);
      expect(find.text('Megállóban: Keleti pályaudvar'), findsNothing);
      expect(find.text('+2 perc késés'), findsOneWidget);
      expect(find.text('Útvonalból becsülve'), findsOneWidget);
    });

    testWidgets('shows anomaly prompt with detour continue and stop buttons',
        (tester) async {
      var continued = false;
      var stopped = false;

      await tester.pumpWidget(
        _wrap(
          TripLiveTrackingBar(
            state: TripDetailsLoaded(
              trip: const {},
              isLiveTrackingActive: true,
              liveTrackerState: TrackerState.tracking,
              liveAnomaly: TrackingAnomaly.detourDetected,
              liveCurrentStop: currentStop,
              liveNextStop: nextStop,
            ),
            onStart: () {},
            onStop: () => stopped = true,
            onContinueDetour: () => continued = true,
            onDismissStopBanner: () {},
            onDismissBatteryHint: () {},
          ),
        ),
      );

      expect(find.text('Még kövess (terelés)'), findsOneWidget);
      expect(find.text('Leszálltam (Leállítás)'), findsOneWidget);

      await tester.tap(find.text('Még kövess (terelés)'));
      expect(continued, isTrue);

      await tester.tap(find.text('Leszálltam (Leállítás)'));
      expect(stopped, isTrue);
    });

    testWidgets('shows dismissible battery optimization hint when active',
        (tester) async {
      var dismissed = false;

      await tester.pumpWidget(
        _wrap(
          TripLiveTrackingBar(
            state: TripDetailsLoaded(
              trip: const {},
              isLiveTrackingActive: true,
              liveTrackerState: TrackerState.waitingForBoarding,
              shouldShowBatteryOptimizationHint: true,
            ),
            onStart: () {},
            onStop: () {},
            onContinueDetour: () {},
            onDismissStopBanner: () {},
            onDismissBatteryHint: () => dismissed = true,
          ),
        ),
      );

      expect(
        find.textContaining('akkumulátor-optimalizálást'),
        findsOneWidget,
      );
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(dismissed, isTrue);
    });
  });

  group('TripStopTimesList live highlight & timetable updates', () {
    final serviceDay = '20261222';
    final baseSec = 10 * 3600; // 10:00

    final stopTimes = [
      TripStopTime(
        stop: const StopPoint(id: 's1', name: 'Keleti', platformCode: ''),
        scheduledArrival: baseSec,
        scheduledDeparture: baseSec,
        isRealtime: false,
      ),
      TripStopTime(
        stop: const StopPoint(id: 's2', name: 'Kelenföld', platformCode: ''),
        scheduledArrival: baseSec + 600, // 10:10
        scheduledDeparture: baseSec + 600,
        isRealtime: false,
      ),
      TripStopTime(
        stop: const StopPoint(id: 's3', name: 'Győr', platformCode: ''),
        scheduledArrival: baseSec + 1800, // 10:30
        scheduledDeparture: baseSec + 1800,
        isRealtime: false,
      ),
    ];

    testWidgets(
        'highlights only current stop at stop, updates recorded arrival/departure and propagates delay to upcoming stops',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: TripStopTimesList(
              stopTimes: stopTimes,
              serviceDay: serviceDay,
              isLiveTrackingActive: true,
              liveCurrentStopIndex: 0,
              liveNextStopId: 's2',
              liveIsAtStop: true,
              liveDelaySeconds: 180, // +3 min
              liveRecordedStopTimings: const {
                0: RecordedStopTiming(
                  stopId: 's1',
                  stopIndex: 0,
                  arrivalDelaySeconds: 60, // 10:01
                  departureDelaySeconds: 180, // 10:03
                ),
              },
              onStopTap: ({
                required initialStopPoint,
                required stopId,
                required stopName,
              }) {},
            ),
          ),
        ),
      );

      // Only the current stop icon is shown while stopped at S1.
      expect(find.byIcon(Icons.place_rounded), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);

      // Recorded arrival (10:01) & departure (10:03) rendered for S1.
      expect(find.textContaining('10:01'), findsOneWidget);
      expect(find.textContaining('10:03'), findsOneWidget);

      // Upcoming stops updated with +3 min live delay (10:13, 10:33).
      expect(find.textContaining('10:13'), findsOneWidget);
      expect(find.textContaining('10:33'), findsOneWidget);

      // When moving between stops, only the next stop icon is shown.
      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: TripStopTimesList(
              stopTimes: stopTimes,
              serviceDay: serviceDay,
              isLiveTrackingActive: true,
              liveCurrentStopIndex: 0,
              liveNextStopId: 's2',
              liveIsAtStop: false,
              liveDelaySeconds: 180,
              onStopTap: ({
                required initialStopPoint,
                required stopId,
                required stopName,
              }) {},
            ),
          ),
        ),
      );

      expect(find.byIcon(Icons.place_rounded), findsNothing);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
    });
  });
}
