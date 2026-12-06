import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:nm_flat/core/domain/changelog.dart';
import 'package:nm_flat/features/account/whats_new_sheet.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

void main() {
  test('compareSemver compares major.minor.patch cleanly', () {
    expect(compareSemver('1.7.0', '1.6.0'), greaterThan(0));
    expect(compareSemver('v1.7.0+1', '1.7.0'), 0);
    expect(compareSemver('1.5.0', '1.7.0'), lessThan(0));
  });

  test('unseenReleaseNotes shows only when upgraded after onboarding', () {
    expect(
      unseenReleaseNotes(
        currentVersion: '1.7.0',
        lastSeenVersion: null,
        hasCompletedOnboarding: false,
      ),
      isEmpty,
    );

    expect(
      unseenReleaseNotes(
        currentVersion: '1.0.0',
        lastSeenVersion: null,
        hasCompletedOnboarding: true,
      ),
      isEmpty,
    );

    final firstUpgrade = unseenReleaseNotes(
      currentVersion: '1.7.0',
      lastSeenVersion: null,
      hasCompletedOnboarding: true,
    );
    expect(firstUpgrade.map((e) => e.version), ['1.7.0']);

    final multiSkip = unseenReleaseNotes(
      currentVersion: '1.7.0',
      lastSeenVersion: '1.4.0',
      hasCompletedOnboarding: true,
    );
    expect(multiSkip.map((e) => e.version), ['1.7.0', '1.6.0', '1.5.0']);

    expect(
      unseenReleaseNotes(
        currentVersion: '1.7.0',
        lastSeenVersion: '1.7.0',
        hasCompletedOnboarding: true,
      ),
      isEmpty,
    );

    final patchUpgrade = unseenReleaseNotes(
      currentVersion: '1.7.1',
      lastSeenVersion: '1.7.0',
      hasCompletedOnboarding: true,
    );
    expect(patchUpgrade.map((e) => e.version), ['1.7.1']);

    final paidLeaveUpgrade = unseenReleaseNotes(
      currentVersion: '1.7.2',
      lastSeenVersion: '1.7.1',
      hasCompletedOnboarding: true,
    );
    expect(paidLeaveUpgrade.map((e) => e.version), ['1.7.2']);

    final mlKitUpgrade = unseenReleaseNotes(
      currentVersion: '1.8.0',
      lastSeenVersion: '1.7.2',
      hasCompletedOnboarding: true,
    );
    expect(mlKitUpgrade.map((e) => e.version), ['1.8.0']);

    final recentUpgrade = unseenReleaseNotes(
      currentVersion: '1.14.2',
      lastSeenVersion: '1.14.0',
      hasCompletedOnboarding: true,
    );
    expect(recentUpgrade.map((e) => e.version), ['1.14.2', '1.14.1']);

    final freshOnCurrent = unseenReleaseNotes(
      currentVersion: '1.14.2',
      lastSeenVersion: null,
      hasCompletedOnboarding: true,
    );
    expect(freshOnCurrent.map((e) => e.version), ['1.14.2']);
  });

  test('kAppReleases is strictly newest-first and every highlight resolves in en/hi/ta', () {
    for (var i = 1; i < kAppReleases.length; i++) {
      expect(
        compareSemver(kAppReleases[i - 1].version, kAppReleases[i].version),
        greaterThan(0),
        reason:
            '${kAppReleases[i - 1].version} must be newer than ${kAppReleases[i].version}',
      );
    }

    final locales = [
      lookupAppLocalizations(const Locale('en')),
      lookupAppLocalizations(const Locale('hi')),
      lookupAppLocalizations(const Locale('ta')),
    ];
    for (final entry in kAppReleases) {
      expect(entry.highlightKeys, isNotEmpty);
      for (final key in entry.highlightKeys) {
        for (final l10n in locales) {
          final resolved = resolveReleaseHighlight(l10n, key);
          expect(
            resolved,
            isNot(key),
            reason: 'Unmapped release highlight "$key" for ${l10n.localeName}',
          );
          expect(resolved.trim(), isNotEmpty);
        }
      }
    }
  });

  test('every fastlane changelog from v1.8.0 onward has an entry in kAppReleases', () {
    final dir = Directory('fastlane/metadata/android/en-US/changelogs');
    expect(dir.existsSync(), isTrue);
    final versionsInCode = {for (final r in kAppReleases) r.version};
    for (final entity in dir.listSync()) {
      if (entity is! File || !entity.path.endsWith('.txt')) continue;
      final base = entity.uri.pathSegments.last.replaceAll('.txt', '');
      final code = int.tryParse(base);
      if (code == null || code < 1008000) continue;
      final version =
          '${code ~/ 1000000}.${(code ~/ 1000) % 1000}.${code % 1000}';
      expect(
        versionsInCode.contains(version),
        isTrue,
        reason:
            'Fastlane changelog $base.txt (v$version) is missing from kAppReleases in lib/core/domain/changelog.dart',
      );
    }
  });
}
