import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/data/db/database.dart';
import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/cycle_tracker.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/dates.dart';
import 'package:nm_flat/core/ui/formatters.dart';
import 'package:nm_flat/features/cycle/cycle_labels.dart';
import 'package:nm_flat/features/staff/staff_providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

Future<void> showCycleLogSheet(
  BuildContext context, {
  CycleLogRow? existing,
}) => showNestSheet<void>(
  context,
  (_) => _CycleLogSheet(existing: existing),
);

class _CycleLogSheet extends ConsumerStatefulWidget {
  const _CycleLogSheet({this.existing});

  final CycleLogRow? existing;

  @override
  ConsumerState<_CycleLogSheet> createState() => _CycleLogSheetState();
}

class _CycleLogSheetState extends ConsumerState<_CycleLogSheet> {
  late String _startDate;
  String? _endDate;
  late String _flow;
  late int _painLevel;
  late String _mood;
  late Set<String> _symptoms;
  final _tempCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  String? _dateError;
  String? _tempError;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      _startDate = ex.startDate.isEmpty
          ? ref.read(todayDateProvider)
          : ex.startDate;
      _endDate = (ex.endDate == null || ex.endDate!.isEmpty)
          ? null
          : ex.endDate;
      _flow = normalizeFlow(ex.flow);
      _painLevel = clampPainLevel(ex.painLevel);
      _mood = ex.mood;
      _symptoms = parseCycleSymptoms(ex.symptoms).toSet();
      if (ex.temperatureC != null) {
        _tempCtrl.text = ex.temperatureC!.toStringAsFixed(1);
      }
      _notesCtrl.text = ex.notes;
    } else {
      _startDate = ref.read(todayDateProvider);
      _endDate = null;
      _flow = 'medium';
      _painLevel = 0;
      _mood = '';
      _symptoms = <String>{};
    }
  }

  @override
  void dispose() {
    _tempCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickStartDate(String today) async {
    final todayDt = Dates.parse(today);
    final initial = Dates.parse(_startDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(todayDt) ? todayDt : initial,
      firstDate: DateTime(todayDt.year - 5, 1, 1),
      lastDate: todayDt,
    );
    if (picked != null && mounted) {
      setState(() {
        _startDate = Dates.iso(picked);
        _dateError = null;
      });
    }
  }

  Future<void> _pickEndDate(String today) async {
    final todayDt = Dates.parse(today);
    final startDt = Dates.parse(_startDate);
    final currentEnd = _endDate != null ? Dates.parse(_endDate!) : todayDt;
    final initial = currentEnd.isBefore(startDt)
        ? startDt
        : (currentEnd.isAfter(todayDt) ? todayDt : currentEnd);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: startDt,
      lastDate: DateTime(todayDt.year + 1, todayDt.month, todayDt.day),
    );
    if (picked != null && mounted) {
      setState(() {
        _endDate = Dates.iso(picked);
        _dateError = null;
      });
    }
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (_saving) return;
    final end = _endDate;
    if (end != null && end.isNotEmpty && Dates.daysBetween(_startDate, end) < 0) {
      setState(() => _dateError = l10n.cycleEndBeforeStartErr);
      return;
    }

    final rawTemp = _tempCtrl.text.trim();
    double? tempC;
    if (rawTemp.isNotEmpty) {
      tempC = parseTemperatureC(rawTemp);
      if (tempC == null) {
        setState(() => _tempError = l10n.cycleTempError);
        return;
      }
    }

    setState(() {
      _saving = true;
      _dateError = null;
      _tempError = null;
    });
    var closed = false;
    try {
      final repo = ref.read(cycleRepoProvider);
      final snack = ref.read(snackbarProvider);
      final ex = widget.existing;
      if (ex == null) {
        final res = await repo.createLog(
          startDate: _startDate,
          endDate: end,
          flow: _flow,
          painLevel: _painLevel,
          mood: _mood,
          symptoms: _symptoms.toList(),
          temperatureC: tempC,
          notes: _notesCtrl.text,
        );
        if (!mounted) return;
        closed = true;
        Navigator.of(context).pop();
        snack.show(l10n.cycleSavedToast, undo: res.undo);
      } else {
        final res = await repo.updateLog(
          ex.id,
          startDate: _startDate,
          endDate: end,
          flow: _flow,
          painLevel: _painLevel,
          mood: _mood,
          symptoms: _symptoms.toList(),
          temperatureC: tempC,
          notes: _notesCtrl.text,
        );
        if (!mounted) return;
        closed = true;
        Navigator.of(context).pop();
        snack.show(l10n.cycleUpdatedToast, undo: res.undo);
      }
    } finally {
      if (!closed && mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete(AppLocalizations l10n) async {
    final ex = widget.existing;
    if (ex == null || _saving) return;
    setState(() => _saving = true);
    var closed = false;
    try {
      final res = await ref.read(cycleRepoProvider).deleteLog(ex.id);
      if (!mounted) return;
      closed = true;
      Navigator.of(context).pop();
      ref.read(snackbarProvider).show(l10n.cycleDeletedToast, undo: res.undo);
    } finally {
      if (!closed && mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    final today = ref.watch(todayDateProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NestSheetHeader(
          title: _isEdit ? l10n.cycleEditEntry : l10n.cycleLogPeriod,
        ),
        Text(
          l10n.cycleStartDate,
          style: NestText.small12.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            NestChip(
              label: Formatters.dayLabel(_startDate, today, l10n),
              selected: true,
              onTap: () => _pickStartDate(today),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          l10n.cycleEndDate,
          style: NestText.small12.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            NestChip(
              label: l10n.cycleStillOngoing,
              selected: _endDate == null,
              onTap: () => setState(() {
                _endDate = null;
                _dateError = null;
              }),
            ),
            NestChip(
              label: _endDate == null
                  ? l10n.cyclePickEndDate
                  : Formatters.dayLabel(_endDate!, today, l10n),
              selected: _endDate != null,
              onTap: () => _pickEndDate(today),
            ),
          ],
        ),
        if (_dateError != null) ...[
          const SizedBox(height: 6),
          Text(_dateError!, style: NestText.small12.copyWith(color: c.danger)),
        ],
        const SizedBox(height: 16),
        Text(
          l10n.cycleFlowLabel,
          style: NestText.small12.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final level in kCycleFlowLevels)
              NestChip(
                label: cycleFlowLabel(l10n, level),
                selected: _flow == level,
                onTap: () => setState(() => _flow = level),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          l10n.cyclePainLabel,
          style: NestText.small12.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (var level = 0; level <= 3; level++)
              NestChip(
                label: cyclePainLabel(l10n, level),
                selected: _painLevel == level,
                onTap: () => setState(() => _painLevel = level),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          l10n.cycleMoodLabel,
          style: NestText.small12.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final mood in kCycleMoods)
              NestChip(
                label: cycleMoodLabel(l10n, mood),
                selected: _mood == mood,
                onTap: () =>
                    setState(() => _mood = _mood == mood ? '' : mood),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          l10n.cycleSymptomsLabel,
          style: NestText.small12.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final sym in kCycleSymptoms)
              NestChip(
                label: cycleSymptomLabel(l10n, sym),
                selected: _symptoms.contains(sym),
                onTap: () => setState(() {
                  if (_symptoms.contains(sym)) {
                    _symptoms.remove(sym);
                  } else {
                    _symptoms.add(sym);
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _tempCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          onChanged: (_) {
            if (_tempError != null) setState(() => _tempError = null);
          },
          decoration: InputDecoration(
            labelText: l10n.cycleTempLabel,
            hintText: l10n.cycleTempHint,
            errorText: _tempError,
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _notesCtrl,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: l10n.cycleNotesLabel,
            hintText: l10n.cycleNotesHint,
          ),
        ),
        const SizedBox(height: 20),
        NestButton(
          label: _isEdit ? l10n.cycleSaveChanges : l10n.cycleSave,
          kind: NestButtonKind.primary,
          size: NestButtonSize.block,
          onPressed: _saving ? null : () => _save(l10n),
        ),
        if (_isEdit) ...[
          const SizedBox(height: 10),
          NestButton(
            label: l10n.cycleDelete,
            kind: NestButtonKind.dangerGhost,
            size: NestButtonSize.block,
            onPressed: _saving ? null : () => _delete(l10n),
          ),
        ],
      ],
    );
  }
}
