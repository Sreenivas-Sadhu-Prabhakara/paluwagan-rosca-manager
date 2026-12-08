/// The append-only, hash-chained ledger of one circle.
///
/// Every entry carries the SHA-256 hash of its own content **and of the entry
/// before it**. Change, remove or reorder any earlier entry and every hash
/// after it stops matching. The app has no edit and no delete for entries; a
/// mistake is corrected by adding a "void" entry that points at it.
///
/// What this does and does not give a circle:
/// - Anyone holding a copy of the ledger can re-check the chain.
/// - A member who noted the short code of entry #N last week can check that
///   this week's ledger still has the same code at #N — so history they have
///   already seen cannot be quietly rewritten.
/// - It is tamper-*evident*, not tamper-proof: someone could rebuild a whole
///   new chain, but its codes would not match the ones members already hold.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// What an entry records. The [code] is what is hashed and stored, so a code
/// that has shipped must never change.
enum EntryType {
  circleCreated('circle_created'),
  contributionPaid('contribution_paid'),
  payoutReleased('payout_released'),
  entryVoided('entry_voided'),
  turnsSwapped('turns_swapped'),
  memberRenamed('member_renamed');

  const EntryType(this.code);

  final String code;

  static EntryType? fromCode(Object? code) {
    for (final t in EntryType.values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

/// JSON with object keys sorted at every level and no whitespace, so the same
/// content always produces the same bytes to hash, whatever order a map was
/// built or decoded in.
///
/// Only strings, integers, booleans, null, lists and string-keyed maps are
/// allowed. Doubles are refused: their text form differs between platforms,
/// and no amount in this app is a double anyway.
String canonicalJson(Object? value) {
  if (value == null || value is bool || value is int || value is String) {
    return jsonEncode(value);
  }
  if (value is List) {
    return '[${value.map(canonicalJson).join(',')}]';
  }
  if (value is Map) {
    final keys = value.keys.map((k) => k as String).toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${canonicalJson(value[k])}').join(',')}}';
  }
  throw FormatException('Not allowed in a ledger entry: ${value.runtimeType}');
}

/// One line of the ledger. Immutable.
class LedgerEntry {
  LedgerEntry._({
    required this.seq,
    required this.at,
    required this.type,
    required Map<String, Object?> data,
    required this.prev,
    required this.hash,
  }) : data = Map<String, Object?>.unmodifiable(data);

  /// Position in the ledger, starting at 1.
  final int seq;

  /// When it was written: ISO-8601 in UTC, kept as the exact text that was
  /// hashed.
  final String at;

  final EntryType type;
  final Map<String, Object?> data;

  /// The hash of the entry before this one ([Ledger.genesis] for the first).
  final String prev;

  /// SHA-256 over this entry's content and [prev], in lowercase hex.
  final String hash;

  /// The hash this entry *should* have, recomputed from its content.
  String get expectedHash =>
      computeHash(prev: prev, seq: seq, at: at, type: type, data: data);

  static String computeHash({
    required String prev,
    required int seq,
    required String at,
    required EntryType type,
    required Map<String, Object?> data,
  }) {
    final body = canonicalJson(<String, Object?>{
      'prev': prev,
      'seq': seq,
      'at': at,
      'type': type.code,
      'data': data,
    });
    return sha256.convert(utf8.encode(body)).toString();
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'seq': seq,
    'at': at,
    'type': type.code,
    'data': data,
    'prev': prev,
    'hash': hash,
  };

  /// Reads a stored entry. Throws [FormatException] if it is not one. The
  /// hash is *not* checked here — see [Ledger.firstBrokenSeq].
  static LedgerEntry fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Entry is not an object');
    final seq = json['seq'];
    final at = json['at'];
    final type = EntryType.fromCode(json['type']);
    final data = json['data'];
    final prev = json['prev'];
    final hash = json['hash'];
    if (seq is! int ||
        at is! String ||
        type == null ||
        data is! Map ||
        prev is! String ||
        hash is! String) {
      throw const FormatException('Entry has a missing or mistyped field');
    }
    final typed = <String, Object?>{
      for (final e in data.entries) e.key as String: e.value,
    };
    canonicalJson(typed); // refuses doubles and other foreign values
    return LedgerEntry._(
      seq: seq,
      at: at,
      type: type,
      data: typed,
      prev: prev,
      hash: hash,
    );
  }
}

/// The ordered entries of one circle.
class Ledger {
  Ledger(List<LedgerEntry> entries)
    : entries = List<LedgerEntry>.unmodifiable(entries);

  static final Ledger empty = Ledger(const <LedgerEntry>[]);

  /// The `prev` of the very first entry.
  static final String genesis = '0' * 64;

  final List<LedgerEntry> entries;

  /// The hash of the newest entry — the fingerprint of the whole history.
  String get head => entries.isEmpty ? genesis : entries.last.hash;

  /// A new ledger with one more entry chained onto the end.
  Ledger append(EntryType type, Map<String, Object?> data, DateTime at) {
    final seq = entries.length + 1;
    final stamp = at.toUtc().toIso8601String();
    final hash = LedgerEntry.computeHash(
      prev: head,
      seq: seq,
      at: stamp,
      type: type,
      data: data,
    );
    return Ledger(<LedgerEntry>[
      ...entries,
      LedgerEntry._(
        seq: seq,
        at: stamp,
        type: type,
        data: data,
        prev: head,
        hash: hash,
      ),
    ]);
  }

  /// Re-checks the whole chain. Returns the number of the first entry whose
  /// position, link or hash is wrong, or null when every entry checks out.
  int? firstBrokenSeq() {
    var prev = genesis;
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      if (e.seq != i + 1 || e.prev != prev || e.hash != e.expectedHash) {
        return i + 1;
      }
      prev = e.hash;
    }
    return null;
  }

  /// The short code of entry [seq], or null if there is no such entry.
  String? codeAt(int seq) =>
      seq < 1 || seq > entries.length ? null : shortCode(entries[seq - 1].hash);

  /// Whether entry [seq] still carries the [code] somebody noted earlier.
  /// Spacing, dashes and letter case in [code] are ignored.
  bool matchesCode(int seq, String code) {
    final actual = codeAt(seq);
    final typed = code.toUpperCase().replaceAll(RegExp('[^0-9A-F]'), '');
    return actual != null && typed == actual.replaceAll('-', '');
  }

  List<Object?> toJson() => <Object?>[for (final e in entries) e.toJson()];

  static Ledger fromJson(Object? json) {
    if (json is! List) throw const FormatException('Ledger is not a list');
    return Ledger(<LedgerEntry>[for (final e in json) LedgerEntry.fromJson(e)]);
  }
}

/// The first 8 hex digits of a hash as `A1B2-C3D4` — short enough to read out
/// or copy into a group chat.
///
/// shortcut: 32 bits is enough to catch an edited history between people who
/// know each other, not to resist someone searching for a collision; print
/// the full hash if a circle ever needs that.
String shortCode(String hash) {
  final h = hash.toUpperCase();
  return '${h.substring(0, 4)}-${h.substring(4, 8)}';
}
