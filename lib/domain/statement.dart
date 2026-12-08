/// The ledger in words: one sentence per entry, the full statement a circle
/// shares, and a CSV for a spreadsheet.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'circle.dart';
import 'dates.dart';
import 'ledger.dart';
import 'money.dart';

/// An entry's timestamp in Philippine time (UTC+8, no daylight saving), e.g.
/// `Dec 15, 2026 2:05 PM`. Fixed to PHT so every member's copy of a statement
/// reads the same whatever their phone is set to.
String formatStamp(String isoUtc) {
  final parsed = DateTime.tryParse(isoUtc);
  if (parsed == null) return isoUtc;
  final t = parsed.toUtc().add(const Duration(hours: 8));
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  return '${formatDate(t)} $hour:$minute ${t.hour < 12 ? 'AM' : 'PM'}';
}

String _methodLabel(Object? method) => switch (method) {
  'gcash' => 'GCash',
  'cash' => 'cash',
  _ => 'other',
};

/// One plain sentence saying what [entry] did, using the members' current
/// names from [state].
String describeEntry(LedgerEntry entry, CircleState state) {
  final d = entry.data;
  String who(Object? id) => state.member(id as String).name;
  switch (entry.type) {
    case EntryType.circleCreated:
      final names = (d['members'] as List).join(', ');
      return 'Circle "${d['name']}" started: ${formatPeso(d['contribution'] as int)} '
          '${Frequency.fromCode(d['frequency'])!.label.toLowerCase()}, first '
          'collection ${formatDate(parseIsoDate(d['start'])!)}. Payout order: $names.';
    case EntryType.contributionPaid:
      final ref = d['ref'];
      return '${who(d['member'])} paid ${formatPeso(d['amount'] as int)} for cycle '
          '${d['cycle']} by ${_methodLabel(d['method'])}'
          '${ref == null ? '' : ' (ref $ref)'}.';
    case EntryType.payoutReleased:
      final short = d['short'] as int;
      return 'Pot of cycle ${d['cycle']}, ${formatPeso(d['amount'] as int)}, '
          'released to ${who(d['member'])}'
          '${short == 0 ? '' : ' with ${formatPeso(short)} still uncollected (advanced by the organiser)'}.';
    case EntryType.entryVoided:
      return 'Entry #${d['entry']} voided. Reason: ${d['reason']}';
    case EntryType.turnsSwapped:
      return 'Turns swapped: cycle ${d['a']} and cycle ${d['b']}.';
    case EntryType.memberRenamed:
      return 'Member "${d['was']}" is now "${d['name']}".';
  }
}

/// The entry numbers that a later entry has voided.
Set<int> voidedSeqs(CircleState state) => <int>{
  for (final c in state.contributions)
    if (c.voided) c.seq,
  for (final p in state.payouts)
    if (p.voided) p.seq,
};

/// The whole circle as text for the group chat: the turns, where each member
/// stands, every ledger entry with its code, and how to check a copy.
String ledgerStatement(Circle circle, DateTime today) {
  final s = circle.state;
  final voided = voidedSeqs(s);
  final out = StringBuffer()
    ..writeln('PALUWAGAN LEDGER — ${s.name}')
    ..writeln(
      '${s.members.length} members · ${formatPeso(s.contribution)} '
      '${s.frequency.label.toLowerCase()} · pot ${formatPeso(s.pot)}',
    )
    ..writeln('As of ${formatDate(dateOnly(today))}')
    ..writeln()
    ..writeln('TURNS');
  for (var cycle = 1; cycle <= s.cycles; cycle++) {
    final payout = s.payoutOf(cycle);
    final status = payout != null
        ? 'released'
        : 'collected ${formatPeso(s.collected(cycle))} of ${formatPeso(s.pot)}';
    out.writeln(
      '$cycle. ${formatDate(s.due(cycle))} — ${s.recipient(cycle).name} — $status',
    );
  }
  out
    ..writeln()
    ..writeln('MEMBERS (paid in so far · overdue)');
  for (final m in s.members) {
    final late = s.arrears(m.id, today);
    out.writeln(
      '${m.name}: ${formatPeso(s.totalPaidBy(m.id))}'
      '${late > 0 ? ' · overdue ${formatPeso(late)}' : ''}',
    );
  }
  out
    ..writeln()
    ..writeln(
      'Collected ${formatPeso(s.totalCollected)} · released '
      '${formatPeso(s.totalPaidOut)} · held by organiser '
      '${formatPeso(s.cashInHand)}',
    )
    ..writeln()
    ..writeln('ENTRIES (Philippine time)');
  for (final e in circle.ledger.entries) {
    out.writeln(
      '#${e.seq} [${shortCode(e.hash)}] ${formatStamp(e.at)} — '
      '${voided.contains(e.seq) ? '(VOIDED) ' : ''}${describeEntry(e, s)}',
    );
  }
  out
    ..writeln()
    ..writeln(
      circle.brokenAt == null
          ? 'Ledger code at entry #${circle.ledger.entries.length}: '
                '${shortCode(circle.ledger.head)}'
          : 'WARNING: this ledger FAILED its check at entry #${circle.brokenAt}.',
    )
    ..write(
      'Each code depends on every entry before it. Keep this message: in any '
      'later copy, entry #${circle.ledger.entries.length} must still show the '
      'same code. If it does not, an earlier entry was changed.',
    );
  return out.toString();
}

String _csvCell(Object? value) {
  var text = '$value';
  // A cell starting with = + - @ would run as a formula in a spreadsheet.
  if (text.isNotEmpty && '=+-@\t\r'.contains(text[0])) text = "'$text";
  return text.contains(RegExp('[",\n\r]'))
      ? '"${text.replaceAll('"', '""')}"'
      : text;
}

/// Every entry as CSV, one row each, amounts in pesos with two decimals.
String ledgerCsv(Circle circle) {
  final s = circle.state;
  final voided = voidedSeqs(s);
  String pesos(Object? centavos) => centavos is int
      ? '${centavos ~/ 100}.${(centavos % 100).toString().padLeft(2, '0')}'
      : '';
  final rows = <List<Object?>>[
    <Object?>[
      'entry',
      'time_utc',
      'type',
      'cycle',
      'member',
      'amount_php',
      'method',
      'reference',
      'voided',
      'description',
      'hash',
    ],
    for (final e in circle.ledger.entries)
      <Object?>[
        e.seq,
        e.at,
        e.type.code,
        e.data['cycle'] ?? '',
        e.data['member'] is String && e.type != EntryType.circleCreated
            ? s.member(e.data['member'] as String).name
            : '',
        pesos(e.data['amount']),
        e.data['method'] ?? '',
        e.data['ref'] ?? '',
        voided.contains(e.seq) ? 'yes' : '',
        describeEntry(e, s),
        e.hash,
      ],
  ];
  return rows.map((r) => r.map(_csvCell).join(',')).join('\r\n');
}
