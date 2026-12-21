import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/widgets/maps/map_marker_dots.dart';
import 'package:terka/widgets/maps/vehicle_info_card.dart';

void main() {
  setUp(() {
    AppTexts.setLanguage(AppLanguage.hu);
  });

  testWidgets('VehicleInfoCard shows elapsed seconds and ticks every second', (tester) async {
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final lastUpdated = nowSeconds - 5;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VehicleInfoCard(
            lineLabel: '1',
            lineLabelUsesSpanFont: false,
            tripNumberLabel: '1234',
            tripHeadsignLabel: 'Keleti pályaudvar',
            serviceLabel: 'BKK-1234',
            modelLabel: 'Solaris Trollino',
            vehicleSpeed: 35,
            arrivalDelaySeconds: 120,
            nextStopName: 'Blaha Lujza tér',
            markerColor: Colors.blue,
            markerTextColor: Colors.white,
            nextStopStatus: 'IN_TRANSIT_TO',
            lastUpdated: lastUpdated,
          ),
        ),
      ),
    );

    final initialFinder = find.byWidgetPredicate(
      (widget) => widget is Text && widget.data?.contains('másodperce frissült') == true,
    );
    expect(initialFinder, findsOneWidget);
    final initialText = (tester.widget(initialFinder) as Text).data!;
    final match = RegExp(r'(\d+)').firstMatch(initialText);
    expect(match, isNotNull);
    final initialCount = int.parse(match!.group(1)!);

    // Advance 3 seconds
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('${initialCount + 3} másodperce frissült'), findsOneWidget);

    // Advance another 2 seconds
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('${initialCount + 5} másodperce frissült'), findsOneWidget);
  });

  testWidgets('VehicleInfoCard without lastUpdated does not show or tick counter', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: VehicleInfoCard(
            lineLabel: '1',
            lineLabelUsesSpanFont: false,
            tripNumberLabel: '1234',
            tripHeadsignLabel: 'Keleti pályaudvar',
            serviceLabel: 'BKK-1234',
            modelLabel: 'Solaris Trollino',
            vehicleSpeed: 35,
            arrivalDelaySeconds: 120,
            nextStopName: 'Blaha Lujza tér',
            markerColor: Colors.blue,
            markerTextColor: Colors.white,
            nextStopStatus: 'IN_TRANSIT_TO',
            lastUpdated: null,
          ),
        ),
      ),
    );

    expect(find.textContaining('másodperce frissült'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(find.textContaining('másodperce frissült'), findsNothing);
  });

  testWidgets('VehicleInfoCard uses frosted-glass BackdropFilter', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: VehicleInfoCard(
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
    );

    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('MapVehicleDot and MapStopDot render without BackdropFilter', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              MapVehicleDot(
                markerColor: Colors.blue,
                markerTextColor: Colors.white,
                headingDegrees: 45,
              ),
              MapVehicleDot(
                markerColor: Colors.amber,
                markerTextColor: Colors.black,
                headingDegrees: 180,
                isSelected: true,
              ),
              MapStopDot(bearing: 90),
              MapStopDot(bearing: 270, isSelected: true),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byType(MapVehicleDot), findsNWidgets(2));
    expect(find.byType(MapStopDot), findsNWidgets(2));
  });

  testWidgets('MapVehicleDot switches between arrow-only and mode-icon styles', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              MapVehicleDot(
                markerColor: Colors.blue,
                markerTextColor: Colors.white,
                headingDegrees: 0,
                mode: 'RAIL',
                showModeIcon: false,
              ),
              MapVehicleDot(
                markerColor: Colors.blue,
                markerTextColor: Colors.white,
                headingDegrees: 45,
                mode: 'RAIL',
                showModeIcon: true,
              ),
              MapVehicleDot(
                markerColor: Colors.indigo,
                markerTextColor: Colors.white,
                headingDegrees: 90,
                mode: 'BUS',
                showModeIcon: true,
              ),
              MapVehicleDot(
                markerColor: Colors.amber,
                markerTextColor: Colors.black,
                headingDegrees: 180,
                mode: 'TRAM',
                showModeIcon: true,
              ),
              MapVehicleDot(
                markerColor: Colors.orange,
                markerTextColor: Colors.white,
                headingDegrees: 210,
                mode: 'RAIL_REPLACEMENT_BUS',
                showModeIcon: true,
              ),
              MapVehicleDot(
                markerColor: Colors.teal,
                markerTextColor: Colors.white,
                headingDegrees: 270,
                mode: 'FERRY',
                showModeIcon: true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.byIcon(Icons.navigation_rounded), findsOneWidget);
    expect(find.byIcon(Icons.train_rounded), findsOneWidget);
    expect(find.byIcon(Icons.directions_bus_rounded), findsOneWidget);
    expect(find.byIcon(Icons.tram_rounded), findsOneWidget);
    expect(find.byIcon(Icons.bus_alert_rounded), findsOneWidget);
    expect(find.byIcon(Icons.directions_boat_rounded), findsOneWidget);
  });
}
