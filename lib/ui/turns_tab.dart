import 'package:flutter/material.dart';

import '../domain/circle.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'circle_screen.dart';
import 'theme.dart';

/// The payout order from first to last, and where each member stands.
class TurnsTab extends StatelessWidget {
  const TurnsTab({required this.circle, super.key});

  final Circle circle;

  Future<void> _swap(BuildContext context, int cycle) async {
    final s = circle.state;
    final others = <int>[
      for (var c = 1; c <= s.cycles; c++)
        if (c != cycle && s.payoutOf(c) == null) c,
    ];
    final other = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(
          'Swap ${s.recipient(cycle).name}\'s turn (cycle $cycle) with…',
        ),
        children: <Widget>[
          if (others.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text('Every other turn has already been paid out.'),
            ),
          for (final c in others)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(c),
              child: Text(
                'Cycle $c · ${s.recipient(c).name} · ${formatDate(s.due(c))}',
                style: const TextStyle(fontSize: 17),
              ),
            ),
        ],
      ),
    );
    if (other == null || !context.mounted) return;
    await postEntry(
      context,
      circle.id,
      (c, at) => c.swapTurns(cycle, other, at),
    );
  }

  Future<void> _rename(BuildContext context, Member member) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(member: member),
    );
    if (name == null || !context.mounted) return;
    await postEntry(
      context,
      circle.id,
      (c, at) => c.renameMember(member.id, name, at),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = circle.state;
    final today = dateOnly(BookScope.of(context).now);
    final locked = circle.brokenAt != null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: <Widget>[
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Held by organiser: ${formatPeso(s.cashInHand)}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Collected ${formatPeso(s.totalCollected)} · released '
                  '${formatPeso(s.totalPaidOut)}'
                  '${s.cashInHand < 0 ? ' · the organiser has advanced the difference' : ''}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (var cycle = 1; cycle <= s.cycles; cycle++)
          _TurnRow(
            circle: circle,
            cycle: cycle,
            today: today,
            onSwap: locked || s.payoutOf(cycle) != null
                ? null
                : () => _swap(context, cycle),
            onRename: locked
                ? null
                : () => _rename(context, s.recipient(cycle)),
          ),
        const SizedBox(height: 10),
        Text(
          'Everyone pays the hulog every cycle, including the member who '
          'receives. A swap or a name change is written to the ledger.',
          style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _TurnRow extends StatelessWidget {
  const _TurnRow({
    required this.circle,
    required this.cycle,
    required this.today,
    required this.onSwap,
    required this.onRename,
  });

  final Circle circle;
  final int cycle;
  final DateTime today;
  final VoidCallback? onSwap;
  final VoidCallback? onRename;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = circle.state;
    final member = s.recipient(cycle);
    final released = s.payoutOf(cycle) != null;
    final late = s.arrears(member.id, today);

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: released ? AppTheme.paid(scheme) : null,
        foregroundColor: released ? scheme.surface : null,
        child: Text('$cycle'),
      ),
      title: Text(member.name),
      subtitle: Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(
              text:
                  '${formatDate(s.due(cycle))} · ${released ? 'received ${formatPeso(s.pot)}' : 'receives ${formatPeso(s.pot)}'}'
                  '\nPaid in ${formatPeso(s.totalPaidBy(member.id))}',
            ),
            if (late > 0)
              TextSpan(
                text: ' · overdue ${formatPeso(late)}',
                style: TextStyle(color: AppTheme.owed(scheme)),
              ),
          ],
        ),
      ),
      isThreeLine: true,
      trailing: PopupMenuButton<VoidCallback>(
        tooltip: 'Options for ${member.name}',
        onSelected: (action) => action(),
        itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
          PopupMenuItem<VoidCallback>(
            value: onSwap,
            enabled: onSwap != null,
            child: const Text('Swap this turn…'),
          ),
          PopupMenuItem<VoidCallback>(
            value: onRename,
            enabled: onRename != null,
            child: const Text('Change name…'),
          ),
        ],
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.member});

  final Member member;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.member.name,
  );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = _name.text.trim();
    return AlertDialog(
      title: Text('Change "${widget.member.name}"'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: maxNameLength,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'New name',
              counterText: '',
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 10),
          const Text(
            'Use this to fix a spelling, or when someone takes over this '
            'member\'s slot. The ledger keeps both names.',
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
          onPressed: name.isEmpty || name == widget.member.name
              ? null
              : () => Navigator.of(context).pop(name),
          child: const Text('Save name'),
        ),
      ],
    );
  }
}
