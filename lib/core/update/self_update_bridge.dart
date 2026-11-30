import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native Android bridge for querying device ABIs, unknown-apps permission,
/// and launching Android's package installer for a verified APK file.
abstract class SelfUpdateBridge {
  Future<bool> isSupported();
  Future<List<String>> supportedAbis();
  Future<bool> canRequestPackageInstalls();
  Future<bool> openInstallPermissionSettings();
  Future<bool> installApk(String filePath);
}

/// MethodChannel-backed Android bridge; returns safe fallbacks when unavailable.
class MethodChannelSelfUpdateBridge implements SelfUpdateBridge {
  const MethodChannelSelfUpdateBridge([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'io.github.pvkarthikk.illam/self_update';

  final MethodChannel _channel;

  @override
  Future<bool> isSupported() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<List<String>> supportedAbis() async {
    if (kIsWeb) return const [];
    try {
      final list = await _channel.invokeListMethod<String>('supportedAbis');
      return list ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('canRequestPackageInstalls') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> openInstallPermissionSettings() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openInstallPermissionSettings',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> installApk(String filePath) async {
    if (kIsWeb || filePath.trim().isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('installApk', {
            'path': filePath,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// No-op fallback bridge for Play Store / web / unit test environments.
class UnsupportedSelfUpdateBridge implements SelfUpdateBridge {
  const UnsupportedSelfUpdateBridge();

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<List<String>> supportedAbis() async => const [];

  @override
  Future<bool> canRequestPackageInstalls() async => false;

  @override
  Future<bool> openInstallPermissionSettings() async => false;

  @override
  Future<bool> installApk(String filePath) async => false;
}
