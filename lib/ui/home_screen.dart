import 'package:flutter/material.dart';

import '../domain/circle.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'circle_screen.dart';
import 'new_circle_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';

/// The list of circles this phone keeps, and the way into each.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = BookScope.of(context);
    final book = store.book;
    final scheme = Theme.of(context).colorScheme;

    final warnings = <String>[
      if (!store.isPersistent)
        'This phone would not give the app storage. Nothing you enter will be kept.',
      ?store.saveError,
      if (store.storedBookSetAside)
        'The stored book could not be read. It has been set aside untouched and a new book started.',
      if (book.unreadable.isNotEmpty)
        '${book.unreadable.length} stored circle(s) could not be read and are hidden. They are kept untouched.',
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Paluwagan'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            for (final w in warnings)
              Container(
                width: double.infinity,
                color: scheme.errorContainer,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Text(
                  w,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            Expanded(
              child: book.circles.isEmpty
                  ? const _EmptyState()
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      itemCount: book.circles.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (_, i) => _CircleCard(
                        circle: book.circles[i],
                        today: dateOnly(store.now),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('New circle'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const NewCircleScreen(),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                'Everything stays on this phone. No account, no server.',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.groups_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 14),
            Text('No circles yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Start a circle with the hulog, the schedule and the payout '
              'order. Then tick off who has paid each cycle.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleCard extends StatelessWidget {
  const _CircleCard({required this.circle, required this.today});

  final Circle circle;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = circle.state;
    final cycle = s.currentCycle;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CircleScreen(circleId: circle.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(s.name, style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                '${s.members.length} members · ${formatPeso(s.contribution)} '
                '${s.frequency.label.toLowerCase()}',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              if (circle.brokenAt != null)
                Text(
                  'Ledger check FAILED at entry #${circle.brokenAt}',
                  style: TextStyle(
                    color: AppTheme.owed(scheme),
                    fontWeight: FontWeight.w700,
                  ),
                )
              else if (cycle == null)
                Text(
                  'Complete — everyone has received',
                  style: TextStyle(
                    color: AppTheme.paid(scheme),
                    fontWeight: FontWeight.w700,
                  ),
                )
              else ...<Widget>[
                Text(
                  'Cycle $cycle of ${s.cycles} · due ${formatDate(s.due(cycle))}'
                  '${s.due(cycle).isBefore(today) ? ' (overdue)' : ''}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  '${s.recipient(cycle).name} receives ${formatPeso(s.pot)}',
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: s.collected(cycle) / s.pot,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 6),
                Text(
                  '${formatPeso(s.collected(cycle))} of ${formatPeso(s.pot)} collected',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
