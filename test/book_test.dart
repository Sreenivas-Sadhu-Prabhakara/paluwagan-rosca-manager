import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/domain/book.dart';
import 'package:paluwagan/domain/circle.dart';
import 'package:paluwagan/domain/dates.dart';
import 'package:paluwagan/domain/reminder.dart';

final DateTime at = DateTime.utc(2027, 1, 4);

Circle circle(String id, String name) => Circle.create(
  id,
  CircleSetup(
    name: name,
    contribution: 50000,
    frequency: Frequency.kinsenas,
    start: DateTime.utc(2027, 1, 15),
    memberNames: const <String>['Ana', 'Ben'],
  ),
  at,
);

void main() {
  test('new circles go on top; an updated circle keeps its place', () {
    var book = Book.empty
        .withCircle(circle('a', 'First'))
        .withCircle(circle('b', 'Second'));
    expect(book.circles.map((c) => c.id), <String>['b', 'a']);

    final paid = book
        .circleById('a')!
        .recordContribution(
          cycle: 1,
          memberId: 'm1',
          amount: 50000,
          method: 'cash',
          at: at,
        );
    book = book.withCircle(paid);
    expect(book.circles.map((c) => c.id), <String>['b', 'a']);
    expect(book.circleById('a')!.ledger.entries, hasLength(2));
    expect(book.circleById('zz'), isNull);
    expect(book.withoutCircle('b').circles.map((c) => c.id), <String>['a']);
  });

  test('the whole book round-trips through JSON', () {
    final book = Book.empty
        .withOrganiser(const Organiser(name: 'Maria', gcash: '09171234567'))
        .withCircle(circle('a', 'First'));
    final back = Book.fromJson(jsonDecode(jsonEncode(book.toJson())));
    expect(back.organiser.gcash, '09171234567');
    expect(back.circles.single.state.name, 'First');
    expect(back.circles.single.ledger.head, book.circles.single.ledger.head);
    expect(back.unreadable, isEmpty);
  });

  test('a circle that cannot be read is carried along, never dropped on save', () {
    final json =
        jsonDecode(
              jsonEncode(
                Book.empty
                    .withCircle(circle('a', 'First'))
                    .withCircle(circle('b', 'Second'))
                    .toJson(),
              ),
            )
            as Map<String, dynamic>;
    // Break circle "b" beyond reading: its first entry no longer starts a circle.
    json['circles'][0]['entries'][0]['type'] = 'turns_swapped';
    const junk = <String, Object?>{'something': 'else'};
    (json['circles'] as List<dynamic>).add(junk);

    final book = Book.fromJson(json);
    expect(book.circles.map((c) => c.id), <String>['a']);
    expect(book.unreadable, hasLength(2));

    // Saving again — even after adding a circle — writes the unreadable ones back.
    final saved =
        jsonDecode(jsonEncode(book.withCircle(circle('c', 'Third')).toJson()))
            as Map<String, dynamic>;
    final stored = saved['circles'] as List<dynamic>;
    expect(stored, hasLength(4));
    expect(stored.where((c) => c['id'] == 'b'), hasLength(1));
    expect(stored.last, junk);
  });

  test('a document that is not a book at all is refused', () {
    expect(() => Book.fromJson(null), throwsFormatException);
    expect(
      () => Book.fromJson(<String, Object?>{'circles': 'x'}),
      throwsFormatException,
    );
    expect(() => Book.fromJson(<Object?>[]), throwsFormatException);
  });
}
