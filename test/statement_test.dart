import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/domain/circle.dart';
import 'package:paluwagan/domain/dates.dart';
import 'package:paluwagan/domain/statement.dart';

final DateTime at = DateTime.utc(2027, 1, 8, 6, 5);

/// Three members, ₱500 a week. Ana pays by GCash with a reference, Ben pays
/// cash, Ben's line is voided, the pot goes out short, turns 2 and 3 swap,
/// Carlo is renamed.
Circle busy() {
  var c = Circle.create(
    'c1',
    CircleSetup(
      name: 'Tindahan Circle',
      contribution: 50000,
      frequency: Frequency.weekly,
      start: DateTime.utc(2027, 1, 8),
      memberNames: const <String>['Ana', 'Ben', 'Carlo'],
    ),
    at,
  );
  c = c.recordContribution(
    cycle: 1,
    memberId: 'm1',
    amount: 50000,
    method: 'gcash',
    reference: '9001',
    at: at,
  );
  c = c.recordContribution(
    cycle: 1,
    memberId: 'm2',
    amount: 50000,
    method: 'cash',
    at: at,
  );
  c = c.voidEntry(3, 'Ben paid cycle 2, not 1', at);
  c = c.releasePayout(1, at);
  c = c.swapTurns(2, 3, at);
  return c.renameMember('m3', 'Carlos', at);
}

void main() {
  test('formatStamp shows Philippine time whatever the phone is set to', () {
    expect(formatStamp('2027-01-08T06:05:00.000Z'), 'Jan 8, 2027 2:05 PM');
    expect(formatStamp('2027-01-08T16:00:00.000Z'), 'Jan 9, 2027 12:00 AM');
    expect(formatStamp('2027-01-08T04:30:00.000Z'), 'Jan 8, 2027 12:30 PM');
    expect(formatStamp('2026-12-31T17:59:00.000Z'), 'Jan 1, 2027 1:59 AM');
    expect(formatStamp('not a time'), 'not a time');
  });

  test('every kind of entry reads as one plain sentence', () {
    final c = busy();
    expect(
      <String>[for (final e in c.ledger.entries) describeEntry(e, c.state)],
      <String>[
        'Circle "Tindahan Circle" started: ₱500 every week, first collection Jan 8, 2027. '
            'Payout order: Ana, Ben, Carlo.',
        'Ana paid ₱500 for cycle 1 by GCash (ref 9001).',
        'Ben paid ₱500 for cycle 1 by cash.',
        'Entry #3 voided. Reason: Ben paid cycle 2, not 1',
        'Pot of cycle 1, ₱1,500, released to Ana with ₱1,000 still uncollected '
            '(advanced by the organiser).',
        'Turns swapped: cycle 2 and cycle 3.',
        'Member "Carlo" is now "Carlos".',
      ],
    );
    expect(voidedSeqs(c.state), <int>{3});
  });

  test(
    'the statement lists turns, members, every entry with its code, and the head',
    () {
      final c = busy();
      final text = ledgerStatement(c, DateTime.utc(2027, 1, 16));
      final lines = text.split('\n');

      expect(lines[0], 'PALUWAGAN LEDGER — Tindahan Circle');
      expect(lines[1], '3 members · ₱500 every week · pot ₱1,500');
      expect(lines[2], 'As of Jan 16, 2027');
      expect(text, contains('1. Jan 8, 2027 — Ana — released'));
      expect(
        text,
        contains('2. Jan 15, 2027 — Carlos — collected ₱0 of ₱1,500'),
      );
      expect(text, contains('3. Jan 22, 2027 — Ben — collected ₱0 of ₱1,500'));
      // Two cycles are due by Jan 16: Ana paid one, the others none.
      expect(text, contains('Ana: ₱500 · overdue ₱500'));
      expect(text, contains('Ben: ₱0 · overdue ₱1,000'));
      expect(
        text,
        contains(
          'Collected ₱500 · released ₱1,500 · held by organiser -₱1,000',
        ),
      );
      expect(
        text,
        contains(
          '#3 [${c.ledger.codeAt(3)}] Jan 8, 2027 2:05 PM — (VOIDED) Ben paid ₱500',
        ),
      );
      for (var seq = 1; seq <= 7; seq++) {
        expect(text, contains('#$seq [${c.ledger.codeAt(seq)}]'));
      }
      expect(text, contains('Ledger code at entry #7: ${c.ledger.codeAt(7)}'));
      expect(text, isNot(contains('WARNING')));
    },
  );

  test('a ledger that fails its check says so on the statement', () {
    final json = busy().toJson();
    final entries = (json['entries']! as List).cast<Map<String, Object?>>();
    entries[1] = <String, Object?>{
      ...entries[1],
      'at': '2027-01-01T00:00:00.000Z',
    };
    final text = ledgerStatement(
      Circle.fromJson(json),
      DateTime.utc(2027, 1, 16),
    );
    expect(
      text,
      contains('WARNING: this ledger FAILED its check at entry #2.'),
    );
  });

  test('the CSV has one row per entry with pesos, names and full hashes', () {
    final c = busy();
    final rows = ledgerCsv(c).split('\r\n');
    expect(rows, hasLength(8));
    expect(
      rows[0],
      'entry,time_utc,type,cycle,member,amount_php,method,reference,voided,description,hash',
    );
    expect(
      rows[2],
      startsWith(
        '2,2027-01-08T06:05:00.000Z,contribution_paid,1,Ana,500.00,gcash,9001,,',
      ),
    );
    expect(rows[3], contains(',Ben,500.00,cash,,yes,'));
    expect(rows[5], contains('payout_released,1,Ana,1500.00,'));
    expect(rows[7], endsWith(c.ledger.head));
    // The description holds commas and quotes, so it is quoted and escaped.
    expect(rows[1], contains('"Circle ""Tindahan Circle"" started:'));
  });

  test('a CSV cell that looks like a formula is defused', () {
    final c =
        Circle.create(
          'c',
          CircleSetup(
            name: 'X',
            contribution: 100,
            frequency: Frequency.monthly,
            start: DateTime.utc(2027, 1, 8),
            memberNames: const <String>['=HYPERLINK("http://x")', 'Ben'],
          ),
          at,
        ).recordContribution(
          cycle: 1,
          memberId: 'm1',
          amount: 100,
          method: 'cash',
          reference: '@ref',
          at: at,
        );
    final row = ledgerCsv(c).split('\r\n')[2];
    expect(row, contains('"\'=HYPERLINK(""http://x"")"'));
    expect(row, contains(",'@ref,"));
  });
}
