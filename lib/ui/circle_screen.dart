import 'package:flutter/material.dart';

import '../domain/circle.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import '../domain/reminder.dart';
import 'app_scope.dart';
import 'ledger_tab.dart';
import 'payment_sheet.dart';
import 'text_sheet.dart';
import 'theme.dart';
import 'turns_tab.dart';

/// Writes one entry to a circle's ledger and tells the organiser if the
/// circle's rules refused it. Returns true when the entry was written.
Future<bool> postEntry(
  BuildContext context,
  String circleId,
  Circle Function(Circle circle, DateTime at) write,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final error = await BookScope.read(context).post(circleId, write);
  if (error != null) {
    messenger?.showSnackBar(SnackBar(content: Text(error)));
  }
  return error == null;
}

/// One circle: collect this cycle, see the turns, read the ledger.
class CircleScreen extends StatelessWidget {
  const CircleScreen({required this.circleId, super.key});

  final String circleId;

  Future<void> _delete(BuildContext context, Circle circle) async {
    final navigator = Navigator.of(context);
    final store = BookScope.read(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete "${circle.state.name}"?'),
        content: const Text(
          'The circle and its whole ledger are removed from this phone. There '
          'is no other copy unless you shared a statement. This cannot be undone.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete circle'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    navigator.pop();
    await store.deleteCircle(circle.id);
  }

  @override
  Widget build(BuildContext context) {
    final circle = BookScope.of(context).book.circleById(circleId);
    if (circle == null) {
      // Deleted while this screen was closing.
      return const Scaffold(body: SizedBox.shrink());
    }
    final scheme = Theme.of(context).colorScheme;

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(circle.state.name),
          actions: <Widget>[
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (_) => _delete(context, circle),
              itemBuilder: (_) => const <PopupMenuEntry<String>>[
                PopupMenuItem<String>(
                  value: 'delete',
                  child: Text('Delete this circle…'),
                ),
              ],
            ),
          ],
          bottom: const TabBar(
            tabs: <Widget>[
              Tab(text: 'Collect'),
              Tab(text: 'Turns'),
              Tab(text: 'Ledger'),
            ],
          ),
        ),
        body: SafeArea(
          child: Column(
            children: <Widget>[
              if (circle.brokenAt != null)
                Container(
                  width: double.infinity,
                  color: scheme.errorContainer,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  child: Text(
                    'This ledger FAILED its check at entry #${circle.brokenAt}: it '
                    'was changed outside the app. It is shown as stored and '
                    'accepts no new entries.',
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              Expanded(
                child: TabBarView(
                  children: <Widget>[
                    CollectTab(circle: circle),
                    TurnsTab(circle: circle),
                    LedgerTab(circle: circle),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One cycle at a time: who receives, who has paid, who to remind.
class CollectTab extends StatefulWidget {
  const CollectTab({required this.circle, super.key});

  final Circle circle;

  @override
  State<CollectTab> createState() => _CollectTabState();
}

class _CollectTabState extends State<CollectTab> {
  /// The cycle the organiser paged to; null follows the current cycle.
  int? _chosen;

  Future<void> _release(int cycle) async {
    final s = widget.circle.state;
    final short = s.pot - s.collected(cycle);
    final late = <String>[
      for (final m in s.unpaidMembers(cycle))
        '${m.name} ${formatPeso(s.remaining(cycle, m.id))}',
    ];
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          'Release ${formatPeso(s.pot)} to ${s.recipient(cycle).name}?',
        ),
        content: Text(
          short == 0
              ? 'Everyone has paid cycle $cycle. This records that the pot was '
                    'handed over.'
              : '${formatPeso(short)} has not been collected yet '
                    '(${late.join(', ')}). Releasing now records that you '
                    'advanced that amount; they still owe it.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not yet'),
          ),
          FilledButton(
            style: AppTheme.compact,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Release pot'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final ok = await postEntry(
      context,
      widget.circle.id,
      (c, at) => c.releasePayout(cycle, at),
    );
    // Follow the circle on to its next cycle.
    if (ok && mounted) setState(() => _chosen = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final store = BookScope.of(context);
    final circle = widget.circle;
    final s = circle.state;
    final today = dateOnly(store.now);
    final cycle = _chosen ?? s.currentCycle ?? s.cycles;
    final payout = s.payoutOf(cycle);
    final recipient = s.recipient(cycle);
    final overdue = s.due(cycle).isBefore(today) && !s.isFullyCollected(cycle);
    final locked = circle.brokenAt != null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: <Widget>[
        Row(
          children: <Widget>[
            IconButton(
              tooltip: 'Previous cycle',
              icon: const Icon(Icons.chevron_left),
              onPressed: cycle > 1
                  ? () => setState(() => _chosen = cycle - 1)
                  : null,
            ),
            Expanded(
              child: Column(
                children: <Widget>[
                  Text(
                    'Cycle $cycle of ${s.cycles}',
                    style: theme.textTheme.titleLarge,
                  ),
                  Text(
                    'Due ${formatDate(s.due(cycle))}${overdue ? ' · overdue' : ''}',
                    style: TextStyle(
                      color: overdue
                          ? AppTheme.owed(scheme)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Next cycle',
              icon: const Icon(Icons.chevron_right),
              onPressed: cycle < s.cycles
                  ? () => setState(() => _chosen = cycle + 1)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '${recipient.name} receives ${formatPeso(s.pot)}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: s.collected(cycle) / s.pot,
                  minHeight: 10,
                  borderRadius: BorderRadius.circular(5),
                ),
                const SizedBox(height: 6),
                Text(
                  '${formatPeso(s.collected(cycle))} of ${formatPeso(s.pot)} collected',
                ),
                const SizedBox(height: 12),
                if (payout != null)
                  Text(
                    'Pot released to ${s.member(payout.memberId).name} · ledger #${payout.seq}'
                    '${payout.shortfall > 0 ? ' · ${formatPeso(payout.shortfall)} was advanced' : ''}',
                    style: TextStyle(
                      color: AppTheme.paid(scheme),
                      fontWeight: FontWeight.w700,
                    ),
                  )
                else
                  FilledButton.icon(
                    icon: const Icon(Icons.payments_outlined),
                    label: Text('Release pot to ${recipient.name}'),
                    onPressed: locked ? null : () => _release(cycle),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final m in s.members)
          _MemberRow(
            circle: circle,
            cycle: cycle,
            member: m,
            organiser: store.book.organiser,
            today: today,
            locked: locked,
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Roll call for the group chat'),
          onPressed: () => showTextSheet(
            context,
            title: 'Roll call · cycle $cycle',
            text: cycleRollCall(
              circle: circle,
              cycle: cycle,
              language: store.book.organiser.language,
            ),
          ),
        ),
        if (store.book.organiser.gcash.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              'Add your GCash number in Settings and reminders will tell '
              'members where to send the hulog.',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.circle,
    required this.cycle,
    required this.member,
    required this.organiser,
    required this.today,
    required this.locked,
  });

  final Circle circle;
  final int cycle;
  final Member member;
  final Organiser organiser;
  final DateTime today;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = circle.state;
    final left = s.remaining(cycle, member.id);
    final status = s.status(cycle, member.id);
    final label = switch (status) {
      PayStatus.paid => 'Paid',
      PayStatus.partial => '${formatPeso(left)} still to pay',
      PayStatus.unpaid => 'Not paid',
    };

    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        status == PayStatus.paid
            ? Icons.check_circle
            : Icons.radio_button_unchecked,
        color: status == PayStatus.paid
            ? AppTheme.paid(scheme)
            : scheme.outline,
        size: 30,
      ),
      title: Text(member.name),
      subtitle: Text(
        label,
        style: TextStyle(
          color: status == PayStatus.paid
              ? AppTheme.paid(scheme)
              : AppTheme.owed(scheme),
        ),
      ),
      trailing: status == PayStatus.paid
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  tooltip: 'Remind ${member.name}',
                  icon: const Icon(Icons.notifications_active_outlined),
                  onPressed: () => showTextSheet(
                    context,
                    title: 'Reminder for ${member.name}',
                    text: collectReminder(
                      circle: s,
                      cycle: cycle,
                      memberId: member.id,
                      organiser: organiser,
                      today: today,
                    )!,
                    note:
                        'This app will not send anything and does not connect to '
                        'GCash. Send the reminder yourself; when the money '
                        'arrives, mark it paid.',
                  ),
                ),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(104, 48),
                  ),
                  onPressed: locked
                      ? null
                      : () => showPaymentSheet(context, circle, cycle, member),
                  child: Text(
                    'Mark paid',
                    semanticsLabel: 'Mark ${member.name} paid',
                  ),
                ),
              ],
            ),
    );
  }
}
