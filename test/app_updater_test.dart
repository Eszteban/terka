import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:terka/services/app_updater_service.dart';
import 'package:terka/theme/app_texts.dart';
import 'package:terka/widgets/app_updater_card.dart';

void main() {
  setUp(() {
    AppTexts.setLanguage(AppLanguage.hu);
  });

  group('AppUpdaterService.compareVersions', () {
    test('handles v prefixes, build metadata, and multi-part cores', () {
      expect(AppUpdaterService.compareVersions('v26.51.0', '26.51.0+265100'), 0);
      expect(AppUpdaterService.compareVersions('26.52.0', '26.51.9'), greaterThan(0));
      expect(AppUpdaterService.compareVersions('26.50.1', '26.51.0'), lessThan(0));
      expect(
        AppUpdaterService.isVersionNewer(current: '26.51.0-f+265100', latest: '26.52.0'),
        isTrue,
      );
      expect(
        AppUpdaterService.isVersionNewer(current: '26.51.0', latest: '26.51.0'),
        isFalse,
      );
    });

    test('handles prerelease suffixes properly', () {
      expect(AppUpdaterService.compareVersions('26.51.0', '26.51.0-f'), greaterThan(0));
      expect(AppUpdaterService.compareVersions('26.51.0-f', '26.51.0-a'), greaterThan(0));
      expect(AppUpdaterService.compareVersions('26.51.0-f', '26.51.0-f'), 0);
      expect(AppUpdaterService.compareVersions('26.52.0-a', '26.51.0'), greaterThan(0));
      expect(
        AppUpdaterService.isVersionNewer(current: '26.51.0-f', latest: '26.51.0'),
        isTrue,
      );
      expect(
        AppUpdaterService.isVersionNewer(current: '26.51.0', latest: '26.51.0-f'),
        isFalse,
      );
    });
  });

  group('AppUpdaterService.checkForUpdate', () {
    test('parses latest release with APK asset and detects update', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), AppUpdaterService.latestReleaseApiUrl);
        return http.Response(
          jsonEncode({
            'tag_name': 'v26.52.0',
            'name': 'TERKA 26.52.0',
            'body': '- Új frissítő',
            'html_url': 'https://github.com/Eszteban/terka/releases/tag/v26.52.0',
            'prerelease': false,
            'draft': false,
            'assets': [
              {
                'name': 'terka_26_52_0.apk',
                'browser_download_url':
                    'https://github.com/Eszteban/terka/releases/download/v26.52.0/terka_26_52_0.apk',
                'size': 25000000,
              },
            ],
          }),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = AppUpdaterService(
        httpClient: client,
        canInstallApkDirectly: true,
      );
      final result = await service.checkForUpdate(
        currentVersionOverride: '26.51.0-f',
      );

      expect(result.hasUpdate, isTrue);
      expect(result.latestRelease, isNotNull);
      expect(result.latestRelease!.tagName, 'v26.52.0');
      expect(result.latestRelease!.apkFileName, 'terka_26_52_0.apk');
      expect(result.latestRelease!.apkSizeBytes, 25000000);
      expect(result.latestRelease!.hasApkAsset, isTrue);
      service.dispose();
    });

    test('falls back to releases list on 404 and skips drafts', () async {
      final client = MockClient((request) async {
        if (request.url.toString() == AppUpdaterService.latestReleaseApiUrl) {
          return http.Response('Not Found', 404);
        }
        expect(request.url.toString(), AppUpdaterService.releasesListApiUrl);
        return http.Response(
          jsonEncode([
            {'tag_name': 'v26.53.0-draft', 'draft': true, 'assets': []},
            {
              'tag_name': 'v26.52.0-rc1',
              'name': 'RC1',
              'body': 'Teszt',
              'html_url': 'https://github.com/Eszteban/terka/releases/tag/v26.52.0-rc1',
              'prerelease': true,
              'draft': false,
              'assets': [],
            },
          ]),
          200,
        );
      });

      final service = AppUpdaterService(
        httpClient: client,
        canInstallApkDirectly: false,
      );
      final result = await service.checkForUpdate(
        currentVersionOverride: '26.51.0',
      );

      expect(result.hasUpdate, isTrue);
      expect(result.latestRelease!.tagName, 'v26.52.0-rc1');
      expect(result.latestRelease!.isPrerelease, isTrue);
      service.dispose();
    });

    test('throws AppUpdaterException on non-200/404 response', () async {
      final client = MockClient((_) async => http.Response('Server Error', 500));
      final service = AppUpdaterService(httpClient: client);

      expect(
        () => service.checkForUpdate(currentVersionOverride: '26.51.0'),
        throwsA(isA<AppUpdaterException>()),
      );
      service.dispose();
    });
  });

  group('AppUpdaterCard', () {
    testWidgets('checks and displays available update with release notes',
        (tester) async {
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'tag_name': 'v26.52.0',
            'name': '26.52.0',
            'body': 'Hibajavítások',
            'html_url': 'https://github.com/Eszteban/terka/releases/tag/v26.52.0',
            'assets': [
              {
                'name': 'terka_26_52_0.apk',
                'browser_download_url':
                    'https://github.com/Eszteban/terka/releases/download/v26.52.0/terka_26_52_0.apk',
                'size': 20971520,
              },
            ],
          }),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final service = AppUpdaterService(
        httpClient: client,
        canInstallApkDirectly: true,
      );
      addTearDown(service.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppUpdaterCard(
              updaterService: service,
              initialCurrentVersion: '26.51.0-f',
            ),
          ),
        ),
      );

      expect(find.text('Jelenlegi verzió: 26.51.0-f'), findsOneWidget);
      await tester.tap(find.byKey(const Key('updater_check_button')));
      await tester.pumpAndSettle();

      expect(find.text('Új verzió érhető el: v26.52.0'), findsOneWidget);
      expect(find.text('Hibajavítások'), findsOneWidget);
      expect(find.text('Letöltés és telepítés'), findsOneWidget);
    });

    testWidgets('displays up-to-date banner when no newer version exists',
        (tester) async {
      final client = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'tag_name': 'v26.51.0-f',
            'name': '26.51.0-f',
            'body': '',
            'html_url': 'https://github.com/Eszteban/terka/releases/tag/v26.51.0-f',
            'assets': [],
          }),
          200,
        );
      });
      final service = AppUpdaterService(
        httpClient: client,
        canInstallApkDirectly: false,
      );
      addTearDown(service.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppUpdaterCard(
              updaterService: service,
              initialCurrentVersion: '26.51.0-f',
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('updater_check_button')));
      await tester.pumpAndSettle();

      expect(find.text('A legfrissebb verziót használod.'), findsOneWidget);
    });

    testWidgets('displays error message and retry button on failure',
        (tester) async {
      final client = MockClient((_) async => http.Response('error', 503));
      final service = AppUpdaterService(httpClient: client);
      addTearDown(service.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppUpdaterCard(
              updaterService: service,
              initialCurrentVersion: '26.51.0-f',
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('updater_check_button')));
      await tester.pumpAndSettle();

      expect(find.text('Nem sikerült ellenőrizni a frissítéseket.'), findsOneWidget);
      expect(find.text('Újrapróbálás'), findsOneWidget);
    });
  });
}
