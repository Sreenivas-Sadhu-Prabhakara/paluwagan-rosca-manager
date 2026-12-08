import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/domain/circle.dart';
import 'package:paluwagan/domain/dates.dart';
import 'package:paluwagan/domain/ledger.dart';

final DateTime at = DateTime.utc(2027, 1, 4, 2);

CircleSetup setup({
  String name = 'Office Barkada',
  int contribution = 100000,
  Frequency frequency = Frequency.weekly,
  List<String> members = const <String>['Ana', 'Ben', 'Carlo', 'Dina'],
}) => CircleSetup(
  name: name,
  contribution: contribution,
  frequency: frequency,
  start: DateTime.utc(2027, 1, 8),
  memberNames: members,
);

/// Four members, ₱1,000 a week from Jan 8, 2027. Pot ₱4,000.
Circle fresh() => Circle.create('c1', setup(), at);

Circle pay(Circle c, int cycle, String member, [int amount = 100000]) =>
    c.recordContribution(
      cycle: cycle,
      memberId: member,
      amount: amount,
      method: 'gcash',
      at: at,
    );

Circle payAll(Circle c, int cycle) {
  for (final m in c.state.members) {
    c = pay(c, cycle, m.id);
  }
  return c;
}

Matcher refuses(String fragment) => throwsA(
  isA<LedgerRuleError>().having(
    (e) => e.message,
    'message',
    contains(fragment),
  ),
);

void main() {
  group('starting a circle', () {
    test('members receive in the order listed, one cycle each', () {
      final s = fresh().state;
      expect(s.name, 'Office Barkada');
      expect(s.cycles, 4);
      expect(s.pot, 400000);
      expect(
        <String>[for (var c = 1; c <= 4; c++) s.recipient(c).name],
        <String>['Ana', 'Ben', 'Carlo', 'Dina'],
      );
      expect(s.turnOf('m3'), 3);
      expect(isoDate(s.due(1)), '2027-01-08');
      expect(isoDate(s.due(4)), '2027-01-29');
      expect(s.currentCycle, 1);
      expect(s.cashInHand, 0);
    });

    test('names are trimmed before they reach the ledger', () {
      final c = Circle.create(
        'c',
        setup(name: '  Team  ', members: <String>[' Ana ', 'Ben']),
        at,
      );
      expect(c.state.name, 'Team');
      expect(c.state.members.first.name, 'Ana');
    });

    test('a bad setup is refused with a reason', () {
      final cases = <CircleSetup, String>{
        setup(name: ' '): 'circle name',
        setup(name: 'x' * 61): 'too long',
        setup(contribution: 0): 'above zero',
        setup(contribution: 1000000001): 'cannot be more than',
        setup(members: <String>['Ana']): 'at least 2',
        setup(members: <String>[for (var i = 0; i < 51; i++) 'M$i']):
            'at most 50',
        setup(members: <String>['Ana', ' ']): 'needs a name',
        setup(members: <String>['Ana', 'ana ']): 'listed twice',
        setup(members: <String>['Ana', 'x' * 41]): 'too long',
      };
      cases.forEach((s, why) {
        expect(s.problem, contains(why));
        expect(() => Circle.create('c', s, at), refuses(why));
      });
      expect(setup().problem, isNull);
    });

    test(
      'a ledger cannot start a second circle or start with anything else',
      () {
        expect(
          () => fresh().append(EntryType.circleCreated, setup().toData(), at),
          refuses('already exists'),
        );
        final orphan = Ledger.empty.append(
          EntryType.turnsSwapped,
          <String, Object?>{'a': 1, 'b': 2},
          at,
        );
        expect(
          () => CircleState.fold(orphan.entries),
          refuses('does not start a circle'),
        );
        expect(
          () => CircleState.fold(const <LedgerEntry>[]),
          refuses('does not start a circle'),
        );
      },
    );
  });

  group('contributions', () {
    test('a full payment marks the member paid for that cycle only', () {
      final s = pay(fresh(), 1, 'm2').state;
      expect(s.status(1, 'm2'), PayStatus.paid);
      expect(s.status(2, 'm2'), PayStatus.unpaid);
      expect(s.status(1, 'm1'), PayStatus.unpaid);
      expect(s.collected(1), 100000);
      expect(s.unpaidMembers(1).map((m) => m.name), <String>[
        'Ana',
        'Carlo',
        'Dina',
      ]);
      expect(s.cashInHand, 100000);
    });

    test('part payments add up to the hulog and no further', () {
      var c = pay(fresh(), 1, 'm1', 40000);
      expect(c.state.status(1, 'm1'), PayStatus.partial);
      expect(c.state.remaining(1, 'm1'), 60000);
      expect(() => pay(c, 1, 'm1', 60001), refuses('only owes ₱600'));
      c = pay(c, 1, 'm1', 60000);
      expect(c.state.status(1, 'm1'), PayStatus.paid);
      expect(() => pay(c, 1, 'm1', 1), refuses('already paid cycle 1 in full'));
    });

    test('a member may pay a later cycle in advance', () {
      final s = pay(fresh(), 3, 'm1').state;
      expect(s.status(3, 'm1'), PayStatus.paid);
      expect(s.totalPaidBy('m1'), 100000);
    });

    test('bad contributions are refused and nothing is written', () {
      final c = fresh();
      Circle post(Map<String, Object?> d) =>
          c.append(EntryType.contributionPaid, d, at);
      const ok = <String, Object?>{
        'cycle': 1,
        'member': 'm1',
        'amount': 100000,
        'method': 'cash',
      };
      expect(
        () => post(<String, Object?>{...ok, 'cycle': 5}),
        refuses('no cycle 5'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'cycle': 0}),
        refuses('no cycle 0'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'member': 'm9'}),
        refuses('not in this circle'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'amount': 0}),
        refuses('above zero'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'amount': -100}),
        refuses('above zero'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'amount': '1000'}),
        refuses('above zero'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'method': 'cheque'}),
        refuses('how the contribution was paid'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'ref': 'x' * 201}),
        refuses('too long'),
      );
      expect(c.ledger.entries, hasLength(1));
      expect(post(ok).ledger.entries, hasLength(2));
    });

    test('the reference is kept and an empty one is left out of the entry', () {
      final c = fresh()
          .recordContribution(
            cycle: 1,
            memberId: 'm1',
            amount: 100000,
            method: 'gcash',
            reference: ' 1234567890123 ',
            at: at,
          )
          .recordContribution(
            cycle: 1,
            memberId: 'm2',
            amount: 100000,
            method: 'cash',
            reference: '  ',
            at: at,
          );
      expect(c.state.contributions[0].reference, '1234567890123');
      expect(c.ledger.entries[2].data.containsKey('ref'), isFalse);
    });
  });

  group('arrears', () {
    test('only cycles already due count as overdue', () {
      final c = pay(pay(fresh(), 1, 'm1'), 2, 'm1', 25000);
      final s = c.state;
      expect(
        s.arrears('m1', DateTime.utc(2027, 1, 7)),
        0,
        reason: 'nothing is due yet',
      );
      expect(
        s.arrears('m2', DateTime.utc(2027, 1, 8)),
        100000,
        reason: 'due today counts',
      );
      expect(s.arrears('m1', DateTime.utc(2027, 1, 8)), 0);
      expect(s.arrears('m1', DateTime.utc(2027, 1, 15)), 75000);
      expect(
        s.arrears('m2', DateTime.utc(2027, 3, 1)),
        400000,
        reason: 'all four cycles',
      );
    });
  });

  group('payouts', () {
    test(
      'a fully collected pot is released to the member whose turn it is',
      () {
        final c = payAll(fresh(), 1).releasePayout(1, at);
        final p = c.state.payoutOf(1)!;
        expect(p.memberId, 'm1');
        expect(p.amount, 400000);
        expect(p.shortfall, 0);
        expect(c.state.cashInHand, 0);
        expect(c.state.currentCycle, 2);
      },
    );

    test('releasing a short pot records what the organiser advanced', () {
      var c = pay(pay(fresh(), 1, 'm1'), 1, 'm2', 50000);
      c = c.releasePayout(1, at);
      expect(c.state.payoutOf(1)!.shortfall, 250000);
      expect(c.state.cashInHand, -250000);
      // The late members still owe it, and paying brings the organiser level.
      c = pay(pay(pay(c, 1, 'm2', 50000), 1, 'm3'), 1, 'm4');
      expect(c.state.cashInHand, 0);
      expect(
        c.state.payoutOf(1)!.shortfall,
        250000,
        reason: 'history is not rewritten',
      );
    });

    test('a pot is released once, in full, to the right member', () {
      final c = payAll(fresh(), 1);
      Circle post(Map<String, Object?> d) =>
          c.append(EntryType.payoutReleased, d, at);
      const ok = <String, Object?>{
        'cycle': 1,
        'member': 'm1',
        'amount': 400000,
        'short': 0,
      };
      expect(
        () => post(<String, Object?>{...ok, 'member': 'm2'}),
        refuses("Ana's turn, not Ben's"),
      );
      expect(
        () => post(<String, Object?>{...ok, 'amount': 300000}),
        refuses('whole pot, ₱4,000'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'short': 100000}),
        refuses('still uncollected'),
      );
      expect(
        () => post(<String, Object?>{...ok, 'cycle': 9}),
        refuses('no cycle 9'),
      );
      final released = post(ok);
      expect(
        () => released.releasePayout(1, at),
        refuses('already been released'),
      );
      expect(() => released.releasePayout(7, at), refuses('no cycle 7'));
    });

    test('the circle is complete when every member has received', () {
      var c = fresh();
      for (var cycle = 1; cycle <= 4; cycle++) {
        expect(c.state.isComplete, isFalse);
        c = payAll(c, cycle).releasePayout(cycle, at);
      }
      final s = c.state;
      expect(s.isComplete, isTrue);
      expect(s.currentCycle, isNull);
      expect(s.totalCollected, 1600000);
      expect(s.totalPaidOut, 1600000);
      expect(s.cashInHand, 0);
      // Zero-sum: everyone put in exactly what they took out.
      for (final m in s.members) {
        expect(s.totalPaidBy(m.id), s.pot);
      }
    });
  });

  group('corrections', () {
    test('voiding a contribution reopens what the member owes', () {
      var c = pay(fresh(), 1, 'm1');
      c = c.voidEntry(2, 'Wrong member — it was Ben', at);
      expect(c.state.status(1, 'm1'), PayStatus.unpaid);
      expect(c.state.collected(1), 0);
      expect(c.state.contributions.single.voided, isTrue);
      expect(
        c.ledger.entries,
        hasLength(3),
        reason: 'the mistake stays on the record',
      );
      expect(pay(c, 1, 'm1').state.status(1, 'm1'), PayStatus.paid);
    });

    test('voiding a payout lets the pot be released again', () {
      var c = payAll(fresh(), 1).releasePayout(1, at);
      c = c.voidEntry(6, 'Transfer bounced', at);
      expect(c.state.payoutOf(1), isNull);
      expect(c.state.currentCycle, 1);
      expect(c.state.cashInHand, 400000);
      expect(c.releasePayout(1, at).state.payoutOf(1)!.seq, 8);
    });

    test(
      'only standing contributions and payouts can be voided, with a reason',
      () {
        final c = pay(fresh(), 1, 'm1').swapTurns(3, 4, at);
        expect(() => c.voidEntry(1, 'x', at), refuses('cannot be voided'));
        expect(() => c.voidEntry(3, 'x', at), refuses('cannot be voided'));
        expect(() => c.voidEntry(4, 'x', at), refuses('no such earlier entry'));
        expect(() => c.voidEntry(0, 'x', at), refuses('no such earlier entry'));
        expect(() => c.voidEntry(2, '  ', at), refuses('reason'));
        final v = c.voidEntry(2, 'typo', at);
        expect(() => v.voidEntry(2, 'again', at), refuses('already voided'));
        expect(
          () => v.voidEntry(4, 'undo the void', at),
          refuses('cannot be voided'),
        );
      },
    );
  });

  group('turns', () {
    test('two members can swap turns before either pot is released', () {
      final c = fresh().swapTurns(1, 4, at);
      expect(c.state.recipient(1).name, 'Dina');
      expect(c.state.recipient(4).name, 'Ana');
      expect(c.state.turnOf('m1'), 4);
      expect(
        payAll(c, 1).releasePayout(1, at).state.payoutOf(1)!.memberId,
        'm4',
      );
    });

    test('a turn that has been paid out cannot move', () {
      final c = payAll(fresh(), 1).releasePayout(1, at);
      expect(() => c.swapTurns(1, 3, at), refuses('already been paid out'));
      expect(() => c.swapTurns(3, 1, at), refuses('already been paid out'));
      expect(() => c.swapTurns(2, 2, at), refuses('two different turns'));
      expect(() => c.swapTurns(2, 5, at), refuses('no cycle 5'));
      expect(c.swapTurns(2, 3, at).state.recipient(2).name, 'Carlo');
    });

    test('contributions stay with their cycle when turns move', () {
      final c = pay(fresh(), 2, 'm1').swapTurns(2, 3, at);
      expect(c.state.status(2, 'm1'), PayStatus.paid);
      expect(c.state.collected(2), 100000);
    });
  });

  group('renaming a member', () {
    test('the slot keeps its id, turn and payments', () {
      final c = pay(fresh(), 1, 'm2').renameMember('m2', ' Benjie ', at);
      expect(c.state.member('m2').name, 'Benjie');
      expect(c.state.turnOf('m2'), 2);
      expect(c.state.status(1, 'm2'), PayStatus.paid);
      expect(c.ledger.entries.last.data['was'], 'Ben');
    });

    test('bad renames are refused', () {
      final c = fresh();
      expect(() => c.renameMember('m2', 'ANA', at), refuses('already called'));
      expect(
        () => c.renameMember('m2', 'Ben', at),
        refuses('already the name'),
      );
      expect(() => c.renameMember('m2', '', at), refuses('needs a name'));
      expect(
        () => c.renameMember('m9', 'Zed', at),
        refuses('not in this circle'),
      );
      expect(c.renameMember('m2', 'BEN', at).state.member('m2').name, 'BEN');
      expect(
        () => c.append(EntryType.memberRenamed, <String, Object?>{
          'member': 'm2',
          'name': 'Bo',
          'was': 'Bob',
        }, at),
        refuses('old name'),
      );
    });
  });

  group('storage', () {
    Circle busy() => payAll(
      fresh(),
      1,
    ).releasePayout(1, at).swapTurns(2, 3, at).voidEntry(3, 'typo', at);

    test('a circle reads back with the same state and the same head', () {
      final c = busy();
      final back = Circle.fromJson(jsonDecode(jsonEncode(c.toJson())));
      expect(back.id, 'c1');
      expect(back.ledger.head, c.ledger.head);
      expect(back.brokenAt, isNull);
      expect(back.state.recipient(2).name, 'Carlo');
      expect(back.state.collected(1), 300000);
    });

    test('an edited entry is flagged and the circle accepts nothing more', () {
      final json =
          jsonDecode(jsonEncode(busy().toJson())) as Map<String, dynamic>;
      json['entries'][3]['data']['method'] = 'cash';
      final back = Circle.fromJson(json);
      expect(back.brokenAt, 4);
      expect(() => pay(back, 2, 'm1'), refuses('failed its check at entry #4'));
    });

    test(
      'stored entries that break the rules are refused, naming the entry',
      () {
        final json =
            jsonDecode(jsonEncode(busy().toJson())) as Map<String, dynamic>;
        json['entries'][2]['data']['member'] = 'm9';
        expect(
          () => Circle.fromJson(json),
          refuses('Entry #3: That member is not in this circle'),
        );
        expect(
          () => Circle.fromJson(<String, Object?>{'entries': <Object?>[]}),
          throwsFormatException,
        );
        expect(
          () => Circle.fromJson(<String, Object?>{'id': 'c', 'entries': 'x'}),
          throwsFormatException,
        );
      },
    );
  });
}
