import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/widgets/maps/map_controls.dart';
import 'package:terka/widgets/maps/map_vehicle_filter.dart';

void main() {
  setUp(() {
    AppTexts.setLanguage(AppLanguage.hu);
    SharedPreferences.setMockInitialValues({});
  });

  test('MapVehicleCategory helpers and SharedPreferences round-trip', () async {
    final initial = await loadEnabledMapVehicleCategories();
    expect(initial.length, MapVehicleCategory.values.length);
    expect(isModeEnabled('RAIL', initial), isTrue);
    expect(isModeEnabled('TRAMTRAIN', initial), isTrue);
    expect(isModeEnabled('BUS', initial), isTrue);

    final subset = {MapVehicleCategory.rail, MapVehicleCategory.tram};
    final allowed = allowedModesForCategories(subset);
    expect(allowed, containsAll(['RAIL', 'SUBURBAN_RAILWAY', 'TRAMTRAIN', 'TRAM']));
    expect(allowed, isNot(contains('BUS')));
    expect(isModeEnabled('BUS', subset), isFalse);
    expect(isModeEnabled('TRAM', subset), isTrue);

    await saveEnabledMapVehicleCategories(subset);
    final loaded = await loadEnabledMapVehicleCategories();
    expect(loaded, equals(subset));
  });

  testWidgets('showMapVehicleFilterSheet renders all categories and toggles',
      (tester) async {
    Set<MapVehicleCategory> latest =
        Set<MapVehicleCategory>.from(MapVehicleCategory.values);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showMapVehicleFilterSheet(
                context: context,
                initialEnabled: latest,
                onChanged: (updated) => latest = updated,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Megjelenített járművek'), findsOneWidget);
    for (final cat in MapVehicleCategory.values) {
      expect(find.byKey(Key('vehicle_filter_${cat.name}')), findsOneWidget);
    }

    await tester.tap(find.byKey(const Key('vehicle_filter_bus')));
    await tester.pumpAndSettle();
    expect(latest.contains(MapVehicleCategory.bus), isFalse);
    expect(find.text('Összes'), findsOneWidget);

    await tester.tap(find.text('Összes'));
    await tester.pumpAndSettle();
    expect(latest.length, MapVehicleCategory.values.length);
  });

  testWidgets(
      'MapControls exposes vehicle filter button when expanded and highlights active state',
      (tester) async {
    var filterOpened = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              MapControls(
                controlsBottomInset: 0,
                showRotationControls: true,
                isRotationGestureEnabled: false,
                isRotated: false,
                showMyLocationButton: true,
                isLocating: false,
                onResetNorth: () {},
                onToggleRotation: () {},
                onJumpToCurrentLocation: () {},
                onZoomIn: () {},
                onZoomOut: () {},
                onShowAttribution: () {},
                onOpenVehicleFilter: () => filterOpened = true,
                isVehicleFilterActive: true,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.filter_list_rounded), findsNothing);
    await tester.tap(find.byIcon(Icons.layers));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.filter_list_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.filter_list_rounded));
    await tester.pump();
    expect(filterOpened, isTrue);
  });
}
