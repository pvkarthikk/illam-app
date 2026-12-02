import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/history_retention.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

Future<void> showHistoryRetentionSheet(
  BuildContext context,
  WidgetRef ref,
) => showNestSheet<void>(context, (_) => const _HistoryRetentionSheet());

class _HistoryRetentionSheet extends ConsumerStatefulWidget {
  const _HistoryRetentionSheet();

  @override
  ConsumerState<_HistoryRetentionSheet> createState() =>
      _HistoryRetentionSheetState();
}

class _HistoryRetentionSheetState
    extends ConsumerState<_HistoryRetentionSheet> {
  late final TextEditingController _daysCtrl;
  int? _selectedPreset;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final current = ref.read(historyRetentionDaysProvider);
    _daysCtrl = TextEditingController(text: '$current');
    _selectedPreset = kHistoryRetentionPresets.contains(current)
        ? current
        : null;
  }

  @override
  void dispose() {
    _daysCtrl.dispose();
    super.dispose();
  }

  void _pickPreset(int days) {
    setState(() {
      _selectedPreset = days;
      _daysCtrl.text = '$days';
      _error = null;
    });
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (_saving) return;
    final parsed = parseHistoryRetentionDays(_daysCtrl.text);
    if (parsed == null) {
      setState(() => _error = l10n.historyDaysError);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(historyRetentionDaysProvider.notifier).setDays(parsed);
      if (!mounted) return;
      final snack = ref.read(snackbarProvider);
      Navigator.of(context).pop();
      snack.show(l10n.historyRetentionSaved(parsed));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NestSheetHeader(
          title: l10n.historyRetentionTitle,
          lead: l10n.historyRetentionLead,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final days in kHistoryRetentionPresets)
              NestChip(
                label: l10n.historyPresetDays(days),
                selected: _selectedPreset == days,
                onTap: () => _pickPreset(days),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _daysCtrl,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: l10n.historyCustomDaysLabel,
            errorText: _error,
          ),
          onChanged: (raw) {
            final parsed = parseHistoryRetentionDays(raw);
            setState(() {
              _selectedPreset =
                  parsed != null && kHistoryRetentionPresets.contains(parsed)
                  ? parsed
                  : null;
              if (_error != null) _error = null;
            });
          },
          onSubmitted: (_) => _save(l10n),
        ),
        const SizedBox(height: 20),
        NestButton(
          label: l10n.historySave,
          kind: NestButtonKind.primary,
          size: NestButtonSize.block,
          onPressed: _saving ? null : () => _save(l10n),
        ),
      ],
    );
  }
}
