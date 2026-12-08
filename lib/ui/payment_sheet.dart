import 'package:flutter/material.dart';

import '../domain/circle.dart';
import '../domain/money.dart';
import 'circle_screen.dart';

/// Records one contribution. Nothing reaches the ledger until Save is
/// pressed, and once it has, it can only be voided, never edited.
Future<void> showPaymentSheet(
  BuildContext context,
  Circle circle,
  int cycle,
  Member member,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _PaymentSheet(circle: circle, cycle: cycle, member: member),
);

class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({
    required this.circle,
    required this.cycle,
    required this.member,
  });

  final Circle circle;
  final int cycle;
  final Member member;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  late final int _left = widget.circle.state.remaining(
    widget.cycle,
    widget.member.id,
  );
  late final TextEditingController _amount = TextEditingController(
    text: formatPeso(_left).substring(1),
  );
  final TextEditingController _reference = TextEditingController();
  String _method = paymentMethods.first;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _save(int amount) async {
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final ok = await postEntry(
      context,
      widget.circle.id,
      (c, at) => c.recordContribution(
        cycle: widget.cycle,
        memberId: widget.member.id,
        amount: amount,
        method: _method,
        reference: _reference.text,
        at: at,
      ),
    );
    if (!mounted) return;
    if (ok) {
      navigator.pop();
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final amount = parsePeso(_amount.text);
    final problem = amount == null
        ? 'Enter the amount received, in pesos.'
        : amount > _left
        ? '${widget.member.name} only owes ${formatPeso(_left)} for this cycle.'
        : null;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          18,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '${widget.member.name} · cycle ${widget.cycle}',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Still to pay: ${formatPeso(_left)}',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Amount received',
                prefixText: '₱ ',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: <Widget>[
                for (final m in paymentMethods)
                  ChoiceChip(
                    label: Text(switch (m) {
                      'gcash' => 'GCash',
                      'cash' => 'Cash',
                      _ => 'Other',
                    }),
                    selected: _method == m,
                    onSelected: (_) => setState(() => _method = m),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reference,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'Reference number (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 10),
            Text(
              problem ??
                  'Once saved, this line cannot be edited or deleted — only '
                      'voided with a reason.',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: problem == null && !_saving
                  ? () => _save(amount!)
                  : null,
              child: const Text('Save to the ledger'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
