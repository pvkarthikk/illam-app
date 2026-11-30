import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/update/self_update_service.dart';
import 'package:nm_flat/features/account/update_controller.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

/// Opens the in-app release updater sheet for direct-flavor builds.
Future<void> showAppUpdateSheet(
  BuildContext context,
  WidgetRef ref, {
  bool triggerCheck = false,
}) async {
  if (triggerCheck) {
    unawaited(ref.read(updateControllerProvider.notifier).checkForUpdate());
  }
  await showNestSheet<void>(
    context,
    (_) => const _AppUpdateSheetBody(),
  );
}

class _AppUpdateSheetBody extends ConsumerStatefulWidget {
  const _AppUpdateSheetBody();

  @override
  ConsumerState<_AppUpdateSheetBody> createState() =>
      _AppUpdateSheetBodyState();
}

class _AppUpdateSheetBodyState extends ConsumerState<_AppUpdateSheetBody> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(
          ref
              .read(updateControllerProvider.notifier)
              .onAppResumedFromPermissionSettings(),
        );
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  String _errorMessage(AppLocalizations l10n, SelfUpdateErrorCode? code) =>
      switch (code) {
        SelfUpdateErrorCode.checksumMismatch => l10n.updateErrChecksum,
        SelfUpdateErrorCode.unsupportedAbi => l10n.updateErrUnsupportedAbi,
        SelfUpdateErrorCode.installFailed => l10n.updateErrInstallFailed,
        SelfUpdateErrorCode.network ||
        SelfUpdateErrorCode.invalidManifest ||
        null => l10n.updateErrNetwork,
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    final ui = ref.watch(updateControllerProvider);
    final ctrl = ref.read(updateControllerProvider.notifier);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NestSheetHeader(title: l10n.updateSheetTitle),
        switch (ui.status) {
          UpdateStatus.idle || UpdateStatus.checking => Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Row(
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    l10n.updateChecking,
                    style: NestText.body15.copyWith(color: c.ink2),
                  ),
                ),
              ],
            ),
          ),
          UpdateStatus.upToDate => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NestCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.check_circle_outline_rounded, color: c.ok),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.updateUpToDate(ui.installedVersion),
                        style: NestText.body15.copyWith(color: c.ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              NestButton(
                label: l10n.whatsNewGotIt,
                kind: NestButtonKind.primary,
                size: NestButtonSize.block,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          UpdateStatus.available => _AvailableSection(
            ui: ui,
            l10n: l10n,
            c: c,
            onDownload: ctrl.downloadAndInstall,
            onLater: () => Navigator.of(context).pop(),
            onSkip: () async {
              await ctrl.skipVersion();
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
          UpdateStatus.downloading || UpdateStatus.verifying => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ui.status == UpdateStatus.verifying
                    ? l10n.updateVerifying
                    : l10n.updateDownloading((ui.progress * 100).round()),
                style: NestText.itemTitle16.copyWith(color: c.ink),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: ui.status == UpdateStatus.verifying ? null : ui.progress,
                  minHeight: 8,
                  backgroundColor: c.paper2,
                  color: c.primary,
                ),
              ),
              const SizedBox(height: 20),
              if (ui.status == UpdateStatus.downloading)
                NestButton(
                  label: l10n.updateCancelBtn,
                  kind: NestButtonKind.ghost,
                  size: NestButtonSize.block,
                  onPressed: ctrl.cancelDownload,
                ),
            ],
          ),
          UpdateStatus.needsPermission => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NestCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.updatePermissionTitle,
                      style: NestText.itemTitle16.copyWith(color: c.ink),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.updatePermissionBody,
                      style: NestText.body15.copyWith(color: c.ink2),
                    ),
                  ],
                ),
              ),
              NestSheetActions(
                children: [
                  NestButton(
                    label: l10n.updateOpenSettingsBtn,
                    kind: NestButtonKind.tonal,
                    onPressed: ctrl.openPermissionSettings,
                  ),
                  NestButton(
                    label: l10n.updateInstallNowBtn,
                    kind: NestButtonKind.primary,
                    onPressed: ctrl.retryInstall,
                  ),
                ],
              ),
            ],
          ),
          UpdateStatus.launched => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              NestCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.system_update_rounded, color: c.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        l10n.updateLaunchingInstaller,
                        style: NestText.body15.copyWith(color: c.ink),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              NestButton(
                label: l10n.whatsNewGotIt,
                kind: NestButtonKind.primary,
                size: NestButtonSize.block,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          UpdateStatus.error => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AlertLine(
                icon: Icons.error_outline_rounded,
                text: _errorMessage(l10n, ui.errorCode),
                danger: true,
              ),
              NestSheetActions(
                children: [
                  NestButton(
                    label: l10n.updateLaterBtn,
                    kind: NestButtonKind.ghost,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  NestButton(
                    label: l10n.updateCheckAgainBtn,
                    kind: NestButtonKind.primary,
                    onPressed: () => ctrl.checkForUpdate(),
                  ),
                ],
              ),
            ],
          ),
        },
      ],
    );
  }
}

class _AvailableSection extends StatelessWidget {
  const _AvailableSection({
    required this.ui,
    required this.l10n,
    required this.c,
    required this.onDownload,
    required this.onLater,
    required this.onSkip,
  });

  final UpdateUiState ui;
  final AppLocalizations l10n;
  final NestColors c;
  final VoidCallback onDownload;
  final VoidCallback onLater;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final manifest = ui.manifest!;
    final asset = ui.asset;
    final sizeMb = asset != null && asset.sizeBytes > 0
        ? (asset.sizeBytes / (1024 * 1024)).toStringAsFixed(1)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: c.paper,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  NestTag(
                    label: 'v${manifest.version}',
                    kind: NestTagKind.ok,
                  ),
                  if (asset != null)
                    NestTag(label: asset.abi),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                l10n.updateAvailableTitle(manifest.version),
                style: NestText.itemTitle16.copyWith(color: c.ink),
              ),
              if (sizeMb != null) ...[
                const SizedBox(height: 4),
                Text(
                  l10n.updateSizeMb(sizeMb),
                  style: NestText.meta13.copyWith(color: c.ink3),
                ),
              ],
              if (manifest.notes.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  manifest.notes,
                  style: NestText.body15.copyWith(color: c.ink2),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        NestButton(
          label: l10n.updateNowBtn,
          kind: NestButtonKind.primary,
          size: NestButtonSize.block,
          icon: Icons.download_rounded,
          onPressed: onDownload,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: NestButton(
                label: l10n.updateLaterBtn,
                kind: NestButtonKind.ghost,
                onPressed: onLater,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: NestButton(
                label: l10n.updateSkipVersionBtn,
                kind: NestButtonKind.ghost,
                onPressed: onSkip,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
