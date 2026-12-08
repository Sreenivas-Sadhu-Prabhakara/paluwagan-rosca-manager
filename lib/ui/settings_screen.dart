import 'package:flutter/material.dart';

import '../domain/reminder.dart';
import 'app_scope.dart';

/// Who collects, where members send the hulog, and what the app keeps.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  TextEditingController? _name;
  TextEditingController? _gcash;
  String? _gcashError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final organiser = BookScope.read(context).book.organiser;
    _name ??= TextEditingController(text: organiser.name);
    _gcash ??= TextEditingController(
      text: organiser.gcash.isEmpty ? '' : formatPhMobile(organiser.gcash),
    );
  }

  @override
  void dispose() {
    _name?.dispose();
    _gcash?.dispose();
    super.dispose();
  }

  Future<void> _save({ReminderLanguage? language}) async {
    final store = BookScope.read(context);
    final typed = _gcash!.text.trim();
    final gcash = typed.isEmpty ? '' : normalizePhMobile(typed);
    setState(() {
      _gcashError = gcash == null
          ? 'Enter a Philippine mobile number, like 0917 123 4567.'
          : null;
    });
    await store.setOrganiser(
      Organiser(
        name: _name!.text.trim(),
        // A number that does not parse is not saved; the last good one stays.
        gcash: gcash ?? store.book.organiser.gcash,
        language: language ?? store.book.organiser.language,
      ),
    );
  }

  Future<void> _deleteEverything() async {
    final store = BookScope.read(context);
    final navigator = Navigator.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete all data on this phone?'),
        content: const Text(
          'Every circle, every ledger and your organiser details are removed. '
          'There is no other copy unless you shared a statement or exported a '
          'CSV. This cannot be undone.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep everything'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await store.deleteEverything();
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final organiser = BookScope.of(context).book.organiser;
    final small = TextStyle(
      fontSize: 14,
      height: 1.4,
      color: scheme.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: <Widget>[
            Text('Reminders', style: theme.textTheme.titleMedium),
            const SizedBox(height: 10),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              maxLength: 40,
              decoration: const InputDecoration(
                labelText: 'Your name, as members know you',
                counterText: '',
              ),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _gcash,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'GCash number members send to',
                errorText: _gcashError,
              ),
              onChanged: (_) => _save(),
            ),
            const SizedBox(height: 14),
            SegmentedButton<ReminderLanguage>(
              segments: <ButtonSegment<ReminderLanguage>>[
                for (final l in ReminderLanguage.values)
                  ButtonSegment<ReminderLanguage>(
                    value: l,
                    label: Text(l.label),
                  ),
              ],
              selected: <ReminderLanguage>{organiser.language},
              onSelectionChanged: (picked) => _save(language: picked.first),
            ),
            const SizedBox(height: 8),
            Text(
              'The number is only printed in the reminders you send. The app '
              'does not connect to GCash and cannot see or move money.',
              style: small,
            ),
            const SizedBox(height: 26),
            Text('What this app is', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              'A record book for a paluwagan among people who know each '
              'other. It is not a bank, an e-wallet, a lender or an '
              'investment, it holds no money, and it pays no interest. Money '
              'in a paluwagan is not a bank deposit and is not covered by '
              'PDIC deposit insurance. The ledger shows what was recorded; it '
              'cannot make anyone pay.',
              style: small,
            ),
            const SizedBox(height: 18),
            Text('Privacy', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              'Everything is kept in one file on this phone. No account, no '
              'server, no analytics, no network calls. The app stores member '
              'names, amounts and any reference you type — no phone numbers, '
              'IDs or addresses. The Data Privacy Act of 2012 (Republic Act '
              'No. 10173) is the Philippine law on personal information; '
              'whether and how it applies to your circle depends on your '
              'situation, and this app is not legal advice. Good practice '
              'either way: tell members what you record, share statements '
              'only with the circle, and keep nothing longer than the circle '
              'needs.',
              style: small,
            ),
            const SizedBox(height: 22),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              onPressed: _deleteEverything,
              child: const Text('Delete all data on this phone'),
            ),
          ],
        ),
      ),
    );
  }
}
