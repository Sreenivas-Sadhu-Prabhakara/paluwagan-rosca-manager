import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/data/book_repository.dart';
import 'package:paluwagan/data/book_store.dart';
import 'package:paluwagan/domain/circle.dart';
import 'package:paluwagan/domain/dates.dart';
import 'package:paluwagan/domain/reminder.dart';
import 'package:shared_preferences/shared_preferences.dart';

DateTime clock() => DateTime.utc(2027, 1, 4, 2);

final CircleSetup setup = CircleSetup(
  name: 'Office Barkada',
  contribution: 100000,
  frequency: Frequency.weekly,
  start: DateTime.utc(2027, 1, 8),
  memberNames: const <String>['Ana', 'Ben', 'Carlo'],
);

Future<BookStore> open([
  Map<String, Object> stored = const <String, Object>{},
]) async {
  SharedPreferences.setMockInitialValues(stored);
  return BookStore(
    BookRepository(await SharedPreferences.getInstance()),
    clock: clock,
  );
}

Future<BookStore> reopen() async => BookStore(
  BookRepository(await SharedPreferences.getInstance()),
  clock: clock,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a circle and its entries survive closing and reopening the app',
    () async {
      final store = await open();
      final id = (await store.createCircle(setup))!;
      expect(
        await store.post(
          id,
          (c, at) => c.recordContribution(
            cycle: 1,
            memberId: 'm1',
            amount: 100000,
            method: 'gcash',
            at: at,
          ),
        ),
        isNull,
      );
      await store.setOrganiser(
        const Organiser(name: 'Maria', gcash: '09171234567'),
      );
      final head = store.book.circleById(id)!.ledger.head;

      final again = await reopen();
      final circle = again.book.circleById(id)!;
      expect(circle.ledger.head, head);
      expect(circle.brokenAt, isNull);
      expect(circle.state.status(1, 'm1'), PayStatus.paid);
      expect(circle.ledger.entries.last.at, '2027-01-04T02:00:00.000Z');
      expect(again.book.organiser.gcash, '09171234567');
      expect(again.saveError, isNull);
    },
  );

  test('a refused entry returns the reason and writes nothing', () async {
    final store = await open();
    final id = (await store.createCircle(setup))!;
    final before = (await SharedPreferences.getInstance()).getString(
      BookRepository.storageKey,
    );

    final error = await store.post(
      id,
      (c, at) => c.recordContribution(
        cycle: 1,
        memberId: 'm1',
        amount: 100001,
        method: 'cash',
        at: at,
      ),
    );
    expect(error, contains('only owes ₱1,000'));
    expect(store.book.circleById(id)!.ledger.entries, hasLength(1));
    expect(
      (await SharedPreferences.getInstance()).getString(
        BookRepository.storageKey,
      ),
      before,
    );

    expect(
      await store.post('nope', (c, at) => c),
      contains('no longer on this phone'),
    );
  });

  test('an invalid setup creates nothing', () async {
    final store = await open();
    final bad = CircleSetup(
      name: '',
      contribution: 100,
      frequency: Frequency.weekly,
      start: clock(),
      memberNames: const <String>['Ana', 'Ben'],
    );
    expect(await store.createCircle(bad), isNull);
    expect(store.book.circles, isEmpty);
  });

  test('a ledger edited in storage opens flagged and locked', () async {
    final store = await open();
    final id = (await store.createCircle(setup))!;
    await store.post(
      id,
      (c, at) => c.recordContribution(
        cycle: 1,
        memberId: 'm1',
        amount: 100000,
        method: 'gcash',
        at: at,
      ),
    );

    final prefs = await SharedPreferences.getInstance();
    final doc =
        jsonDecode(prefs.getString(BookRepository.storageKey)!)
            as Map<String, dynamic>;
    doc['circles'][0]['entries'][1]['data']['amount'] = 50000;
    await prefs.setString(BookRepository.storageKey, jsonEncode(doc));

    final again = await reopen();
    expect(again.book.circleById(id)!.brokenAt, 2);
    expect(
      await again.post(id, (c, at) => c.releasePayout(1, at)),
      contains('failed its check at entry #2'),
    );
  });

  test(
    'a stored document that cannot be read is set aside, not overwritten',
    () async {
      final store = await open(<String, Object>{
        BookRepository.storageKey: '{not json',
      });
      expect(store.book.circles, isEmpty);
      expect(store.storedBookSetAside, isTrue);

      await store.createCircle(setup);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(BookRepository.rescueKey), '{not json');
      expect(
        prefs.getString(BookRepository.storageKey),
        contains('Office Barkada'),
      );
    },
  );

  test('deleting a circle or everything removes it from storage', () async {
    final store = await open();
    final a = (await store.createCircle(setup))!;
    final b = (await store.createCircle(setup))!;
    expect(a, isNot(b));

    await store.deleteCircle(a);
    expect((await reopen()).book.circles.map((c) => c.id), <String>[b]);

    await store.deleteEverything();
    expect(store.book.circles, isEmpty);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
  });

  test(
    'without storage the app still works and says the change was not kept',
    () async {
      final store = BookStore(BookRepository.unavailable(), clock: clock);
      expect(store.isPersistent, isFalse);
      final id = (await store.createCircle(setup))!;
      expect(store.book.circleById(id), isNotNull);
      expect(store.saveError, isNotNull);
    },
  );
}
