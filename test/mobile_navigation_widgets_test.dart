import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terka/controllers/route_planner_cubit.dart';
import 'package:terka/injection_container.dart';
import 'package:terka/models/suggestion_entry.dart';
import 'package:terka/repositories/search_repository.dart';
import 'package:terka/repositories/transit_repository.dart';
import 'package:terka/screens/main/widgets/unified_search_overlay.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/widgets/forms/route_plan_form.dart';
import 'package:terka/widgets/navigation/mobile_bottom_capsule.dart';

class _FakeSearchRepository implements SearchRepository {
  @override
  Future<List<SuggestionEntry>> searchAddresses(String query) async => const [];

  @override
  Future<List<SuggestionEntry>> searchAll({
    required String query,
    bool includeStops = true,
    bool includeAddresses = true,
    bool includeLines = false,
    bool isCurrentLocationEnabled = false,
  }) async =>
      const [];

  @override
  Future<List<SuggestionEntry>> searchLines(String query) async => const [];

  @override
  Future<List<SuggestionEntry>> searchStations(String query) async => const [];
}

class _FakeTransitRepository implements TransitRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() async {
    AppTexts.setLanguage(AppLanguage.hu);
    await sl.reset();
    sl.registerLazySingleton<SearchRepository>(() => _FakeSearchRepository());
  });

  testWidgets('MobileBottomCapsule renders 3 labeled tabs and reports taps',
      (tester) async {
    int? selectedTab;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileBottomCapsule(
            selectedIndex: 0,
            onSelectTab: (index) => selectedTab = index,
          ),
        ),
      ),
    );

    expect(find.text('Térkép'), findsOneWidget);
    expect(find.text('Hírek'), findsOneWidget);
    expect(find.text('Profil'), findsOneWidget);

    await tester.tap(find.text('Hírek'));
    await tester.pump();
    expect(selectedTab, 1);

    await tester.tap(find.text('Profil'));
    await tester.pump();
    expect(selectedTab, 2);

    await tester.tap(find.text('Térkép'));
    await tester.pump();
    expect(selectedTab, 0);
  });

  testWidgets(
      'UnifiedSearchOverlay shows route planner button only when focused on mobile',
      (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    String? plannedQuery;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UnifiedSearchOverlay(
            focusNode: focusNode,
            onSuggestionSelected: (_) {},
            onPlanRouteTap: (query) => plannedQuery = query,
          ),
        ),
      ),
    );

    // Unfocused: plan route and filter buttons are hidden.
    expect(find.byKey(const Key('search_plan_route_button')), findsNothing);
    expect(find.byKey(const Key('search_filter_button')), findsNothing);

    // Focus search field -> plan route and filter buttons appear.
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search_plan_route_button')), findsOneWidget);
    expect(find.byKey(const Key('search_filter_button')), findsOneWidget);

    // Enter text and tap plan route button -> callback receives query text.
    await tester.enterText(find.byType(TextField), 'Nyugati');
    await tester.pump();
    await tester.tap(find.byKey(const Key('search_plan_route_button')));
    await tester.pumpAndSettle();
    expect(plannedQuery, 'Nyugati');
  });

  testWidgets(
      'UnifiedSearchOverlay never shows route planner button in desktop mode',
      (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UnifiedSearchOverlay(
            width: 380,
            focusNode: focusNode,
            onSuggestionSelected: (_) {},
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('search_filter_button')), findsNothing);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('search_plan_route_button')), findsNothing);
    expect(find.byKey(const Key('search_filter_button')), findsOneWidget);
  });

  testWidgets(
      'RoutePlanForm with useIconSubmitButton shows icon-only submit button',
      (tester) async {
    final fromController = TextEditingController();
    final toController = TextEditingController();
    addTearDown(fromController.dispose);
    addTearDown(toController.dispose);

    final cubit = RoutePlannerCubit(transitRepository: _FakeTransitRepository());
    addTearDown(cubit.close);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BlocProvider<RoutePlannerCubit>.value(
            value: cubit,
            child: RoutePlanForm(
              fromController: fromController,
              toController: toController,
              selectedDate: null,
              transfers: 5,
              maxWalk: 1000,
              selectedTransportModes: const {'Vonat'},
              ticketWatch: false,
              useIconSubmitButton: true,
              initialToText: 'Keleti pályaudvar',
              onSearch: (_) {},
              onPickDate: () {},
              onTransfersChanged: (_) {},
              onMaxWalkChanged: (_) {},
              onTransportModeToggle: (_) {},
              onTicketWatchChanged: (_) {},
              onLoadingChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('route_plan_icon_submit')), findsOneWidget);
    expect(find.text(AppTexts.formSearch), findsNothing);
    expect(toController.text, 'Keleti pályaudvar');
  });
}
