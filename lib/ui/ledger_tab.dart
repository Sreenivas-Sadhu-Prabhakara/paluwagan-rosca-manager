import 'package:flutter/material.dart';

import '../domain/circle.dart';
import '../domain/dates.dart';
import '../domain/ledger.dart';
import '../domain/statement.dart';
import 'app_scope.dart';
import 'circle_screen.dart';
import 'text_sheet.dart';
import 'theme.dart';

/// Every entry the circle has ever written, newest first, each with the code
/// that ties it to all the entries before it.
class LedgerTab extends StatelessWidget {
  const LedgerTab({required this.circle, super.key});

  final Circle circle;

  Future<void> _void(BuildContext context, LedgerEntry entry) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _VoidDialog(
        entry: entry,
        description: describeEntry(entry, circle.state),
      ),
    );
    if (reason == null || !context.mounted) return;
    await postEntry(
      context,
      circle.id,
      (c, at) => c.voidEntry(entry.seq, reason, at),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entries = circle.ledger.entries;
    final voided = voidedSeqs(circle.state);
    final broken = circle.brokenAt;
    final today = dateOnly(BookScope.of(context).now);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  broken == null
                      ? 'Verified · ${entries.length} entries'
                      : 'Check FAILED at entry #$broken',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: broken == null
                        ? AppTheme.paid(scheme)
                        : AppTheme.owed(scheme),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Code at entry #${entries.length}: ${shortCode(circle.ledger.head)}',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'Each code depends on every entry before it. Members who '
                  'keep a statement can check later that nothing they saw '
                  'was changed.',
                  style: TextStyle(
                    fontSize: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.ios_share_outlined),
                  label: const Text('Share the ledger with the circle'),
                  onPressed: () => showTextSheet(
                    context,
                    title: 'Ledger statement',
                    text: ledgerStatement(circle, today),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => _CheckDialog(ledger: circle.ledger),
                        ),
                        child: const Text('Check a code'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => showTextSheet(
                          context,
                          title: 'Ledger as CSV',
                          text: ledgerCsv(circle),
                          note:
                              'Copy or share this into a file ending in .csv to '
                              'open it in a spreadsheet. It is also your backup.',
                        ),
                        child: const Text('Export CSV'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final e in entries.reversed)
          _EntryRow(
            entry: e,
            description: describeEntry(e, circle.state),
            voided: voided.contains(e.seq),
            failed: broken != null && e.seq >= broken,
            onVoid:
                broken == null &&
                    !voided.contains(e.seq) &&
                    (e.type == EntryType.contributionPaid ||
                        e.type == EntryType.payoutReleased)
                ? () => _void(context, e)
                : null,
          ),
      ],
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({
    required this.entry,
    required this.description,
    required this.voided,
    required this.failed,
    required this.onVoid,
  });

  final LedgerEntry entry;
  final String description;
  final bool voided;
  final bool failed;
  final VoidCallback? onVoid;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '#${entry.seq} · ${formatStamp(entry.at)} · ${shortCode(entry.hash)}'
                  '${failed ? ' · NOT VERIFIED' : ''}',
                  style: TextStyle(
                    fontSize: 13,
                    color: failed
                        ? AppTheme.owed(scheme)
                        : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 16,
                    decoration: voided ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (voided)
                  Text(
                    'VOIDED',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.owed(scheme),
                    ),
                  ),
              ],
            ),
          ),
          if (onVoid != null)
            TextButton(
              onPressed: onVoid,
              child: Text('Void', semanticsLabel: 'Void entry ${entry.seq}'),
            ),
        ],
      ),
    );
  }
}

class _VoidDialog extends StatefulWidget {
  const _VoidDialog({required this.entry, required this.description});

  final LedgerEntry entry;
  final String description;

  @override
  State<_VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends State<_VoidDialog> {
  final TextEditingController _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Void entry #${widget.entry.seq}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(widget.description),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            autofocus: true,
            maxLength: maxNoteLength,
            decoration: const InputDecoration(
              labelText: 'Reason',
              counterText: '',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          const Text(
            'The entry stays in the ledger, marked voided, with your reason '
            'beside it. A void cannot itself be undone — record the entry again.',
            style: TextStyle(fontSize: 14),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: AppTheme.compact,
          onPressed: _reason.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_reason.text.trim()),
          child: const Text('Void entry'),
        ),
      ],
    );
  }
}

/// Compares a code somebody noted earlier with what the ledger holds now.
class _CheckDialog extends StatefulWidget {
  const _CheckDialog({required this.ledger});

  final Ledger ledger;

  @override
  State<_CheckDialog> createState() => _CheckDialogState();
}

class _CheckDialogState extends State<_CheckDialog> {
  final TextEditingController _seq = TextEditingController();
  final TextEditingController _code = TextEditingController();

  @override
  void dispose() {
    _seq.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final seq = int.tryParse(_seq.text.trim());
    final typed = _code.text.replaceAll(RegExp('[^0-9a-fA-F]'), '');
    final ready = seq != null && typed.length == 8;
    final exists = seq != null && widget.ledger.codeAt(seq) != null;
    final match = ready && widget.ledger.matchesCode(seq, _code.text);

    return AlertDialog(
      title: const Text('Check a code'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'From an older statement or roll call, enter the entry number and '
            'the code printed beside it.',
            style: TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _seq,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Entry number'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Code',
              hintText: 'A1B2-C3D4',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (ready)
            Text(
              match
                  ? 'MATCH — entries #1 to #$seq are exactly as they were.'
                  : exists
                  ? 'NO MATCH — entry #$seq or one before it is not what that '
                        'copy showed.'
                  : 'NO MATCH — this ledger has no entry #$seq.',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: match ? AppTheme.paid(scheme) : AppTheme.owed(scheme),
              ),
            ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
