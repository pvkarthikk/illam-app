import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nm_flat/core/domain/app_update.dart';
import 'package:nm_flat/core/update/self_update_bridge.dart';
import 'package:nm_flat/core/update/self_update_service.dart';

class _FakeSelfUpdateBridge implements SelfUpdateBridge {
  bool canInstall = true;
  bool launchResult = true;
  final List<String> installedPaths = [];

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<bool> installApk(String filePath) async {
    installedPaths.add(filePath);
    return launchResult;
  }

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<bool> openInstallPermissionSettings() async => true;

  @override
  Future<List<String>> supportedAbis() async => const ['arm64-v8a'];
}

class _StaticBytesAdapter implements HttpClientAdapter {
  _StaticBytesAdapter(this.payload);

  final Uint8List payload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromBytes(
      payload,
      200,
      headers: {
        Headers.contentLengthHeader: ['${payload.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('downloadAndVerify succeeds on matching SHA-256 and cleanupCachedApks deletes cached files', () async {
    final tempDir = await Directory.systemTemp.createTemp('illam_upd_test_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final apkBytes = Uint8List.fromList(utf8.encode('fake-signed-apk-payload'));
    final expectedSha = sha256.convert(apkBytes).toString();

    final dio = Dio()..httpClientAdapter = _StaticBytesAdapter(apkBytes);
    final bridge = _FakeSelfUpdateBridge();
    final service = SelfUpdateService(
      bridge: bridge,
      dio: dio,
      cacheDirProvider: () async => tempDir,
    );

    final path = await service.downloadAndVerify(
      AppUpdateAsset(
        abi: 'arm64-v8a',
        url: '${kAllowedUpdateUrlPrefix}download/v1.9.0/app.apk',
        sha256: expectedSha,
        sizeBytes: apkBytes.length,
      ),
      version: '1.9.0',
    );

    expect(await File(path).exists(), isTrue);
    expect(await File('$path.part').exists(), isFalse);

    expect(await service.launchInstall(path), InstallLaunchResult.launched);
    expect(bridge.installedPaths, [path]);

    bridge.canInstall = false;
    expect(
      await service.launchInstall(path),
      InstallLaunchResult.needsPermission,
    );

    await service.cleanupCachedApks();
    expect(await File(path).exists(), isFalse);
  });

  test('downloadAndVerify deletes partial file and throws checksumMismatch when tampered', () async {
    final tempDir = await Directory.systemTemp.createTemp('illam_upd_bad_');
    addTearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    final apkBytes = Uint8List.fromList(utf8.encode('tampered-apk-bytes'));
    final dio = Dio()..httpClientAdapter = _StaticBytesAdapter(apkBytes);
    final service = SelfUpdateService(
      bridge: _FakeSelfUpdateBridge(),
      dio: dio,
      cacheDirProvider: () async => tempDir,
    );

    await expectLater(
      () => service.downloadAndVerify(
        AppUpdateAsset(
          abi: 'arm64-v8a',
          url: '${kAllowedUpdateUrlPrefix}download/v1.9.0/app.apk',
          sha256: 'f' * 64,
          sizeBytes: apkBytes.length,
        ),
        version: '1.9.0',
      ),
      throwsA(
        isA<SelfUpdateException>().having(
          (e) => e.code,
          'code',
          SelfUpdateErrorCode.checksumMismatch,
        ),
      ),
    );

    final updatesDir = Directory('${tempDir.path}/updates');
    final leftover = await updatesDir.list().toList();
    expect(leftover, isEmpty);
  });
}
