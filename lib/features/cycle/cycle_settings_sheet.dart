import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/cycle_tracker.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

Future<void> showCycleSettingsSheet(BuildContext context) =>
    showNestSheet<void>(context, (_) => const _CycleSettingsSheet());

class _CycleSettingsSheet extends ConsumerStatefulWidget {
  const _CycleSettingsSheet();

  @override
  ConsumerState<_CycleSettingsSheet> createState() =>
      _CycleSettingsSheetState();
}

class _CycleSettingsSheetState extends ConsumerState<_CycleSettingsSheet> {
  late int _cycleDays;
  late int _periodDays;

  @override
  void initState() {
    super.initState();
    final current = ref.read(cycleSettingsProvider);
    _cycleDays = current.cycleLengthDays;
    _periodDays = current.periodLengthDays;
  }

  Future<void> _save(AppLocalizations l10n) async {
    await ref
        .read(cycleSettingsProvider.notifier)
        .save(cycleLengthDays: _cycleDays, periodLengthDays: _periodDays);
    if (!mounted) return;
    Navigator.of(context).pop();
    ref.read(snackbarProvider).show(l10n.cycleSettingsSaved);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NestSheetHeader(title: l10n.cycleSettingsTitle),
        _StepperRow(
          label: l10n.cycleDefaultLengthLabel,
          valueLabel: l10n.cycleDaysValue(_cycleDays),
          canDecrement: _cycleDays > kMinCycleLengthDays,
          canIncrement: _cycleDays < kMaxCycleLengthDays,
          onDecrement: () => setState(() => _cycleDays--),
          onIncrement: () => setState(() => _cycleDays++),
          l10n: l10n,
          c: c,
        ),
        const SizedBox(height: 12),
        _StepperRow(
          label: l10n.cycleDefaultPeriodLabel,
          valueLabel: l10n.cycleDaysValue(_periodDays),
          canDecrement: _periodDays > kMinPeriodLengthDays,
          canIncrement: _periodDays < kMaxPeriodLengthDays,
          onDecrement: () => setState(() => _periodDays--),
          onIncrement: () => setState(() => _periodDays++),
          l10n: l10n,
          c: c,
        ),
        const SizedBox(height: 20),
        NestButton(
          label: l10n.cycleSaveChanges,
          kind: NestButtonKind.primary,
          size: NestButtonSize.block,
          onPressed: () => _save(l10n),
        ),
      ],
    );
  }
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.valueLabel,
    required this.canDecrement,
    required this.canIncrement,
    required this.onDecrement,
    required this.onIncrement,
    required this.l10n,
    required this.c,
  });

  final String label;
  final String valueLabel;
  final bool canDecrement;
  final bool canIncrement;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final AppLocalizations l10n;
  final NestColors c;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.paper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: NestText.meta13.copyWith(color: c.ink3)),
                const SizedBox(height: 2),
                Text(
                  valueLabel,
                  style: NestText.itemTitle16.copyWith(color: c.ink),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: canDecrement ? onDecrement : null,
            tooltip: l10n.cycleDecreaseTooltip,
            icon: const Icon(Icons.remove_circle_outline_rounded),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
          IconButton(
            onPressed: canIncrement ? onIncrement : null,
            tooltip: l10n.cycleIncreaseTooltip,
            icon: const Icon(Icons.add_circle_outline_rounded),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        ],
      ),
    );
  }
}
