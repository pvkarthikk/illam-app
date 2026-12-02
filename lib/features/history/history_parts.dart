import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/repo/tasks_repo.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/history_retention.dart';
import 'package:nm_flat/core/ui/formatters.dart';
import 'package:nm_flat/features/lists/lists_text.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

class HistoryTrackingBanner extends StatelessWidget {
  const HistoryTrackingBanner({
    super.key,
    required this.days,
    required this.onConfigure,
  });

  final int days;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: NestCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.history_toggle_off_rounded, size: 20, color: c.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l10n.historyKeepingBanner(days),
                style: NestText.meta13.copyWith(color: c.ink2),
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: TextButton(
                onPressed: onConfigure,
                child: Text(l10n.historyChangeDays),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HistoryDayHeader extends StatelessWidget {
  const HistoryDayHeader({
    super.key,
    required this.date,
    required this.today,
    required this.count,
  });

  final String date;
  final String today;
  final int count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    final label = date.isEmpty
        ? ''
        : Formatters.dayLabel(date, today, l10n).toUpperCase();

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  label,
                  style: NestText.section13.copyWith(color: c.ink2),
                ),
              ),
            ),
            Text('$count', style: NestText.small12.copyWith(color: c.ink3)),
          ],
        ),
      ),
    );
  }
}

class HistoryEntryRow extends StatelessWidget {
  const HistoryEntryRow({
    super.key,
    required this.entry,
    required this.peopleById,
  });

  final HistoryEntry entry;
  final Map<String, TaskPerson> peopleById;

  String? _doneByLabel(AppLocalizations l10n) {
    final id = entry.doneBy;
    if (id == null || id.isEmpty) return null;
    final p = peopleById[id];
    if (p == null) return null;
    return personName(l10n, p);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    final timeStr = entry.hasExactTime && entry.doneAtMs > 0
        ? Formatters.time12Ms(entry.doneAtMs, l10n.localeName)
        : null;
    final byName = _doneByLabel(l10n);

    final metaParts = <String>[
      if (entry.isShopping) ...[
        if (entry.bucket.isNotEmpty) channelName(l10n, entry.bucket),
        if (entry.category.isNotEmpty) entry.category,
      ] else if (entry.kind == HistoryEntryKind.routine) ...[
        l10n.historyKindRoutine,
        if (entry.detail.isNotEmpty) entry.detail,
      ] else ...[
        l10n.historyKindTodo,
      ],
      ?timeStr,
      if (byName != null) l10n.historyDoneBy(byName),
    ];

    final Widget leading;
    if (entry.isShopping && entry.bucket.isNotEmpty) {
      leading = ChannelBadge(channel: entry.bucket, size: 36);
    } else if (entry.isShopping) {
      leading = _KindBadge(
        icon: Icons.shopping_bag_outlined,
        bg: c.primarySoft,
        fg: c.primary,
      );
    } else if (entry.kind == HistoryEntryKind.routine) {
      leading = _KindBadge(
        icon: Icons.event_repeat_rounded,
        bg: c.accentSoft,
        fg: c.accent,
      );
    } else {
      leading = _KindBadge(
        icon: Icons.task_alt_rounded,
        bg: c.primarySoft,
        fg: c.primary,
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      entry.title,
                      style: NestText.itemTitle16.copyWith(color: c.ink),
                    ),
                    if (entry.isShopping && entry.detail.isNotEmpty)
                      NestTag(label: entry.detail),
                    if (entry.isPendingClear)
                      NestTag(
                        label: l10n.historyNotClearedTag,
                        kind: NestTagKind.ok,
                      ),
                  ],
                ),
                if (metaParts.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    metaParts.join(' · '),
                    style: NestText.meta13.copyWith(color: c.ink3),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KindBadge extends StatelessWidget {
  const _KindBadge({required this.icon, required this.bg, required this.fg});

  final IconData icon;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 20, color: fg),
    );
  }
}
