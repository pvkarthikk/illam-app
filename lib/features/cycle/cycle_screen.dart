import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/cycle_tracker.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/ui/formatters.dart';
import 'package:nm_flat/features/cycle/cycle_labels.dart';
import 'package:nm_flat/features/cycle/cycle_log_sheet.dart';
import 'package:nm_flat/features/cycle/cycle_settings_sheet.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

class CycleScreen extends ConsumerWidget {
  const CycleScreen({super.key});

  Future<void> _endActivePeriod(
    BuildContext context,
    WidgetRef ref,
    CycleLogRow active,
    String today,
  ) async {
    final l10n = AppLocalizations.of(context);
    final res = await ref.read(cycleRepoProvider).endPeriod(active.id, today);
    ref.read(snackbarProvider).show(l10n.cycleEndedToast, undo: res.undo);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    final enabled = ref.watch(cycleTrackerEnabledProvider);
    final settings = ref.watch(cycleSettingsProvider);
    final logsAsync = ref.watch(cycleLogsProvider);
    final summary = ref.watch(cycleSummaryProvider);
    final today = ref.watch(todayDateProvider);

    final logs = logsAsync.value ?? const <CycleLogRow>[];
    final activeOpenRow = summary.isPeriodActive &&
            logs.isNotEmpty &&
            (logs.first.endDate == null || logs.first.endDate!.isEmpty)
        ? logs.first
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.cycleTitle),
        actions: [
          if (enabled)
            IconButton(
              onPressed: () => showCycleSettingsSheet(context),
              tooltip: l10n.cycleSettingsTooltip,
              icon: const Icon(Icons.tune_rounded),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          children: [
            NestCard(
              child: SwitchRow(
                title: l10n.cycleEnableTitle,
                subtitle: l10n.cycleEnableSub,
                value: enabled,
                onChanged: (v) =>
                    ref.read(cycleTrackerEnabledProvider.notifier).setEnabled(v),
              ),
            ),
            const SizedBox(height: 16),
            if (!enabled)
              NestCard(
                child: EmptyState(
                  icon: Icons.favorite_outline_rounded,
                  title: l10n.cycleDisabledTitle,
                  body: l10n.cycleDisabledBody,
                ),
              )
            else ...[
              _SummaryCard(
                summary: summary,
                l10n: l10n,
                c: c,
                activeOpenRow: activeOpenRow,
                onLogPeriod: () => showCycleLogSheet(context),
                onEndToday: activeOpenRow == null
                    ? null
                    : () => _endActivePeriod(context, ref, activeOpenRow, today),
              ),
              const SizedBox(height: 16),
              NestCard(
                child: SettingsRow(
                  label: l10n.cycleSettingsRow,
                  value: l10n.cycleSettingsSummary(
                    settings.cycleLengthDays,
                    settings.periodLengthDays,
                  ),
                  onTap: () => showCycleSettingsSheet(context),
                ),
              ),
              const SizedBox(height: 20),
              SectionHeader(title: l10n.cycleHistoryTitle),
              const SizedBox(height: 8),
              if (logsAsync.isLoading && logs.isEmpty)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (logs.isEmpty)
                NestCard(
                  child: EmptyState(
                    icon: Icons.calendar_month_outlined,
                    title: l10n.cycleEmptyTitle,
                    body: l10n.cycleEmptyBody,
                  ),
                )
              else
                NestCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < logs.length; i++) ...[
                        if (i > 0) Container(height: 1, color: c.line),
                        _CycleLogTile(
                          row: logs[i],
                          today: today,
                          cycleGapDays: summary.cycleLengthById[logs[i].id],
                          l10n: l10n,
                          c: c,
                          onTap: () =>
                              showCycleLogSheet(context, existing: logs[i]),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  l10n.cyclePrivacyNote,
                  textAlign: TextAlign.center,
                  style: NestText.small12.copyWith(color: c.ink3),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.summary,
    required this.l10n,
    required this.c,
    required this.activeOpenRow,
    required this.onLogPeriod,
    required this.onEndToday,
  });

  final CycleSummary summary;
  final AppLocalizations l10n;
  final NestColors c;
  final CycleLogRow? activeOpenRow;
  final VoidCallback onLogPeriod;
  final VoidCallback? onEndToday;

  @override
  Widget build(BuildContext context) {
    final phaseText = cyclePhaseLabel(l10n, summary.currentPhase);
    final phaseKind = switch (summary.currentPhase) {
      CyclePhase.period => NestTagKind.danger,
      CyclePhase.ovulation || CyclePhase.fertile => NestTagKind.accent,
      CyclePhase.follicular || CyclePhase.luteal => NestTagKind.ok,
      CyclePhase.unknown => NestTagKind.neutral,
    };

    final String headline;
    if (summary.isPeriodActive && summary.currentPeriodDay != null) {
      headline = l10n.cyclePeriodDayLabel(summary.currentPeriodDay!);
    } else if (summary.currentCycleDay != null) {
      headline = l10n.cycleDayLabel(summary.currentCycleDay!);
    } else {
      headline = l10n.cycleEmptyTitle;
    }

    final daysUntil = summary.daysUntilNextPeriod;
    final String? countdown;
    if (daysUntil == null) {
      countdown = null;
    } else if (daysUntil >= 0) {
      countdown = l10n.cycleNextPeriodIn(daysUntil);
    } else {
      countdown = l10n.cyclePeriodLate(-daysUntil);
    }

    return NestCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                headline,
                style: NestText.sheetTitle24.copyWith(color: c.ink),
              ),
              if (phaseText.isNotEmpty)
                NestTag(label: phaseText, kind: phaseKind),
            ],
          ),
          if (countdown != null && summary.nextPeriodDate != null) ...[
            const SizedBox(height: 8),
            Text(
              '$countdown · ${l10n.cycleNextDateLabel(formatCycleShortDate(summary.nextPeriodDate!, l10n))}',
              style: NestText.body15.copyWith(
                color: (daysUntil ?? 0) < 0 ? c.danger : c.ink2,
              ),
            ),
          ],
          if (summary.fertileWindowStart != null &&
              summary.fertileWindowEnd != null &&
              summary.predictedOvulationDate != null) ...[
            const SizedBox(height: 6),
            Text(
              l10n.cycleFertileWindow(
                formatCycleShortDate(summary.fertileWindowStart!, l10n),
                formatCycleShortDate(summary.fertileWindowEnd!, l10n),
              ),
              style: NestText.meta13.copyWith(color: c.ink3),
            ),
            const SizedBox(height: 2),
            Text(
              l10n.cycleOvulationEst(
                formatCycleShortDate(summary.predictedOvulationDate!, l10n),
              ),
              style: NestText.meta13.copyWith(color: c.ink3),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _StatPill(
                  label: l10n.cycleAvgCycle,
                  value: l10n.cycleDaysValue(summary.averageCycleLength),
                  c: c,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _StatPill(
                  label: l10n.cycleAvgPeriod,
                  value: l10n.cycleDaysValue(summary.averagePeriodLength),
                  c: c,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (onEndToday != null) ...[
            NestButton(
              label: l10n.cycleEndToday,
              icon: Icons.check_rounded,
              kind: NestButtonKind.primary,
              size: NestButtonSize.block,
              onPressed: onEndToday,
            ),
            const SizedBox(height: 8),
            NestButton(
              label: l10n.cycleLogPeriod,
              icon: Icons.add_rounded,
              kind: NestButtonKind.ghost,
              size: NestButtonSize.block,
              onPressed: onLogPeriod,
            ),
          ] else
            NestButton(
              label: l10n.cycleLogPeriod,
              icon: Icons.add_rounded,
              kind: NestButtonKind.primary,
              size: NestButtonSize.block,
              onPressed: onLogPeriod,
            ),
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.value,
    required this.c,
  });

  final String label;
  final String value;
  final NestColors c;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.paper,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: NestText.small12.copyWith(color: c.ink3)),
          const SizedBox(height: 2),
          Text(value, style: NestText.itemTitle16.copyWith(color: c.ink)),
        ],
      ),
    );
  }
}

class _CycleLogTile extends StatelessWidget {
  const _CycleLogTile({
    required this.row,
    required this.today,
    required this.cycleGapDays,
    required this.l10n,
    required this.c,
    required this.onTap,
  });

  final CycleLogRow row;
  final String today;
  final int? cycleGapDays;
  final AppLocalizations l10n;
  final NestColors c;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final startLabel = Formatters.dayLabel(row.startDate, today, l10n);
    final end = row.endDate;
    final rec = CycleRecord(
      id: row.id,
      startDate: row.startDate,
      endDate: row.endDate,
      flow: row.flow,
      painLevel: row.painLevel,
      mood: row.mood,
      symptoms: parseCycleSymptoms(row.symptoms),
      temperatureC: row.temperatureC,
      notes: row.notes,
    );
    final periodDays = rec.periodDays;
    final String rangeTitle;
    if (end == null || end.isEmpty) {
      rangeTitle = '$startLabel · ${l10n.cycleOngoing}';
    } else {
      final endLabel = Formatters.dayLabel(end, today, l10n);
      rangeTitle = periodDays != null
          ? '$startLabel – $endLabel · ${l10n.cycleDaysValue(periodDays)}'
          : '$startLabel – $endLabel';
    }

    final tags = <String>[
      cycleFlowLabel(l10n, row.flow),
      if (row.painLevel > 0) cyclePainLabel(l10n, row.painLevel),
      if (row.mood.isNotEmpty) cycleMoodLabel(l10n, row.mood),
      if (row.temperatureC != null)
        l10n.cycleTempValue(row.temperatureC!.toStringAsFixed(1)),
      for (final sym in rec.symptoms) cycleSymptomLabel(l10n, sym),
    ];

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      rangeTitle,
                      style: NestText.itemTitle16.copyWith(color: c.ink),
                    ),
                  ),
                  if (cycleGapDays != null) ...[
                    const SizedBox(width: 8),
                    NestTag(label: l10n.cycleCycleGapTag(cycleGapDays!)),
                  ],
                ],
              ),
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final t in tags) NestTag(label: t),
                  ],
                ),
              ],
              if (row.notes.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  row.notes.trim(),
                  style: NestText.meta13.copyWith(color: c.ink2),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
