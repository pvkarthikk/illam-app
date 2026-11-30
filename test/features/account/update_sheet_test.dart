import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/prefs/device_prefs.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/app_update.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/clock.dart';
import 'package:nm_flat/core/update/self_update_bridge.dart';
import 'package:nm_flat/core/update/self_update_service.dart';
import 'package:nm_flat/features/account/appearance_controller.dart';
import 'package:nm_flat/features/account/profile_parts.dart';
import 'package:nm_flat/features/account/update_controller.dart';
import 'package:nm_flat/features/account/update_sheet.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

class _TestUpdateBridge implements SelfUpdateBridge {
  _TestUpdateBridge({required this.canInstall});

  bool canInstall;
  bool openedSettings = false;
  final List<String> launchedApkPaths = [];

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<bool> installApk(String filePath) async {
    launchedApkPaths.add(filePath);
    return true;
  }

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<bool> openInstallPermissionSettings() async {
    openedSettings = true;
    return true;
  }

  @override
  Future<List<String>> supportedAbis() async => const ['arm64-v8a'];
}

class _FakeSelfUpdateService extends SelfUpdateService {
  _FakeSelfUpdateService({
    required super.bridge,
    required this.manifest,
  });

  final AppUpdateManifest manifest;
  final Set<String> _cachedPaths = {};

  @override
  Future<AppUpdateManifest> fetchLatestManifest() async => manifest;

  @override
  Future<String> downloadAndVerify(
    AppUpdateAsset asset, {
    required String version,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    onProgress?.call(asset.sizeBytes ~/ 2, asset.sizeBytes);
    const fakePath = '/cache/updates/illam-v1.9.0-arm64-v8a.apk';
    _cachedPaths.add(fakePath);
    return fakePath;
  }

  @override
  bool hasApkFile(String filePath) => _cachedPaths.contains(filePath);
}

void main() {
  testWidgets(
    'ProfileFooter shows Check for updates only when selfUpdateEnabled is true',
    (tester) async {
      final prefs = await DevicePrefs.inMemory();

      Widget harness({required bool enabled}) => ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          appVersionProvider.overrideWith((_) async => '1.8.1 (1008001)'),
        ],
        child: MaterialApp(
          theme: NestTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProfileFooter(selfUpdateEnabled: enabled),
            ),
          ),
        ),
      );

      await tester.pumpWidget(harness(enabled: false));
      await tester.pumpAndSettle();
      expect(find.text('Version'), findsOneWidget);
      expect(find.text('Check for updates'), findsNothing);

      await tester.pumpWidget(harness(enabled: true));
      await tester.pumpAndSettle();
      expect(find.text('Check for updates'), findsOneWidget);
    },
  );

  testWidgets(
    'Update sheet flows through available -> permission needed -> install now',
    (tester) async {
      final prefs = await DevicePrefs.inMemory();
      final clock = FixedClock(DateTime(2026, 11, 30, 12, 0));
      const manifest = AppUpdateManifest(
        version: '1.9.0',
        versionCode: 1009000,
        notes: 'In-app release updater',
        assets: {
          'arm64-v8a': AppUpdateAsset(
            abi: 'arm64-v8a',
            url:
                '${kAllowedUpdateUrlPrefix}download/v1.9.0/illam-v1.9.0-arm64-v8a.apk',
            sha256:
                '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
            sizeBytes: 56 * 1024 * 1024,
          ),
        },
      );

      final bridge = _TestUpdateBridge(canInstall: false);
      final service = _FakeSelfUpdateService(
        bridge: bridge,
        manifest: manifest,
      );

      final container = ProviderContainer(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          clockProvider.overrideWithValue(clock),
          selfUpdateBridgeProvider.overrideWithValue(bridge),
          selfUpdateServiceProvider.overrideWithValue(service),
          appVersionNameProvider.overrideWith((_) async => '1.8.1'),
          appBuildNumberProvider.overrideWith((_) async => 1008001),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(updateControllerProvider.notifier)
          .checkForUpdate(forceEnabledForTest: true);
      expect(
        container.read(updateControllerProvider).status,
        UpdateStatus.available,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: NestTheme.light(),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => Center(
                  child: ElevatedButton(
                    onPressed: () => showAppUpdateSheet(context, ref),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Illam v1.9.0 is available'), findsOneWidget);
      expect(find.text('Download size: 56.0 MB'), findsOneWidget);
      expect(find.text('In-app release updater'), findsOneWidget);

      await tester.tap(find.text('Download & install'));
      await tester.pumpAndSettle();

      expect(find.text('One-time Android permission'), findsOneWidget);
      expect(bridge.launchedApkPaths, isEmpty);

      await tester.tap(find.text('Open settings'));
      await tester.pumpAndSettle();
      expect(bridge.openedSettings, isTrue);

      bridge.canInstall = true;
      await tester.tap(find.text('Install now'));
      await tester.pumpAndSettle();

      expect(find.text('Opening Android installer…'), findsOneWidget);
      expect(bridge.launchedApkPaths, [
        '/cache/updates/illam-v1.9.0-arm64-v8a.apk',
      ]);
    },
  );
}
