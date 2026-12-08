/// The wording of collection reminders.
///
/// The app writes the message; the organiser sends it from their own chat
/// app. Nothing here sends anything, and nothing here talks to GCash — the
/// member pays in their own GCash app and the organiser then marks it paid.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'circle.dart';
import 'dates.dart';
import 'ledger.dart';
import 'money.dart';

enum ReminderLanguage {
  tagalog('tl', 'Tagalog'),
  english('en', 'English');

  const ReminderLanguage(this.code, this.label);

  final String code;
  final String label;

  static ReminderLanguage fromCode(Object? code) {
    for (final l in ReminderLanguage.values) {
      if (l.code == code) return l;
    }
    return ReminderLanguage.tagalog;
  }
}

/// Who collects, and where members send the money.
class Organiser {
  const Organiser({
    this.name = '',
    this.gcash = '',
    this.language = ReminderLanguage.tagalog,
  });

  final String name;

  /// A Philippine mobile number as `09XXXXXXXXX`, or empty.
  final String gcash;
  final ReminderLanguage language;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'gcash': gcash,
    'language': language.code,
  };

  static Organiser fromJson(Object? json) {
    if (json is! Map) return const Organiser();
    final name = json['name'];
    final gcash = json['gcash'];
    return Organiser(
      name: name is String ? name : '',
      gcash: gcash is String ? (normalizePhMobile(gcash) ?? '') : '',
      language: ReminderLanguage.fromCode(json['language']),
    );
  }
}

/// Reads a Philippine mobile number in any of its usual spellings —
/// `0917 123 4567`, `+63 917 123 4567`, `639171234567`, `9171234567` — and
/// returns it as `09171234567`. Returns null if it is not one.
String? normalizePhMobile(String input) {
  var digits = input.replaceAll(RegExp(r'[\s\-().]'), '');
  if (digits.startsWith('+')) digits = digits.substring(1);
  if (!RegExp(r'^\d+$').hasMatch(digits)) return null;
  if (digits.length == 12 && digits.startsWith('639')) {
    digits = '0${digits.substring(2)}';
  } else if (digits.length == 10 && digits.startsWith('9')) {
    digits = '0$digits';
  }
  return digits.length == 11 && digits.startsWith('09') ? digits : null;
}

/// `09171234567` → `0917 123 4567`.
String formatPhMobile(String normalized) => normalized.length != 11
    ? normalized
    : '${normalized.substring(0, 4)} ${normalized.substring(4, 7)} '
          '${normalized.substring(7)}';

/// A message asking [memberId] for what they still owe on [cycle], or null
/// when they owe nothing for it — a paid-up member is never asked for money.
String? collectReminder({
  required CircleState circle,
  required int cycle,
  required String memberId,
  required Organiser organiser,
  required DateTime today,
}) {
  final owed = circle.remaining(cycle, memberId);
  if (owed <= 0) return null;

  final member = circle.member(memberId);
  final recipient = circle.recipient(cycle);
  final due = circle.due(cycle);
  final overdue = due.isBefore(dateOnly(today));
  final partial = owed < circle.contribution;
  final amount = formatPeso(owed);
  final hulog = formatPeso(circle.contribution);
  final date = formatDate(due);
  final who = organiser.name.trim();
  final gcash = organiser.gcash.isEmpty ? '' : formatPhMobile(organiser.gcash);
  final mine = recipient.id == memberId;

  switch (organiser.language) {
    case ReminderLanguage.english:
      final pay = gcash.isNotEmpty
          ? 'Please send it by GCash to $gcash${who.isEmpty ? '' : ' ($who)'} '
                'and reply with the reference number.'
          : who.isNotEmpty
          ? 'Please pay it to $who.'
          : 'Please send your contribution.';
      return <String>[
        'Hi ${member.name}! Reminder for our paluwagan "${circle.name}": '
            'contribution #$cycle of $hulog ${overdue ? 'was due on' : 'is due on'} $date.',
        partial ? 'Balance still to pay: $amount.' : 'Amount to pay: $amount.',
        pay,
        mine
            ? 'You receive this round\'s payout of ${formatPeso(circle.pot)}.'
            : 'This round\'s payout goes to ${recipient.name}.',
        'Thank you!',
      ].join(' ');
    case ReminderLanguage.tagalog:
      final pay = gcash.isNotEmpty
          ? 'Paki-send po sa GCash $gcash${who.isEmpty ? '' : ' ($who)'}, '
                'tapos i-reply ang reference number.'
          : who.isNotEmpty
          ? 'Pakiabot po kay $who.'
          : 'Paki-send po ang hulog ninyo.';
      return <String>[
        'Hi ${member.name}! Paalala po sa paluwagan natin na "${circle.name}": '
            'hulog #$cycle na $hulog, ${overdue ? 'lampas na po sa due date na' : 'due sa'} $date.',
        partial ? 'Kulang pa po: $amount.' : 'Babayaran: $amount.',
        pay,
        mine
            ? 'Ikaw po ang sasahod ngayong hulugan (${formatPeso(circle.pot)}).'
            : 'Si ${recipient.name} ang sasahod ngayong hulugan.',
        'Salamat po!',
      ].join(' ');
  }
}

/// A roll call for the group chat: who has paid [cycle], who has not, who
/// receives, and the ledger code members can compare later.
String cycleRollCall({
  required Circle circle,
  required int cycle,
  required ReminderLanguage language,
}) {
  final s = circle.state;
  final unpaid = s.unpaidMembers(cycle);
  final paidNames = <String>[
    for (final m in s.members)
      if (s.remaining(cycle, m.id) == 0) m.name,
  ];
  final owing = <String>[
    for (final m in unpaid) '${m.name} ${formatPeso(s.remaining(cycle, m.id))}',
  ];
  final tl = language == ReminderLanguage.tagalog;
  final released = s.payoutOf(cycle) != null;
  final seq = circle.ledger.entries.length;

  return <String>[
    '${s.name} — ${tl ? 'hulog' : 'contribution'} #$cycle '
        '(due ${formatDate(s.due(cycle))})',
    '${tl ? 'Sasahod' : 'Payout to'}: ${s.recipient(cycle).name} · '
        '${formatPeso(s.pot)}'
        '${released ? (tl ? ' · naibigay na' : ' · released') : ''}',
    '${tl ? 'Bayad na' : 'Paid'} (${paidNames.length}/${s.members.length}): '
        '${paidNames.isEmpty ? '—' : paidNames.join(', ')}',
    '${tl ? 'Hindi pa kumpleto' : 'Still to pay'}: '
        '${owing.isEmpty ? '—' : owing.join(', ')}',
    '${tl ? 'Nakolekta' : 'Collected'}: ${formatPeso(s.collected(cycle))} / '
        '${formatPeso(s.pot)}',
    'Ledger #$seq · code ${shortCode(circle.ledger.head)}',
  ].join('\n');
}
