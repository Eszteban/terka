import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/widgets/maps/map_location_info_card.dart';
import 'package:terka/widgets/maps/map_marker_dots.dart';
import 'package:terka/widgets/maps/map_popup_overlay.dart';
import 'package:terka/widgets/maps/vehicle_info_card.dart';

void main() {
  setUp(() {
    AppTexts.setLanguage(AppLanguage.hu);
  });

  testWidgets('VehicleInfoCard omits own BackdropFilter inside MapPopupGlassScope',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MapPopupGlassScope(
            child: VehicleInfoCard(
              lineLabel: '1',
              lineLabelUsesSpanFont: false,
              tripNumberLabel: '1234',
              tripHeadsignLabel: 'Keleti pályaudvar',
              serviceLabel: 'BKK-1234',
              modelLabel: 'Solaris Trollino',
              vehicleSpeed: 35,
              arrivalDelaySeconds: 0,
              nextStopName: 'Blaha Lujza tér',
              markerColor: Colors.blue,
              markerTextColor: Colors.white,
              nextStopStatus: 'IN_TRANSIT_TO',
            ),
          ),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('1234'), findsOneWidget);
  });

  testWidgets('MapPopupOverlayLayer attaches when dot is visible on screen',
      (tester) async {
    const center = LatLng(47.4979, 19.0402);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 700,
            child: FlutterMap(
              options: const MapOptions(
                initialCenter: center,
                initialZoom: 14,
              ),
              children: [
                MapPopupOverlayLayer(
                  anchorPoint: center,
                  auraRadius: 24,
                  accentColor: Colors.blue,
                  dotHitSize: MapVehicleDot.size,
                  safeAreaPadding: const EdgeInsets.fromLTRB(16, 76, 16, 98),
                  dotWidget: const MapVehicleDot(
                    markerColor: Colors.blue,
                    markerTextColor: Colors.white,
                    headingDegrees: 0,
                    isSelected: true,
                  ),
                  content: const SizedBox(
                    width: 240,
                    height: 110,
                    child: Text('Teszt jármű'),
                  ),
                  onDotTap: () {},
                  onConsumeMapTap: () {},
                  onRecenterRequested: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Teszt jármű'), findsOneWidget);
    expect(find.byKey(const Key('popup_recenter_button')), findsNothing);
  });

  testWidgets(
      'MapPopupOverlayLayer detaches, stays clamped, and shows recenter button when dot is off-screen',
      (tester) async {
    var recenterTapped = false;
    const mapCenter = LatLng(47.4979, 19.0402);
    const farAnchor = LatLng(48.2000, 19.8000);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 700,
            child: FlutterMap(
              options: const MapOptions(
                initialCenter: mapCenter,
                initialZoom: 14,
              ),
              children: [
                MapPopupOverlayLayer(
                  anchorPoint: farAnchor,
                  auraRadius: 24,
                  accentColor: Colors.blue,
                  dotHitSize: MapVehicleDot.size,
                  safeAreaPadding: const EdgeInsets.fromLTRB(16, 76, 16, 98),
                  dotWidget: const MapVehicleDot(
                    markerColor: Colors.blue,
                    markerTextColor: Colors.white,
                    headingDegrees: 0,
                    isSelected: true,
                  ),
                  content: const SizedBox(
                    width: 240,
                    height: 110,
                    child: Text('Messzi jármű'),
                  ),
                  onDotTap: () {},
                  onConsumeMapTap: () {},
                  onRecenterRequested: () => recenterTapped = true,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final cardRect = tester.getRect(find.text('Messzi jármű'));
    expect(cardRect.left, greaterThanOrEqualTo(16));
    expect(cardRect.right, lessThanOrEqualTo(384));
    expect(cardRect.top, greaterThanOrEqualTo(76));
    expect(cardRect.bottom, lessThanOrEqualTo(602));

    final recenterFinder = find.byKey(const Key('popup_recenter_button'));
    expect(recenterFinder, findsOneWidget);
    await tester.tap(recenterFinder);
    await tester.pump();
    expect(recenterTapped, isTrue);
  });

  testWidgets(
      'MapLocationInfoCard renders frosted glass standalone and handles actions',
      (tester) async {
    var fromTapped = false;
    var toTapped = false;
    const point = LatLng(47.49791, 19.04023);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapLocationInfoCard(
            point: point,
            locationName: 'Kossuth Lajos tér, Budapest',
            onPlanFrom: () => fromTapped = true,
            onPlanTo: () => toTapped = true,
          ),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(find.text('Kossuth Lajos tér, Budapest'), findsOneWidget);
    expect(find.text('47.49791, 19.04023'), findsOneWidget);

    await tester.tap(find.text('Tervezés innen'));
    await tester.pump();
    expect(fromTapped, isTrue);

    await tester.tap(find.text('Tervezés ide'));
    await tester.pump();
    expect(toTapped, isTrue);
  });

  testWidgets(
      'MapLocationInfoCard omits BackdropFilter inside MapPopupGlassScope and shows loading state',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MapPopupGlassScope(
            child: MapLocationInfoCard(
              point: const LatLng(47.49791, 19.04023),
              locationName: null,
              isLoading: true,
              onPlanFrom: () {},
              onPlanTo: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Cím betöltése...'), findsOneWidget);
  });
}
