import 'package:flutter_test/flutter_test.dart';
import 'package:nm_flat/core/domain/app_update.dart';

void main() {
  group('AppUpdateManifest.tryParse', () {
    const validSha =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

    test('parses valid manifest with split ABIs', () {
      final manifest = AppUpdateManifest.tryParse({
        'version': '1.9.0',
        'versionCode': 1009000,
        'notes': 'Self-update support',
        'publishedAt': '2026-11-30T18:00:00Z',
        'apks': {
          'arm64-v8a': {
            'url':
                '${kAllowedUpdateUrlPrefix}download/v1.9.0/illam-v1.9.0-arm64-v8a.apk',
            'sha256': validSha.toUpperCase(),
            'sizeBytes': 59000000,
          },
          'armeabi-v7a': {
            'url':
                '${kAllowedUpdateUrlPrefix}download/v1.9.0/illam-v1.9.0-armeabi-v7a.apk',
            'sha256': validSha,
            'sizeBytes': 52000000,
          },
        },
      });

      expect(manifest, isNotNull);
      expect(manifest!.version, '1.9.0');
      expect(manifest.versionCode, 1009000);
      expect(manifest.notes, 'Self-update support');
      expect(manifest.assets['arm64-v8a']?.sha256, validSha);
      expect(manifest.assets['arm64-v8a']?.sizeBytes, 59000000);
      expect(manifest.assets.length, 2);
    });

    test('rejects unpinned download URLs or malformed SHA-256 digests', () {
      final manifest = AppUpdateManifest.tryParse({
        'version': '1.9.0',
        'versionCode': 1009000,
        'apks': {
          'arm64-v8a': {
            'url': 'https://evil.example.com/illam.apk',
            'sha256': validSha,
            'sizeBytes': 123,
          },
          'armeabi-v7a': {
            'url':
                '${kAllowedUpdateUrlPrefix}download/v1.9.0/illam-v1.9.0-armeabi-v7a.apk',
            'sha256': 'too-short',
            'sizeBytes': 123,
          },
        },
      });
      expect(manifest, isNull);
    });
  });

  group('isUpdateAvailable', () {
    const validSha =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
    final manifest = const AppUpdateManifest(
      version: '1.9.0',
      versionCode: 1009000,
      notes: '',
      assets: {
        'arm64-v8a': AppUpdateAsset(
          abi: 'arm64-v8a',
          url:
              '${kAllowedUpdateUrlPrefix}download/v1.9.0/illam-v1.9.0-arm64-v8a.apk',
          sha256: validSha,
          sizeBytes: 1000,
        ),
      },
    );

    test('compares versionCode when installed buildNumber > 1', () {
      expect(
        isUpdateAvailable(
          currentVersion: '1.8.1',
          currentBuildNumber: 1008001,
          manifest: manifest,
        ),
        isTrue,
      );
      expect(
        isUpdateAvailable(
          currentVersion: '1.9.0',
          currentBuildNumber: 1009000,
          manifest: manifest,
        ),
        isFalse,
      );
    });

    test('falls back to semver comparison for default 1.0.0+1 builds', () {
      expect(
        isUpdateAvailable(
          currentVersion: '1.0.0',
          currentBuildNumber: 1,
          manifest: manifest,
        ),
        isTrue,
      );
    });
  });

  group('pickApkAssetForAbis & shouldAutoCheckUpdate', () {
    const shaA =
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    const shaB =
        'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

    test('picks first matching ABI in OS preference order', () {
      const arm64 = AppUpdateAsset(
        abi: 'arm64-v8a',
        url: '${kAllowedUpdateUrlPrefix}download/v1.9.0/arm64.apk',
        sha256: shaA,
        sizeBytes: 20,
      );
      const arm32 = AppUpdateAsset(
        abi: 'armeabi-v7a',
        url: '${kAllowedUpdateUrlPrefix}download/v1.9.0/arm32.apk',
        sha256: shaB,
        sizeBytes: 10,
      );
      const manifest = AppUpdateManifest(
        version: '1.9.0',
        versionCode: 1009000,
        notes: '',
        assets: {'armeabi-v7a': arm32, 'arm64-v8a': arm64},
      );

      expect(
        pickApkAssetForAbis(manifest, ['arm64-v8a', 'armeabi-v7a']),
        arm64,
      );
      expect(
        pickApkAssetForAbis(manifest, ['armeabi-v7a', 'arm64-v8a']),
        arm32,
      );
      expect(pickApkAssetForAbis(manifest, ['mips']), isNull);
    });

    test('throttles auto checks to 24h', () {
      const dayMs = 24 * 60 * 60 * 1000;
      expect(shouldAutoCheckUpdate(nowMs: 1000, lastCheckAtMs: 0), isTrue);
      expect(
        shouldAutoCheckUpdate(nowMs: dayMs - 1, lastCheckAtMs: 0),
        isTrue,
      );
      expect(
        shouldAutoCheckUpdate(nowMs: 1000 + dayMs - 1, lastCheckAtMs: 1000),
        isFalse,
      );
      expect(
        shouldAutoCheckUpdate(nowMs: 1000 + dayMs, lastCheckAtMs: 1000),
        isTrue,
      );
    });
  });
}
