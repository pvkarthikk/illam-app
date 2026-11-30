import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nm_flat/core/domain/app_update.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/update/self_update_service.dart';
import 'package:nm_flat/features/account/appearance_controller.dart';

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  needsPermission,
  launched,
  error,
}

class UpdateUiState {
  const UpdateUiState({
    this.status = UpdateStatus.idle,
    this.installedVersion = '',
    this.manifest,
    this.asset,
    this.downloadedPath,
    this.progress = 0,
    this.errorCode,
  });

  final UpdateStatus status;
  final String installedVersion;
  final AppUpdateManifest? manifest;
  final AppUpdateAsset? asset;
  final String? downloadedPath;
  final double progress;
  final SelfUpdateErrorCode? errorCode;

  UpdateUiState copyWith({
    UpdateStatus? status,
    String? installedVersion,
    AppUpdateManifest? manifest,
    bool clearManifest = false,
    AppUpdateAsset? asset,
    bool clearAsset = false,
    String? downloadedPath,
    bool clearDownloadedPath = false,
    double? progress,
    SelfUpdateErrorCode? errorCode,
    bool clearError = false,
  }) => UpdateUiState(
    status: status ?? this.status,
    installedVersion: installedVersion ?? this.installedVersion,
    manifest: clearManifest ? null : (manifest ?? this.manifest),
    asset: clearAsset ? null : (asset ?? this.asset),
    downloadedPath: clearDownloadedPath
        ? null
        : (downloadedPath ?? this.downloadedPath),
    progress: progress ?? this.progress,
    errorCode: clearError ? null : (errorCode ?? this.errorCode),
  );
}

final updateControllerProvider =
    NotifierProvider<UpdateController, UpdateUiState>(UpdateController.new);

/// Coordinates GitHub Release update checks, SHA-256 verified APK downloads,
/// unknown-apps permission checks, and launching Android's package installer.
class UpdateController extends Notifier<UpdateUiState> {
  CancelToken? _cancelToken;

  @override
  UpdateUiState build() {
    ref.onDispose(() {
      _cancelToken?.cancel();
      _cancelToken = null;
    });
    return const UpdateUiState();
  }

  /// Checks GitHub Releases for a newer APK build.
  ///
  /// When [silent] is `true`, network/unsupported errors and user-skipped
  /// versions leave [state] in [UpdateStatus.idle] without surfacing an error.
  Future<void> checkForUpdate({
    bool silent = false,
    bool forceEnabledForTest = false,
  }) async {
    if (!kSelfUpdateEnabled && !forceEnabledForTest) return;
    if (state.status == UpdateStatus.checking ||
        state.status == UpdateStatus.downloading ||
        state.status == UpdateStatus.verifying) {
      return;
    }

    final service = ref.read(selfUpdateServiceProvider);
    final prefs = ref.read(prefsProvider);
    final nowMs = ref.read(clockProvider).nowMs;

    if (!silent) {
      state = const UpdateUiState(status: UpdateStatus.checking);
    }

    try {
      final supported = await service.bridge.isSupported();
      if (!ref.mounted) return;
      if (!supported) {
        state = silent
            ? const UpdateUiState()
            : const UpdateUiState(
                status: UpdateStatus.error,
                errorCode: SelfUpdateErrorCode.unsupportedAbi,
              );
        return;
      }

      final currentVersion =
          (await ref.read(appVersionNameProvider.future)).trim();
      final currentBuildNumber = await ref.read(appBuildNumberProvider.future);
      final manifest = await service.fetchLatestManifest();
      if (!ref.mounted) return;

      await prefs.setLastUpdateCheckAt(nowMs);
      if (!ref.mounted) return;

      if (!isUpdateAvailable(
        currentVersion: currentVersion,
        currentBuildNumber: currentBuildNumber,
        manifest: manifest,
      )) {
        state = silent
            ? const UpdateUiState()
            : UpdateUiState(
                status: UpdateStatus.upToDate,
                installedVersion: currentVersion,
                manifest: manifest,
              );
        return;
      }

      if (silent && prefs.skippedUpdateVersion == manifest.version) {
        state = const UpdateUiState();
        return;
      }

      final abis = await service.bridge.supportedAbis();
      if (!ref.mounted) return;
      final asset = pickApkAssetForAbis(manifest, abis);
      if (asset == null) {
        state = silent
            ? const UpdateUiState()
            : UpdateUiState(
                status: UpdateStatus.error,
                installedVersion: currentVersion,
                manifest: manifest,
                errorCode: SelfUpdateErrorCode.unsupportedAbi,
              );
        return;
      }

      if (!silent && prefs.skippedUpdateVersion == manifest.version) {
        await prefs.setSkippedUpdateVersion(null);
      }

      state = UpdateUiState(
        status: UpdateStatus.available,
        installedVersion: currentVersion,
        manifest: manifest,
        asset: asset,
      );
    } on SelfUpdateException catch (e) {
      if (!ref.mounted) return;
      state = silent
          ? const UpdateUiState()
          : UpdateUiState(status: UpdateStatus.error, errorCode: e.code);
    } on Object {
      if (!ref.mounted) return;
      state = silent
          ? const UpdateUiState()
          : const UpdateUiState(
              status: UpdateStatus.error,
              errorCode: SelfUpdateErrorCode.network,
            );
    }
  }

  /// Downloads the selected ABI APK, verifies SHA-256, and starts installation.
  Future<void> downloadAndInstall() async {
    final manifest = state.manifest;
    final asset = state.asset;
    if (manifest == null || asset == null) return;
    if (state.status == UpdateStatus.downloading ||
        state.status == UpdateStatus.verifying) {
      return;
    }

    final service = ref.read(selfUpdateServiceProvider);
    final existingPath = state.downloadedPath;
    if (existingPath != null && service.hasApkFile(existingPath)) {
      await _launchVerifiedApk(existingPath);
      return;
    }

    final token = CancelToken();
    _cancelToken = token;

    state = state.copyWith(
      status: UpdateStatus.downloading,
      progress: 0,
      clearError: true,
    );

    try {
      final path = await service.downloadAndVerify(
        asset,
        version: manifest.version,
        cancelToken: token,
        onProgress: (received, total) {
          if (!ref.mounted || token.isCancelled) return;
          final effectiveTotal = total > 0 ? total : asset.sizeBytes;
          final frac = effectiveTotal > 0
              ? (received / effectiveTotal).clamp(0.0, 1.0)
              : 0.0;
          final nextStatus = frac >= 1.0
              ? UpdateStatus.verifying
              : UpdateStatus.downloading;
          state = state.copyWith(status: nextStatus, progress: frac);
        },
      );
      if (!ref.mounted || token.isCancelled) return;
      state = state.copyWith(downloadedPath: path, progress: 1.0);
      await _launchVerifiedApk(path);
    } on SelfUpdateException catch (e) {
      if (!ref.mounted) return;
      if (token.isCancelled) {
        state = state.copyWith(
          status: UpdateStatus.available,
          progress: 0,
          clearError: true,
        );
      } else {
        state = state.copyWith(status: UpdateStatus.error, errorCode: e.code);
      }
    } on Object {
      if (!ref.mounted) return;
      state = token.isCancelled
          ? state.copyWith(
              status: UpdateStatus.available,
              progress: 0,
              clearError: true,
            )
          : state.copyWith(
              status: UpdateStatus.error,
              errorCode: SelfUpdateErrorCode.network,
            );
    } finally {
      if (identical(_cancelToken, token)) {
        _cancelToken = null;
      }
    }
  }

  Future<void> _launchVerifiedApk(String filePath) async {
    final service = ref.read(selfUpdateServiceProvider);
    final outcome = await service.launchInstall(filePath);
    if (!ref.mounted) return;
    switch (outcome) {
      case InstallLaunchResult.launched:
        state = state.copyWith(
          status: UpdateStatus.launched,
          downloadedPath: filePath,
          clearError: true,
        );
      case InstallLaunchResult.needsPermission:
        state = state.copyWith(
          status: UpdateStatus.needsPermission,
          downloadedPath: filePath,
          clearError: true,
        );
      case InstallLaunchResult.failed:
        state = state.copyWith(
          status: UpdateStatus.error,
          downloadedPath: filePath,
          errorCode: SelfUpdateErrorCode.installFailed,
        );
    }
  }

  /// Opens Android's "Install unknown apps" settings page for Illam.
  Future<void> openPermissionSettings() async {
    await ref.read(selfUpdateServiceProvider).bridge.openInstallPermissionSettings();
  }

  /// Automatically resumes installation when the user returns from Settings
  /// after granting unknown-app-sources permission.
  Future<void> onAppResumedFromPermissionSettings() async {
    if (state.status != UpdateStatus.needsPermission) return;
    final bridge = ref.read(selfUpdateServiceProvider).bridge;
    if (await bridge.canRequestPackageInstalls()) {
      await retryInstall();
    }
  }

  /// Re-attempts launching the verified APK installer after permission setup.
  Future<void> retryInstall() async {
    final service = ref.read(selfUpdateServiceProvider);
    final path = state.downloadedPath;
    if (path == null || !service.hasApkFile(path)) {
      if (!ref.mounted) return;
      state = state.copyWith(
        status: state.manifest != null && state.asset != null
            ? UpdateStatus.available
            : UpdateStatus.idle,
        clearDownloadedPath: true,
      );
      return;
    }
    await _launchVerifiedApk(path);
  }

  /// Persists the manifest version as skipped for future silent startup checks.
  Future<void> skipVersion() async {
    final version = state.manifest?.version;
    if (version != null && version.isNotEmpty) {
      await ref.read(prefsProvider).setSkippedUpdateVersion(version);
    }
    if (!ref.mounted) return;
    state = const UpdateUiState();
  }

  void cancelDownload() {
    _cancelToken?.cancel('User cancelled update download');
  }

  void reset() {
    _cancelToken?.cancel();
    _cancelToken = null;
    state = const UpdateUiState();
  }
}
