import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/channels.dart';
import 'package:nm_flat/core/domain/history_retention.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/features/history/history_controller.dart';
import 'package:nm_flat/features/history/history_parts.dart';
import 'package:nm_flat/features/history/history_retention_sheet.dart';
import 'package:nm_flat/features/lists/lists_text.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key, this.initialTab = 'all'});

  final String initialTab;

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final _searchCtrl = TextEditingController();
  late String _tab;
  HistoryEntryKind? _taskKind;
  String? _channel;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tab = switch (widget.initialTab) {
      'tasks' || 'shopping' => widget.initialTab,
      _ => 'all',
    };
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    final retentionDays = ref.watch(historyRetentionDaysProvider);
    final today = ref.watch(todayDateProvider);
    final peopleById = ref.watch(taskPeopleByIdProvider);
    final entriesAsync = ref.watch(historyEntriesProvider);

    final allEntries = entriesAsync.value ?? const <HistoryEntry>[];
    final tasksCount = allEntries.where((e) => e.isTask).length;
    final shoppingCount = allEntries.where((e) => e.isShopping).length;

    final presentChannels = <String>[
      for (final ch in allListChannels)
        if (allEntries.any((e) => e.isShopping && e.bucket == ch)) ch,
    ];
    final effectiveChannel =
        _channel != null && presentChannels.contains(_channel)
        ? _channel
        : null;

    final filtered = filterHistoryEntries(
      allEntries,
      tab: _tab,
      taskKind: _tab == 'tasks' ? _taskKind : null,
      channel: _tab == 'shopping' ? effectiveChannel : null,
      query: _query,
      extraSearchText: (e) {
        final parts = <String>[];
        if (e.isShopping && e.bucket.isNotEmpty) {
          parts.add(channelName(l10n, e.bucket));
        }
        final byId = e.doneBy;
        if (byId != null && peopleById[byId] != null) {
          parts.add(peopleById[byId]!.firstName);
        }
        return parts.join(' ');
      },
    );
    final dayGroups = groupHistoryByDate(filtered);
    final hasActiveFilter =
        _query.trim().isNotEmpty ||
        (_tab == 'tasks' && _taskKind != null) ||
        (_tab == 'shopping' && effectiveChannel != null);

    return Scaffold(
      appBar: NestTopBar.sub(
        title: l10n.historyTitle,
        subtitle: l10n.historyWindowSubtitle(retentionDays),
        actions: [
          IconButton(
            tooltip: l10n.historyConfigureTooltip,
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => showHistoryRetentionSheet(context, ref),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: SegmentedTabs<String>(
                      segments: [
                        ('all', l10n.historyTabAll, allEntries.length),
                        ('tasks', l10n.historyTabTasks, tasksCount),
                        ('shopping', l10n.historyTabShopping, shoppingCount),
                      ],
                      selected: _tab,
                      onChanged: (next) => setState(() {
                        _tab = next;
                        _taskKind = null;
                        _channel = null;
                      }),
                    ),
                  ),
                  HistoryTrackingBanner(
                    days: retentionDays,
                    onConfigure: () => showHistoryRetentionSheet(context, ref),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      controller: _searchCtrl,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: l10n.historySearchHint,
                        prefixIcon: const Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  if (_tab == 'tasks')
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Row(
                        children: [
                          NestChip(
                            label: l10n.historyFilterAllTasks,
                            selected: _taskKind == null,
                            onTap: () => setState(() => _taskKind = null),
                          ),
                          const SizedBox(width: 8),
                          NestChip(
                            label: l10n.historyFilterRoutines,
                            selected: _taskKind == HistoryEntryKind.routine,
                            onTap: () => setState(
                              () => _taskKind = HistoryEntryKind.routine,
                            ),
                          ),
                          const SizedBox(width: 8),
                          NestChip(
                            label: l10n.historyFilterTodos,
                            selected: _taskKind == HistoryEntryKind.todo,
                            onTap: () => setState(
                              () => _taskKind = HistoryEntryKind.todo,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_tab == 'shopping' && presentChannels.length > 1)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Row(
                        children: [
                          NestChip(
                            label: l10n.listsAll,
                            selected: effectiveChannel == null,
                            onTap: () => setState(() => _channel = null),
                          ),
                          for (final ch in presentChannels) ...[
                            const SizedBox(width: 8),
                            NestChip(
                              label: channelName(l10n, ch),
                              selected: effectiveChannel == ch,
                              dotColor: ch == 'offline'
                                  ? null
                                  : NestPalette.channels[ch]?.bg,
                              onTap: () => setState(() => _channel = ch),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (entriesAsync.isLoading && allEntries.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              )
            else if (entriesAsync.hasError && allEntries.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      '${entriesAsync.error}',
                      style: NestText.body15.copyWith(color: c.danger),
                    ),
                  ),
                ),
              )
            else if (dayGroups.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 16,
                  ),
                  child: EmptyState(
                    icon: Icons.history_rounded,
                    title: hasActiveFilter
                        ? l10n.historyNoMatch
                        : l10n.historyEmptyTitle,
                    body: hasActiveFilter
                        ? l10n.historyKeepingBanner(retentionDays)
                        : l10n.historyEmptyBody(retentionDays),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    for (final group in dayGroups) ...[
                      SliverToBoxAdapter(
                        child: HistoryDayHeader(
                          date: group.date,
                          today: today,
                          count: group.entries.length,
                        ),
                      ),
                      DecoratedSliver(
                        decoration: NestCard.cardDecoration(context),
                        sliver: SliverPadding(
                          padding: const EdgeInsets.all(1),
                          sliver: SliverList.builder(
                            itemCount: group.entries.length,
                            itemBuilder: (context, i) {
                              final entry = group.entries[i];
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (i > 0) Container(height: 1, color: c.line),
                                  HistoryEntryRow(
                                    entry: entry,
                                    peopleById: peopleById,
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 16)),
                    ],
                  ],
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }
}
