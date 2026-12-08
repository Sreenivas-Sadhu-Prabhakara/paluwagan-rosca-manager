import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/data/book_repository.dart';
import 'package:paluwagan/data/book_store.dart';
import 'package:paluwagan/domain/circle.dart';
import 'package:paluwagan/domain/dates.dart';
import 'package:paluwagan/domain/ledger.dart';
import 'package:paluwagan/domain/reminder.dart';
import 'package:paluwagan/main.dart';

/// These run the real widget tree over a book held in memory, so they cover
/// what unit tests cannot: that the screens write to the ledger only through
/// the confirmed actions, and show what the ledger says.
///
/// `BookRepository.unavailable()` keeps the test off the storage plugin; the
/// store, the screens and the rules are the real ones. The clock is fixed at
/// Monday 4 January 2027.
Future<BookStore> pumpApp(WidgetTester tester, {bool seeded = false}) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final store = BookStore(
    BookRepository.unavailable(),
    clock: () => DateTime(2027, 1, 4, 10),
  );
  if (seeded) {
    await store.setOrganiser(
      const Organiser(name: 'Maria', gcash: '09171234567'),
    );
    await store.createCircle(
      CircleSetup(
        name: 'Office Barkada',
        contribution: 100000,
        frequency: Frequency.weekly,
        start: DateTime.utc(2027, 1, 8),
        memberNames: const <String>['Ana', 'Ben', 'Carlo'],
      ),
    );
  }
  await tester.pumpWidget(PaluwaganApp(store: store));
  await tester.pumpAndSettle();
  // The "not stored" banner is expected here and is not what is under test.
  return store;
}

Future<void> openCircle(WidgetTester tester) async {
  await tester.tap(find.text('Office Barkada'));
  await tester.pumpAndSettle();
}

Future<void> markPaid(
  WidgetTester tester,
  String name, {
  String? amount,
}) async {
  await tester.tap(find.bySemanticsLabel('Mark $name paid'));
  await tester.pumpAndSettle();
  if (amount != null) {
    await tester.enterText(
      find.widgetWithText(TextField, 'Amount received'),
      amount,
    );
    await tester.pumpAndSettle();
  }
  await tester.tap(find.widgetWithText(FilledButton, 'Save to the ledger'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an empty app invites the first circle', (tester) async {
    await pumpApp(tester);
    expect(find.text('No circles yet'), findsOneWidget);
    expect(find.text('New circle'), findsOneWidget);
    expect(
      find.text('Everything stays on this phone. No account, no server.'),
      findsOneWidget,
    );
  });

  testWidgets('a circle starts only once its setup is complete', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    await tester.tap(find.text('New circle'));
    await tester.pumpAndSettle();

    final start = find.widgetWithText(FilledButton, 'Start circle');
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    expect(find.text('Enter the circle name.'), findsOneWidget);
    // Kinsenas is the default: the first payday on or after 4 January.
    expect(find.text('First collection: Jan 15, 2027'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Circle name'),
      'Tindahan Circle',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Hulog per member, each cycle'),
      '5oo',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Enter the contribution as pesos'),
      findsOneWidget,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Hulog per member, each cycle'),
      '500',
    );

    for (final name in <String>['Ana', 'Ben', 'ana']) {
      await tester.enterText(
        find.widgetWithText(TextField, 'Member name'),
        name,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('"ana" is already listed'), findsOneWidget);
    expect(
      find.text('2 members · pot ₱1,000 each cycle · last payout Jan 31, 2027'),
      findsOneWidget,
    );
    expect(
      store.book.circles,
      isEmpty,
      reason: 'nothing is written before Start',
    );

    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pumpAndSettle();

    final circle = store.book.circles.single;
    expect(circle.state.name, 'Tindahan Circle');
    expect(circle.state.contribution, 50000);
    expect(circle.state.frequency, Frequency.kinsenas);
    expect(circle.state.members.map((m) => m.name), <String>['Ana', 'Ben']);
    expect(find.text('Cycle 1 of 2'), findsOneWidget);
    expect(find.text('Ana receives ₱1,000'), findsOneWidget);
  });

  testWidgets('marking a member paid writes one ledger entry', (tester) async {
    final store = await pumpApp(tester, seeded: true);
    await openCircle(tester);
    expect(find.text('Not paid'), findsNWidgets(3));
    expect(find.text('₱0 of ₱3,000 collected'), findsOneWidget);

    // Opening the sheet writes nothing; an amount above what is owed cannot be saved.
    await tester.tap(find.bySemanticsLabel('Mark Ben paid'));
    await tester.pumpAndSettle();
    expect(store.book.circles.single.ledger.entries, hasLength(1));
    await tester.enterText(
      find.widgetWithText(TextField, 'Amount received'),
      '1500',
    );
    await tester.pumpAndSettle();
    expect(find.text('Ben only owes ₱1,000 for this cycle.'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Save to the ledger');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Amount received'),
      '400',
    );
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    final circle = store.book.circles.single;
    expect(circle.ledger.entries, hasLength(2));
    expect(circle.ledger.entries.last.type, EntryType.contributionPaid);
    expect(circle.state.paid(1, 'm2'), 40000);
    expect(find.text('₱600 still to pay'), findsOneWidget);
    expect(find.text('₱400 of ₱3,000 collected'), findsOneWidget);

    await markPaid(tester, 'Ben');
    expect(find.text('Paid'), findsOneWidget);
    expect(find.bySemanticsLabel('Mark Ben paid'), findsNothing);
  });

  testWidgets(
    'a reminder names the amount and the GCash number, and is not sent',
    (tester) async {
      await pumpApp(tester, seeded: true);
      await openCircle(tester);
      await tester.tap(find.byTooltip('Remind Carlo'));
      await tester.pumpAndSettle();

      expect(find.text('Reminder for Carlo'), findsOneWidget);
      expect(find.textContaining('Hi Carlo! Paalala po'), findsOneWidget);
      expect(
        find.textContaining('GCash 0917 123 4567 (Maria)'),
        findsOneWidget,
      );
      expect(find.textContaining('does not connect to GCash'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
    },
  );

  testWidgets('releasing a short pot asks first and records the advance', (
    tester,
  ) async {
    final store = await pumpApp(tester, seeded: true);
    await openCircle(tester);
    await markPaid(tester, 'Ana');

    await tester.tap(find.text('Release pot to Ana'));
    await tester.pumpAndSettle();
    expect(find.text('Release ₱3,000 to Ana?'), findsOneWidget);
    expect(
      find.textContaining(
        '₱2,000 has not been collected yet (Ben ₱1,000, Carlo ₱1,000)',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Not yet'));
    await tester.pumpAndSettle();
    expect(store.book.circles.single.state.payoutOf(1), isNull);

    await tester.tap(find.text('Release pot to Ana'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Release pot'));
    await tester.pumpAndSettle();

    final s = store.book.circles.single.state;
    expect(s.payoutOf(1)!.shortfall, 200000);
    expect(s.cashInHand, -200000);
    // The screen moves on to the next cycle.
    expect(find.text('Cycle 2 of 3'), findsOneWidget);
    expect(find.text('Ben receives ₱3,000'), findsOneWidget);
  });

  testWidgets('turns can be swapped and the swap lands in the ledger', (
    tester,
  ) async {
    final store = await pumpApp(tester, seeded: true);
    await openCircle(tester);
    await tester.tap(find.text('Turns'));
    await tester.pumpAndSettle();
    expect(find.text('Held by organiser: ₱0'), findsOneWidget);

    await tester.tap(find.byTooltip('Options for Ana'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Swap this turn…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cycle 3 · Carlo · Jan 22, 2027'));
    await tester.pumpAndSettle();

    final circle = store.book.circles.single;
    expect(circle.state.recipient(1).name, 'Carlo');
    expect(circle.state.recipient(3).name, 'Ana');
    expect(circle.ledger.entries.last.type, EntryType.turnsSwapped);
  });

  testWidgets(
    'the ledger verifies, voids only with a reason, and checks old codes',
    (tester) async {
      final store = await pumpApp(tester, seeded: true);
      await openCircle(tester);
      await markPaid(tester, 'Ana');
      final noted = store.book.circles.single.ledger.codeAt(2)!;

      await tester.tap(find.text('Ledger'));
      await tester.pumpAndSettle();
      expect(find.text('Verified · 2 entries'), findsOneWidget);
      expect(find.text('Code at entry #2: $noted'), findsOneWidget);
      expect(
        find.text('Ana paid ₱1,000 for cycle 1 by GCash.'),
        findsOneWidget,
      );
      // Only the contribution can be voided, not the entry that started the circle.
      expect(find.text('Void'), findsOneWidget);

      await tester.tap(find.text('Void'));
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'Void entry');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason'),
        'Wrong member',
      );
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      final circle = store.book.circles.single;
      expect(circle.ledger.entries, hasLength(3));
      expect(circle.state.paid(1, 'm1'), 0);
      expect(find.text('VOIDED'), findsOneWidget);
      expect(find.text('Verified · 3 entries'), findsOneWidget);
      expect(find.text('Void'), findsNothing);

      // The code noted before the void still matches entry #2; a wrong one does not.
      await tester.tap(find.text('Check a code'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Entry number'),
        '2',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Code'),
        noted.toLowerCase(),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('MATCH — entries #1 to #2'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Code'),
        '0000-0000',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('NO MATCH — entry #2'), findsOneWidget);
    },
  );

  testWidgets(
    'the statement for the circle carries every entry and the head code',
    (tester) async {
      final store = await pumpApp(tester, seeded: true);
      await openCircle(tester);
      await tester.tap(find.text('Ledger'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share the ledger with the circle'));
      await tester.pumpAndSettle();

      final head = store.book.circles.single.ledger.codeAt(1)!;
      expect(
        find.textContaining('PALUWAGAN LEDGER — Office Barkada'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Ledger code at entry #1: $head'),
        findsOneWidget,
      );
    },
  );

  testWidgets('settings refuse a number that is not a Philippine mobile', (
    tester,
  ) async {
    final store = await pumpApp(tester, seeded: true);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    final field = find.widgetWithText(
      TextField,
      'GCash number members send to',
    );
    await tester.enterText(field, '12345');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Enter a Philippine mobile number'),
      findsOneWidget,
    );
    expect(
      store.book.organiser.gcash,
      '09171234567',
      reason: 'the last good number stays',
    );

    await tester.enterText(field, '+63 918 765 4321');
    await tester.pumpAndSettle();
    expect(store.book.organiser.gcash, '09187654321');
    expect(find.textContaining('Republic Act No. 10173'), findsOneWidget);
  });
}
