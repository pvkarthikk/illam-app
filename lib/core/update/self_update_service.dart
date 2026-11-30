import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import 'package:nm_flat/core/domain/app_update.dart';
import 'package:nm_flat/core/update/self_update_bridge.dart';

/// Compile-time flag enabled only for `--flavor direct` builds (`SELF_UPDATE=true`).
/// Play Store `.aab` builds compile with `false` so all self-update UI is tree-shaken.
const bool kSelfUpdateEnabled = bool.fromEnvironment(
  'SELF_UPDATE',
  defaultValue: false,
);

/// Static GitHub Releases asset URL for latest release metadata.
const String kUpdateManifestUrl =
    'https://github.com/pvkarthikk/illam-app/releases/latest/download/update-manifest.json';

enum SelfUpdateErrorCode {
  network,
  invalidManifest,
  unsupportedAbi,
  checksumMismatch,
  installFailed,
}

class SelfUpdateException implements Exception {
  const SelfUpdateException(this.code, [this.detail]);

  final SelfUpdateErrorCode code;
  final String? detail;

  @override
  String toString() => 'SelfUpdateException($code, $detail)';
}

enum InstallLaunchResult { launched, needsPermission, failed }

/// Fetches release metadata, verifies APK SHA-256 digests, and hands off
/// verified APKs to Android's package installer via [SelfUpdateBridge].
class SelfUpdateService {
  SelfUpdateService({
    required this.bridge,
    Dio? dio,
    Future<Directory> Function()? cacheDirProvider,
    this.manifestUrl = kUpdateManifestUrl,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 15),
               receiveTimeout: const Duration(minutes: 5),
               followRedirects: true,
             ),
           ),
       _cacheDirProvider = cacheDirProvider ?? getTemporaryDirectory;

  final SelfUpdateBridge bridge;
  final Dio _dio;
  final Future<Directory> Function() _cacheDirProvider;
  final String manifestUrl;

  Future<Directory> _updatesDir() async {
    final cache = await _cacheDirProvider();
    return Directory('${cache.path}${Platform.pathSeparator}updates');
  }

  /// Deletes previously downloaded update APKs and partial files from cache.
  Future<void> cleanupCachedApks() async {
    try {
      final dir = await _updatesDir();
      if (!await dir.exists()) return;
      await for (final entity in dir.list()) {
        if (entity is File) {
          await entity.delete();
        }
      }
    } on Object {
      // Best-effort cache cleanup; ignore transient I/O failures.
    }
  }

  /// Downloads and validates [manifestUrl].
  Future<AppUpdateManifest> fetchLatestManifest() async {
    final Response<String> response;
    try {
      response = await _dio.get<String>(
        manifestUrl,
        options: Options(responseType: ResponseType.plain),
      );
    } on DioException catch (e) {
      throw SelfUpdateException(SelfUpdateErrorCode.network, e.message);
    } on Object catch (e) {
      throw SelfUpdateException(SelfUpdateErrorCode.network, '$e');
    }

    final rawBody = response.data;
    if (rawBody == null || rawBody.trim().isEmpty) {
      throw const SelfUpdateException(SelfUpdateErrorCode.invalidManifest);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(rawBody);
    } on Object {
      throw const SelfUpdateException(SelfUpdateErrorCode.invalidManifest);
    }

    final manifest = AppUpdateManifest.tryParse(decoded);
    if (manifest == null) {
      throw const SelfUpdateException(SelfUpdateErrorCode.invalidManifest);
    }
    return manifest;
  }

  /// Downloads [asset] to `<cache>/updates/`, verifies SHA-256 against
  /// [asset.sha256], and returns the verified local `.apk` file path.
  Future<String> downloadAndVerify(
    AppUpdateAsset asset, {
    required String version,
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final dir = await _updatesDir();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final safeAbi = asset.abi.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final safeVer = version.replaceAll(RegExp(r'[^0-9.]'), '');
    final finalPath =
        '${dir.path}${Platform.pathSeparator}illam-v$safeVer-$safeAbi.apk';
    final partPath = '$finalPath.part';
    final partFile = File(partPath);
    if (await partFile.exists()) {
      await partFile.delete();
    }

    try {
      await _dio.download(
        asset.url,
        partPath,
        cancelToken: cancelToken,
        onReceiveProgress: onProgress,
        deleteOnError: true,
      );
    } on DioException catch (e) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      throw SelfUpdateException(SelfUpdateErrorCode.network, e.message);
    } on Object catch (e) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      throw SelfUpdateException(SelfUpdateErrorCode.network, '$e');
    }

    try {
      final digest = await sha256.bind(partFile.openRead()).first;
      if (digest.toString().toLowerCase() != asset.sha256.toLowerCase()) {
        await partFile.delete();
        throw const SelfUpdateException(SelfUpdateErrorCode.checksumMismatch);
      }
      final finalFile = File(finalPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);
      return finalPath;
    } on SelfUpdateException {
      rethrow;
    } on Object catch (e) {
      if (await partFile.exists()) {
        await partFile.delete();
      }
      throw SelfUpdateException(SelfUpdateErrorCode.checksumMismatch, '$e');
    }
  }

  /// Returns `true` if a verified APK file exists at [filePath].
  bool hasApkFile(String filePath) => File(filePath).existsSync();

  /// Requests unknown-app-sources permission if needed or opens Android's installer.
  Future<InstallLaunchResult> launchInstall(String filePath) async {
    final allowed = await bridge.canRequestPackageInstalls();
    if (!allowed) return InstallLaunchResult.needsPermission;
    final ok = await bridge.installApk(filePath);
    return ok ? InstallLaunchResult.launched : InstallLaunchResult.failed;
  }
}
