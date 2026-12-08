import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/domain/circle.dart';
import 'package:paluwagan/domain/dates.dart';
import 'package:paluwagan/domain/reminder.dart';

final DateTime at = DateTime.utc(2027, 1, 4, 2);

Circle fresh() => Circle.create(
  'c1',
  CircleSetup(
    name: 'Office Barkada',
    contribution: 100000,
    frequency: Frequency.weekly,
    start: DateTime.utc(2027, 1, 8),
    memberNames: const <String>['Ana', 'Ben', 'Carlo'],
  ),
  at,
);

Circle pay(Circle c, String member, [int amount = 100000]) =>
    c.recordContribution(
      cycle: 1,
      memberId: member,
      amount: amount,
      method: 'gcash',
      at: at,
    );

void main() {
  const maria = Organiser(name: 'Maria', gcash: '09171234567');
  final before = DateTime.utc(2027, 1, 6);
  final after = DateTime.utc(2027, 1, 9);

  String? remind(
    Circle c,
    String member, {
    Organiser organiser = maria,
    DateTime? today,
  }) => collectReminder(
    circle: c.state,
    cycle: 1,
    memberId: member,
    organiser: organiser,
    today: today ?? before,
  );

  group('Philippine mobile numbers', () {
    test('the usual spellings all normalise to 09XXXXXXXXX', () {
      for (final ok in <String>[
        '09171234567',
        '0917 123 4567',
        '0917-123-4567',
        '+63 917 123 4567',
        '639171234567',
        '9171234567',
        '(0917) 123.4567',
      ]) {
        expect(normalizePhMobile(ok), '09171234567', reason: ok);
      }
    });

    test('anything else is refused', () {
      for (final bad in <String>[
        '',
        '0917123456',
        '091712345678',
        '08171234567',
        '+1 917 123 4567',
        '0917 abc 4567',
        '02 8123 4567',
      ]) {
        expect(normalizePhMobile(bad), isNull, reason: bad);
      }
    });

    test('formatPhMobile spaces the number for reading aloud', () {
      expect(formatPhMobile('09171234567'), '0917 123 4567');
    });
  });

  group('collect reminder', () {
    test(
      'Tagalog names the member, amount, due date, GCash number and who receives',
      () {
        expect(
          remind(fresh(), 'm2'),
          'Hi Ben! Paalala po sa paluwagan natin na "Office Barkada": hulog #1 na ₱1,000, '
          'due sa Jan 8, 2027. Babayaran: ₱1,000. '
          'Paki-send po sa GCash 0917 123 4567 (Maria), tapos i-reply ang reference number. '
          'Si Ana ang sasahod ngayong hulugan. Salamat po!',
        );
      },
    );

    test('English says the same', () {
      expect(
        remind(
          fresh(),
          'm2',
          organiser: const Organiser(
            name: 'Maria',
            gcash: '09171234567',
            language: ReminderLanguage.english,
          ),
        ),
        'Hi Ben! Reminder for our paluwagan "Office Barkada": contribution #1 of ₱1,000 '
        'is due on Jan 8, 2027. Amount to pay: ₱1,000. '
        'Please send it by GCash to 0917 123 4567 (Maria) and reply with the reference number. '
        'This round\'s payout goes to Ana. Thank you!',
      );
    });

    test('a member who has paid in full is never asked for money', () {
      expect(remind(pay(fresh(), 'm2'), 'm2'), isNull);
    });

    test('a part payment is asked only for the balance', () {
      final text = remind(pay(fresh(), 'm2', 40000), 'm2')!;
      expect(text, contains('Kulang pa po: ₱600.'));
      expect(text, isNot(contains('Babayaran')));
    });

    test('an overdue reminder says so', () {
      expect(
        remind(fresh(), 'm2', today: after),
        contains('lampas na po sa due date na Jan 8, 2027'),
      );
      expect(
        remind(fresh(), 'm2', today: DateTime.utc(2027, 1, 8)),
        contains('due sa Jan 8, 2027'),
      );
      expect(
        remind(
          fresh(),
          'm2',
          today: after,
          organiser: const Organiser(language: ReminderLanguage.english),
        ),
        contains('was due on Jan 8, 2027'),
      );
    });

    test('the member whose turn it is is told they receive the pot', () {
      expect(
        remind(fresh(), 'm1'),
        contains('Ikaw po ang sasahod ngayong hulugan (₱3,000).'),
      );
    });

    test('with no GCash number the message never invents one', () {
      final byHand = remind(
        fresh(),
        'm2',
        organiser: const Organiser(name: 'Maria'),
      )!;
      expect(byHand, contains('Pakiabot po kay Maria.'));
      expect(byHand, isNot(contains('GCash')));
      final bare = remind(fresh(), 'm2', organiser: const Organiser())!;
      expect(bare, contains('Paki-send po ang hulog ninyo.'));
      expect(bare, isNot(contains('GCash')));
      expect(bare, isNot(contains('()')));
    });
  });

  group('roll call', () {
    test('lists who has paid, who has not, and the ledger code', () {
      final c = pay(pay(fresh(), 'm1'), 'm2', 40000);
      final text = cycleRollCall(
        circle: c,
        cycle: 1,
        language: ReminderLanguage.tagalog,
      );
      expect(text.split('\n'), <String>[
        'Office Barkada — hulog #1 (due Jan 8, 2027)',
        'Sasahod: Ana · ₱3,000',
        'Bayad na (1/3): Ana',
        'Hindi pa kumpleto: Ben ₱600, Carlo ₱1,000',
        'Nakolekta: ₱1,400 / ₱3,000',
        'Ledger #3 · code ${c.ledger.codeAt(3)}',
      ]);
    });

    test('a cycle that is fully paid and released says so, in English too', () {
      var c = fresh();
      for (final m in <String>['m1', 'm2', 'm3']) {
        c = pay(c, m);
      }
      c = c.releasePayout(1, at);
      final text = cycleRollCall(
        circle: c,
        cycle: 1,
        language: ReminderLanguage.english,
      );
      expect(text, contains('Payout to: Ana · ₱3,000 · released'));
      expect(text, contains('Paid (3/3): Ana, Ben, Carlo'));
      expect(text, contains('Still to pay: —'));
    });
  });

  test(
    'organiser settings round-trip and bad stored values fall back safely',
    () {
      const o = Organiser(
        name: 'Maria',
        gcash: '09171234567',
        language: ReminderLanguage.english,
      );
      final back = Organiser.fromJson(o.toJson());
      expect(back.name, 'Maria');
      expect(back.gcash, '09171234567');
      expect(back.language, ReminderLanguage.english);

      final odd = Organiser.fromJson(<String, Object?>{
        'name': 7,
        'gcash': '12345',
        'language': 'xx',
      });
      expect(odd.name, '');
      expect(odd.gcash, '');
      expect(odd.language, ReminderLanguage.tagalog);
      expect(Organiser.fromJson(null).name, '');
    },
  );
}
