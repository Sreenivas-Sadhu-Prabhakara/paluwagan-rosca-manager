/// Everything the app keeps: the organiser's details and the circles.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'circle.dart';
import 'reminder.dart';

class Book {
  Book({
    this.organiser = const Organiser(),
    List<Circle> circles = const <Circle>[],
    List<Object?> unreadable = const <Object?>[],
  }) : circles = List<Circle>.unmodifiable(circles),
       unreadable = List<Object?>.unmodifiable(unreadable);

  static final Book empty = Book();

  final Organiser organiser;

  /// Newest first.
  final List<Circle> circles;

  /// Stored circles that could not be read back. They are carried along
  /// untouched and written out again on every save, so a circle the app
  /// cannot show is never silently destroyed.
  final List<Object?> unreadable;

  Circle? circleById(String id) {
    for (final c in circles) {
      if (c.id == id) return c;
    }
    return null;
  }

  Book withOrganiser(Organiser next) =>
      Book(organiser: next, circles: circles, unreadable: unreadable);

  /// Adds [circle], or replaces the one with the same id in place.
  Book withCircle(Circle circle) {
    final known = circles.any((c) => c.id == circle.id);
    return Book(
      organiser: organiser,
      circles: known
          ? <Circle>[for (final c in circles) c.id == circle.id ? circle : c]
          : <Circle>[circle, ...circles],
      unreadable: unreadable,
    );
  }

  Book withoutCircle(String id) => Book(
    organiser: organiser,
    circles: <Circle>[
      for (final c in circles)
        if (c.id != id) c,
    ],
    unreadable: unreadable,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'version': 1,
    'organiser': organiser.toJson(),
    'circles': <Object?>[for (final c in circles) c.toJson(), ...unreadable],
  };

  /// Reads a stored book. Throws [FormatException] only when the document as
  /// a whole is not a book; a single bad circle goes to [unreadable].
  static Book fromJson(Object? json) {
    if (json is! Map || json['circles'] is! List) {
      throw const FormatException('Not a paluwagan book');
    }
    final circles = <Circle>[];
    final unreadable = <Object?>[];
    for (final raw in json['circles'] as List) {
      try {
        circles.add(Circle.fromJson(raw));
      } on FormatException {
        unreadable.add(raw);
      } on LedgerRuleError {
        unreadable.add(raw);
      }
    }
    return Book(
      organiser: Organiser.fromJson(json['organiser']),
      circles: circles,
      unreadable: unreadable,
    );
  }
}
