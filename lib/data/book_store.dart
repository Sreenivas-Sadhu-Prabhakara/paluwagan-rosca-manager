import 'package:flutter/foundation.dart';

import '../domain/book.dart';
import '../domain/circle.dart';
import '../domain/reminder.dart';
import 'book_repository.dart';

/// Holds the book the app is showing and writes every change straight to the
/// phone.
///
/// All the rules live in [Circle]; this class only decides *when* to save,
/// where ids and timestamps come from, and turns a refused entry into a
/// message for the screen.
class BookStore extends ChangeNotifier {
  BookStore(this._repository, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      _book = _repository.load();

  final BookRepository _repository;
  final DateTime Function() _clock;

  Book _book;
  Book get book => _book;

  /// The current moment; the screens use it for "today".
  DateTime get now => _clock();

  bool get isPersistent => _repository.isPersistent;

  /// True when the stored book could not be read at start-up and was set
  /// aside rather than overwritten.
  bool get storedBookSetAside => _repository.setAside;

  /// Set when the last write could not be stored, so the UI can say so
  /// instead of pretending the entry is safe.
  String? _saveError;
  String? get saveError => _saveError;

  int _sequence = 0;

  Future<void> _commit(Book next) async {
    _book = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final error = ok ? null : 'This phone would not store the last change.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  /// Starts a circle and returns its id, or null with nothing written when
  /// the setup is not valid (see [CircleSetup.problem]).
  Future<String?> createCircle(CircleSetup setup) async {
    // Unique on one phone is all an id has to be: the clock plus a counter.
    final id =
        'c-${_clock().microsecondsSinceEpoch.toRadixString(36)}-${++_sequence}';
    try {
      await _commit(_book.withCircle(Circle.create(id, setup, _clock())));
      return id;
    } on LedgerRuleError {
      return null;
    }
  }

  /// Adds one entry to a circle's ledger. [write] is given the circle and the
  /// current time and returns the circle with the entry appended.
  ///
  /// Returns null on success, or the reason the entry was refused — in which
  /// case nothing was written.
  Future<String?> post(
    String circleId,
    Circle Function(Circle circle, DateTime at) write,
  ) async {
    final circle = _book.circleById(circleId);
    if (circle == null) return 'That circle is no longer on this phone.';
    try {
      await _commit(_book.withCircle(write(circle, _clock())));
      return null;
    } on LedgerRuleError catch (e) {
      return e.message;
    }
  }

  Future<void> setOrganiser(Organiser organiser) =>
      _commit(_book.withOrganiser(organiser));

  /// Removes a whole circle and its ledger from this phone. There is no copy
  /// anywhere else, so the caller must confirm first.
  Future<void> deleteCircle(String circleId) =>
      _commit(_book.withoutCircle(circleId));

  /// Empties the app on this phone.
  Future<void> deleteEverything() async {
    await _repository.clear();
    _book = Book.empty;
    _saveError = null;
    notifyListeners();
  }
}
