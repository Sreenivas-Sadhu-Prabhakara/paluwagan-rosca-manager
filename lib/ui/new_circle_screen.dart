import 'dart:math';

import 'package:flutter/material.dart';

import '../domain/circle.dart';
import '../domain/dates.dart';
import '../domain/money.dart';
import 'app_scope.dart';
import 'circle_screen.dart';

/// Sets up a circle: the hulog, the schedule, and who receives in what order.
class NewCircleScreen extends StatefulWidget {
  const NewCircleScreen({super.key});

  @override
  State<NewCircleScreen> createState() => _NewCircleScreenState();
}

class _NewCircleScreenState extends State<NewCircleScreen> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _member = TextEditingController();
  final List<String> _members = <String>[];
  Frequency _frequency = Frequency.kinsenas;
  DateTime? _start;
  String? _memberError;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _member.dispose();
    super.dispose();
  }

  DateTime _startOr(DateTime today) => _start ?? today;

  void _addMember() {
    final name = _member.text.trim();
    if (name.isEmpty) return;
    final clash = _members.any((m) => m.toLowerCase() == name.toLowerCase());
    setState(() {
      if (clash) {
        _memberError =
            '"$name" is already listed. For a second hand, add "$name (2)".';
      } else if (name.length > maxNameLength) {
        _memberError = 'At most $maxNameLength characters.';
      } else if (_members.length >= maxMembers) {
        _memberError = 'A circle can have at most $maxMembers members.';
      } else {
        _memberError = null;
        _members.add(name);
        _member.clear();
      }
    });
  }

  Future<void> _pickDate(DateTime today) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _startOr(today),
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 5),
      helpText: 'First collection on or after',
    );
    if (picked != null) setState(() => _start = dateOnly(picked));
  }

  Future<void> _create(CircleSetup setup) async {
    final navigator = Navigator.of(context);
    final id = await BookScope.read(context).createCircle(setup);
    if (id == null || !mounted) return;
    navigator.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => CircleScreen(circleId: id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final today = dateOnly(BookScope.of(context).now);
    final start = _startOr(today);
    final amount = parsePeso(_amount.text);

    final setup = CircleSetup(
      name: _name.text,
      contribution: amount ?? 0,
      frequency: _frequency,
      start: start,
      memberNames: _members,
    );
    final problem = _amount.text.trim().isNotEmpty && amount == null
        ? 'Enter the contribution as pesos, for example 500 or 1,000.'
        : setup.problem;

    return Scaffold(
      appBar: AppBar(title: const Text('New circle')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: <Widget>[
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              maxLength: maxCircleNameLength,
              decoration: const InputDecoration(
                labelText: 'Circle name',
                counterText: '',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Hulog per member, each cycle',
                prefixText: '₱ ',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<Frequency>(
              initialValue: _frequency,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Collects'),
              items: <DropdownMenuItem<Frequency>>[
                for (final f in Frequency.values)
                  DropdownMenuItem<Frequency>(value: f, child: Text(f.label)),
              ],
              onChanged: (f) => setState(() => _frequency = f ?? _frequency),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: Text(
                'First collection: ${formatDate(dueDate(start, _frequency, 1))}',
              ),
              onPressed: () => _pickDate(today),
            ),
            const SizedBox(height: 22),
            Text(
              'Members, in payout order',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'The first name receives the first pot. Nicknames are enough — '
              'record only what the circle needs.',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _member,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: 'Member name',
                      errorText: _memberError,
                      errorMaxLines: 3,
                    ),
                    onSubmitted: (_) => _addMember(),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 96,
                  child: FilledButton.tonal(
                    onPressed: _addMember,
                    child: const Text('Add'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              onReorderItem: (from, to) => setState(() {
                _members.insert(to, _members.removeAt(from));
              }),
              children: <Widget>[
                for (var i = 0; i < _members.length; i++)
                  ListTile(
                    key: ValueKey<String>(_members[i]),
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(child: Text('${i + 1}')),
                    title: Text(_members[i]),
                    subtitle: Text(
                      'Receives ${formatDate(dueDate(start, _frequency, i + 1))}',
                    ),
                    trailing: Padding(
                      padding: const EdgeInsets.only(right: 28),
                      child: IconButton(
                        tooltip: 'Remove ${_members[i]}',
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() => _members.removeAt(i)),
                      ),
                    ),
                  ),
              ],
            ),
            if (_members.length > 1)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.casino_outlined),
                  label: const Text('Draw lots (bunutan)'),
                  // Random.secure: nobody, the organiser included, can predict the draw.
                  onPressed: () =>
                      setState(() => _members.shuffle(Random.secure())),
                ),
              ),
            const SizedBox(height: 16),
            if (amount != null && _members.length >= minMembers)
              Text(
                '${_members.length} members · pot ${formatPeso(amount * _members.length)} '
                'each cycle · last payout '
                '${formatDate(dueDate(start, _frequency, _members.length))}',
                style: theme.textTheme.titleMedium,
              ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  problem,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 14),
            FilledButton(
              onPressed: problem == null ? () => _create(setup) : null,
              child: const Text('Start circle'),
            ),
            const SizedBox(height: 10),
            Text(
              'Starting the circle writes entry #1 of its ledger. After that '
              'the hulog and schedule are fixed; two turns can still be '
              'swapped, and every swap is recorded.',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
