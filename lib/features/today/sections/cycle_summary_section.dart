import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/cycle_tracker.dart';
import 'package:nm_flat/core/nav/routes.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/features/cycle/cycle_labels.dart';
import 'package:nm_flat/features/cycle/cycle_log_sheet.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

/// Compact summary card on Today — completely hidden while cycle tracker is disabled.
class CycleSummarySection extends ConsumerWidget {
  const CycleSummarySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(cycleTrackerEnabledProvider);
    if (!enabled) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    final summary = ref.watch(cycleSummaryProvider);
    final phaseText = cyclePhaseLabel(l10n, summary.currentPhase);
    final phaseKind = switch (summary.currentPhase) {
      CyclePhase.period => NestTagKind.danger,
      CyclePhase.ovulation || CyclePhase.fertile => NestTagKind.accent,
      CyclePhase.follicular || CyclePhase.luteal => NestTagKind.ok,
      CyclePhase.unknown => NestTagKind.neutral,
    };

    final String title;
    if (summary.isPeriodActive && summary.currentPeriodDay != null) {
      title = l10n.cyclePeriodDayLabel(summary.currentPeriodDay!);
    } else if (summary.currentCycleDay != null) {
      title = l10n.cycleDayLabel(summary.currentCycleDay!);
    } else {
      title = l10n.cycleEmptyTitle;
    }

    final daysUntil = summary.daysUntilNextPeriod;
    final String subtitle;
    if (daysUntil == null || summary.nextPeriodDate == null) {
      subtitle = l10n.cycleProfileSubEmpty;
    } else if (daysUntil >= 0) {
      subtitle =
          '${l10n.cycleNextPeriodIn(daysUntil)} · ${formatCycleShortDate(summary.nextPeriodDate!, l10n)}';
    } else {
      subtitle = l10n.cyclePeriodLate(-daysUntil);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        SectionHeader(
          title: l10n.cycleTitle,
          actionLabel: l10n.cycleTodayOpen,
          onAction: () => context.push(Routes.cycle),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: NestCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => context.push(Routes.cycle),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              title,
                              style: NestText.itemTitle16.copyWith(color: c.ink),
                            ),
                            if (phaseText.isNotEmpty)
                              NestTag(label: phaseText, kind: phaseKind),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: NestText.meta13.copyWith(color: c.ink3),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                NestButton(
                  label: l10n.cycleLogPeriod,
                  kind: NestButtonKind.ghost,
                  onPressed: () => showCycleLogSheet(context),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
