import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/book.dart';

/// Reads and writes the whole book to the phone's own storage.
///
/// One JSON document under one key. There is no server and no sync; nothing
/// in this class opens a socket.
class BookRepository {
  BookRepository(SharedPreferences prefs) : _prefs = prefs;

  /// For a phone that would not hand over its storage at all. The app still
  /// runs and still adds up; it just cannot keep anything, and says so.
  BookRepository.unavailable() : _prefs = null;

  /// Versioned, so a future format change can migrate instead of guessing.
  static const String storageKey = 'paluwagan.book.v1';

  /// Where a document that could not be parsed is set aside before the app
  /// starts a fresh book, so the next save does not overwrite the only copy.
  static const String rescueKey = 'paluwagan.book.v1.unreadable';

  final SharedPreferences? _prefs;

  bool get isPersistent => _prefs != null;

  /// True when the stored document could not be read and was set aside.
  bool setAside = false;

  Book load() {
    final raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) return Book.empty;
    try {
      return Book.fromJson(jsonDecode(raw) as Object?);
    } on FormatException {
      _prefs?.setString(rescueKey, raw);
      setAside = true;
      return Book.empty;
    }
  }

  /// Writes the book. Returns false if the platform refused to store it.
  Future<bool> save(Book book) async {
    final prefs = _prefs;
    if (prefs == null) return false;
    return prefs.setString(storageKey, jsonEncode(book.toJson()));
  }

  /// Forgets everything, including a document that was set aside.
  Future<void> clear() async {
    await _prefs?.remove(storageKey);
    await _prefs?.remove(rescueKey);
    setAside = false;
  }
}
