import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nm_flat/core/design/components/components.dart';
import 'package:nm_flat/core/domain/settlement_state.dart';
import 'package:nm_flat/core/providers.dart';
import 'package:nm_flat/core/time/dates.dart';
import 'package:nm_flat/core/ui/formatters.dart';
import 'package:nm_flat/core/util/money.dart';
import 'package:nm_flat/features/salary/salary_providers.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

bool _markPaidBusy = false;

Future<void> showMarkPaidSheet(
  BuildContext context, {
  required SalaryView view,
  required String month,
}) {
  if (_markPaidBusy) return Future<void>.value();
  return showNestSheet<void>(
    context,
    (_) => _MarkPaidSheet(view: view, month: month),
  );
}

Future<void> showEditPaidSheet(
  BuildContext context, {
  required SalaryView view,
  required String month,
  required AttemptData existing,
  String? fallbackNote,
}) {
  if (_markPaidBusy) return Future<void>.value();
  return showNestSheet<void>(
    context,
    (_) => _MarkPaidSheet(
      view: view,
      month: month,
      existing: existing,
      fallbackNote: fallbackNote,
    ),
  );
}

String _formatEditableRupees(int paise) {
  if (paise <= 0) return '';
  if (paise % 100 == 0) return '${paise ~/ 100}';
  return (paise / 100).toStringAsFixed(2);
}

class _MarkPaidSheet extends ConsumerStatefulWidget {
  const _MarkPaidSheet({
    required this.view,
    required this.month,
    this.existing,
    this.fallbackNote,
  });

  final SalaryView view;
  final String month;
  final AttemptData? existing;
  final String? fallbackNote;

  @override
  ConsumerState<_MarkPaidSheet> createState() => _MarkPaidSheetState();
}

class _MarkPaidSheetState extends ConsumerState<_MarkPaidSheet> {
  late String _method;
  late DateTime _paidDate;
  late TimeOfDay _paidTime;
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  final _amountFocus = FocusNode();
  bool _addToExpense = true;
  String? _amountError;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;
  int get _calculatedPaise => widget.view.shown.toPayRupees * 100;

  @override
  void initState() {
    super.initState();
    final ex = widget.existing;
    if (ex != null) {
      _method = ex.method ?? 'upi';
      final dt = DateTime.fromMillisecondsSinceEpoch(ex.effectivePaidAt);
      _paidDate = DateTime(dt.year, dt.month, dt.day);
      _paidTime = TimeOfDay(hour: dt.hour, minute: dt.minute);
      _amountCtrl = TextEditingController(
        text: _formatEditableRupees(ex.amountPaise),
      );
      _noteCtrl = TextEditingController(
        text: ex.note ?? widget.fallbackNote ?? '',
      );
    } else {
      final now = ref.read(clockProvider).now();
      _method = 'upi';
      _paidDate = DateTime(now.year, now.month, now.day);
      _paidTime = TimeOfDay(hour: now.hour, minute: now.minute);
      _amountCtrl = TextEditingController(
        text: _formatEditableRupees(widget.view.payroll.toPayRupees * 100),
      );
      _noteCtrl = TextEditingController();
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _amountFocus.dispose();
    super.dispose();
  }

  DateTime get _combinedDateTime => DateTime(
    _paidDate.year,
    _paidDate.month,
    _paidDate.day,
    _paidTime.hour,
    _paidTime.minute,
  );

  int? get _parsedAmountPaise {
    final paise = Money.parseRupees(_amountCtrl.text);
    if (paise == null || paise <= 0 || paise > 100000000) return null;
    return paise;
  }

  Future<void> _pickDate() async {
    final now = ref.read(clockProvider).now();
    final todayDt = DateTime(now.year, now.month, now.day);
    final firstDate = DateTime(todayDt.year - 2, todayDt.month, todayDt.day);
    final lastDate = _paidDate.isAfter(todayDt) ? _paidDate : todayDt;
    final initial = _paidDate.isBefore(firstDate) ? firstDate : _paidDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
    );
    if (picked != null && mounted) {
      setState(
        () => _paidDate = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _paidTime,
    );
    if (picked != null && mounted) {
      setState(() => _paidTime = picked);
    }
  }

  Future<void> _confirm(AppLocalizations l10n) async {
    if (_saving) return;
    final paidPaise = _parsedAmountPaise;
    if (paidPaise == null) {
      setState(() => _amountError = l10n.salaryCheckAmount);
      _amountFocus.requestFocus();
      return;
    }
    setState(() {
      _saving = true;
      _amountError = null;
    });
    final repo = ref.read(salaryRepoProvider);
    final snack = ref.read(snackbarProvider);
    final today = Dates.today(ref.read(clockProvider));
    final name = widget.view.staff.name ?? '';
    final monthName = Formatters.monthName(widget.month);
    final paidAtMs = _combinedDateTime.millisecondsSinceEpoch;
    final paidDateIso = Dates.iso(_paidDate);
    final noteText = _noteCtrl.text.trim();
    final amountText = Money.format(paidPaise);
    final ex = widget.existing;
    _markPaidBusy = true;
    try {
      Navigator.of(context).pop();
      if (ex != null) {
        final res = await repo.updatePaymentDetails(
          attemptId: ex.id,
          method: _method,
          paidAt: paidAtMs,
          note: noteText,
          expenseId: ex.expenseId,
          amountPaise: paidPaise,
        );
        if (res.undo != null) {
          snack.show(l10n.salaryPaymentUpdatedSnack, undo: res.undo);
        }
      } else {
        final res = await repo.markPaid(
          staffId: widget.view.staff.id,
          month: widget.month,
          r: widget.view.payroll,
          method: _method,
          merchantText: l10n.salaryExpenseMerchant(name, monthName),
          today: today,
          date: paidDateIso,
          paidAt: paidAtMs,
          note: noteText,
          addToExpense: _addToExpense,
          amountPaise: paidPaise,
        );
        if (res.undo != null) {
          snack.show(
            _addToExpense
                ? l10n.salaryPaidSnack(amountText, name)
                : l10n.salaryPaidSnackNoExpense(amountText, name),
          );
        }
      }
    } on Object {
      // Ignore write errors after closing the sheet.
    } finally {
      _markPaidBusy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.nest;
    final today = Dates.today(ref.read(clockProvider));
    final enteredPaise = _parsedAmountPaise;
    final titleAmount = Money.format(
      enteredPaise ?? widget.existing?.amountPaise ?? _calculatedPaise,
    );
    final isOverridden =
        _calculatedPaise > 0 &&
        enteredPaise != null &&
        enteredPaise != _calculatedPaise;
    final dateIso = Dates.iso(_paidDate);
    final dateText = Formatters.dayLabel(dateIso, today, l10n);
    final timeText = Formatters.time12(_combinedDateTime, l10n.localeName);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        NestSheetHeader(
          title: _isEdit
              ? l10n.salaryEditPayment
              : l10n.salaryMarkPaidTitle(titleAmount),
        ),
        TextField(
          controller: _amountCtrl,
          focusNode: _amountFocus,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() => _amountError = null),
          decoration: InputDecoration(
            labelText: l10n.salaryPaidAmountLabel,
            errorText: _amountError,
            suffixIcon: isOverridden
                ? TextButton(
                    onPressed: () {
                      setState(() {
                        _amountCtrl.text = _formatEditableRupees(
                          _calculatedPaise,
                        );
                        _amountError = null;
                      });
                    },
                    child: Text(l10n.salaryResetAmount),
                  )
                : null,
          ),
        ),
        if (_calculatedPaise > 0) ...[
          const SizedBox(height: 4),
          Text(
            l10n.salaryAutoCalculated(Money.format(_calculatedPaise)),
            style: NestText.meta13.copyWith(color: c.ink3),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          l10n.salaryPaidWith,
          style: NestText.small12.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            NestChip(
              label: l10n.salaryMethodCash,
              selected: _method == 'cash',
              onTap: () => setState(() => _method = 'cash'),
            ),
            NestChip(
              label: l10n.salaryMethodUpi,
              selected: _method == 'upi',
              onTap: () => setState(() => _method = 'upi'),
            ),
            NestChip(
              label: l10n.salaryMethodBank,
              selected: _method == 'bank',
              onTap: () => setState(() => _method = 'bank'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          l10n.salaryPaidWhen,
          style: NestText.small12.copyWith(color: c.ink2),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            Semantics(
              label: l10n.salaryPaidDateLabel,
              button: true,
              child: NestChip(
                label: dateText,
                leading: Icon(
                  Icons.calendar_today_outlined,
                  size: 16,
                  color: c.paper,
                ),
                selected: true,
                onTap: _pickDate,
              ),
            ),
            Semantics(
              label: l10n.salaryPaidTimeLabel,
              button: true,
              child: NestChip(
                label: timeText,
                leading: Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: c.paper,
                ),
                selected: true,
                onTap: _pickTime,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _noteCtrl,
          maxLength: 200,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: l10n.salaryPaidComments,
            hintText: l10n.salaryPaidCommentsHint,
            counterText: '',
          ),
        ),
        if (!_isEdit) ...[
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _addToExpense = !_addToExpense),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  NestCheckbox(
                    value: _addToExpense,
                    semanticLabel: l10n.salaryAddToExpense,
                    onChanged: (v) => setState(() => _addToExpense = v),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.salaryAddToExpense,
                          style: NestText.body15.copyWith(color: c.ink),
                        ),
                        Text(
                          l10n.salaryAddToExpenseSub,
                          style: NestText.meta13.copyWith(color: c.ink3),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        NestButton(
          label: _isEdit ? l10n.moneySaveChanges : l10n.salaryMarkPaidConfirm,
          kind: NestButtonKind.primary,
          size: NestButtonSize.block,
          onPressed: _saving ? null : () => _confirm(l10n),
        ),
      ],
    );
  }
}
