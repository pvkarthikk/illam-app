import 'package:nm_flat/core/domain/changelog.dart';

/// HTTPS URL prefix pinned for official Illam GitHub Release APK downloads.
const String kAllowedUpdateUrlPrefix =
    'https://github.com/pvkarthikk/illam-app/releases/';

final RegExp _semverPattern = RegExp(r'^\d+\.\d+\.\d+$');
final RegExp _sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');

/// One split-per-ABI APK entry inside [AppUpdateManifest].
class AppUpdateAsset {
  const AppUpdateAsset({
    required this.abi,
    required this.url,
    required this.sha256,
    required this.sizeBytes,
  });

  final String abi;
  final String url;
  final String sha256;
  final int sizeBytes;
}

/// Signed release metadata published alongside GitHub Release split APKs.
class AppUpdateManifest {
  const AppUpdateManifest({
    required this.version,
    required this.versionCode,
    required this.notes,
    required this.assets,
    this.publishedAt,
  });

  final String version;
  final int versionCode;
  final String notes;
  final String? publishedAt;
  final Map<String, AppUpdateAsset> assets;

  /// Parses and validates an `update-manifest.json` object, returning `null`
  /// if required fields, SHA-256 checksums, or pinned GitHub URLs are invalid.
  static AppUpdateManifest? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, Object?>.from(raw);
    final rawVersion = map['version'];
    final rawCode = map['versionCode'];
    final rawApks = map['apks'];
    if (rawVersion is! String || rawCode is! int || rawApks is! Map) {
      return null;
    }
    final version = rawVersion.trim();
    if (!_semverPattern.hasMatch(version) || rawCode <= 0) {
      return null;
    }

    final parsedAssets = <String, AppUpdateAsset>{};
    for (final entry in rawApks.entries) {
      final abi = '${entry.key}'.trim();
      final val = entry.value;
      if (abi.isEmpty || val is! Map) continue;
      final item = Map<String, Object?>.from(val);
      final url = (item['url'] as String? ?? '').trim();
      final sha = (item['sha256'] as String? ?? '').trim().toLowerCase();
      final sizeRaw = item['sizeBytes'];
      final sizeBytes = sizeRaw is int ? sizeRaw : (sizeRaw is num ? sizeRaw.toInt() : 0);

      if (!url.startsWith(kAllowedUpdateUrlPrefix)) continue;
      if (!_sha256Pattern.hasMatch(sha)) continue;
      if (sizeBytes < 0) continue;

      parsedAssets[abi] = AppUpdateAsset(
        abi: abi,
        url: url,
        sha256: sha,
        sizeBytes: sizeBytes,
      );
    }

    if (parsedAssets.isEmpty) return null;
    final notes = (map['notes'] as String? ?? '').trim();
    final publishedAtRaw = map['publishedAt'];
    final publishedAt = publishedAtRaw is String && publishedAtRaw.trim().isNotEmpty
        ? publishedAtRaw.trim()
        : null;

    return AppUpdateManifest(
      version: version,
      versionCode: rawCode,
      notes: notes,
      publishedAt: publishedAt,
      assets: Map.unmodifiable(parsedAssets),
    );
  }
}

/// Returns `true` when [manifest] represents a newer release than the installed build.
bool isUpdateAvailable({
  required String currentVersion,
  required int currentBuildNumber,
  required AppUpdateManifest manifest,
}) {
  if (currentBuildNumber > 1) {
    return manifest.versionCode > currentBuildNumber;
  }
  return compareSemver(manifest.version, currentVersion) > 0;
}

/// Picks the best APK asset from [manifest] in the device's [supportedAbis] order.
AppUpdateAsset? pickApkAssetForAbis(
  AppUpdateManifest manifest,
  List<String> supportedAbis,
) {
  for (final raw in supportedAbis) {
    final asset = manifest.assets[raw.trim()];
    if (asset != null) return asset;
  }
  return null;
}

/// Returns `true` when at least [intervalMs] (default 24h) has elapsed since
/// [lastCheckAtMs], or when no automatic check has run yet.
bool shouldAutoCheckUpdate({
  required int nowMs,
  required int lastCheckAtMs,
  int intervalMs = 24 * 60 * 60 * 1000,
}) =>
    lastCheckAtMs <= 0 || (nowMs - lastCheckAtMs) >= intervalMs;
