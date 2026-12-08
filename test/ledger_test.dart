import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/domain/ledger.dart';

void main() {
  final at = DateTime.utc(2026, 12, 15, 6, 5);

  Ledger three() => Ledger.empty
      .append(EntryType.circleCreated, <String, Object?>{'name': 'A'}, at)
      .append(EntryType.contributionPaid, <String, Object?>{
        'cycle': 1,
        'amount': 50000,
      }, at)
      .append(EntryType.payoutReleased, <String, Object?>{'cycle': 1}, at);

  /// Stores the ledger, lets [tamper] edit the stored JSON, and reads it back.
  Ledger reloaded(Ledger ledger, void Function(List<dynamic> entries) tamper) {
    final json = jsonDecode(jsonEncode(ledger.toJson())) as List<dynamic>;
    tamper(json);
    return Ledger.fromJson(json);
  }

  test('canonicalJson sorts keys at every level and has no whitespace', () {
    expect(
      canonicalJson(<String, Object?>{
        'b': 1,
        'a': <String, Object?>{
          'z': null,
          'y': <Object?>[true, 'x'],
        },
      }),
      '{"a":{"y":[true,"x"],"z":null},"b":1}',
    );
  });

  test('canonicalJson refuses doubles', () {
    expect(
      () => canonicalJson(<String, Object?>{'amount': 1.5}),
      throwsFormatException,
    );
  });

  test('the hash is SHA-256 of the canonical entry — a known vector', () {
    // Anyone can reproduce this with:  printf '%s' '<body>' | shasum -a 256
    const body =
        '{"at":"2026-12-15T06:05:00.000Z","data":{"name":"A"},'
        '"prev":"0000000000000000000000000000000000000000000000000000000000000000",'
        '"seq":1,"type":"circle_created"}';
    final entry = three().entries.first;
    expect(
      canonicalJson(<String, Object?>{
        'prev': entry.prev,
        'seq': entry.seq,
        'at': entry.at,
        'type': entry.type.code,
        'data': entry.data,
      }),
      body,
    );
    expect(
      entry.hash,
      '4775a57e4bed010bee14508f10cf26d10bd8237ca5aff39a5c20e1a4610a0cff',
    );
    expect(shortCode(entry.hash), '4775-A57E');
  });

  test('entries are numbered from 1 and each links to the one before', () {
    final l = three();
    expect(l.entries.map((e) => e.seq), <int>[1, 2, 3]);
    expect(l.entries[0].prev, Ledger.genesis);
    expect(l.entries[1].prev, l.entries[0].hash);
    expect(l.entries[2].prev, l.entries[1].hash);
    expect(l.head, l.entries[2].hash);
    expect(l.firstBrokenSeq(), isNull);
  });

  test('append leaves the earlier ledger untouched', () {
    final one = Ledger.empty.append(
      EntryType.circleCreated,
      <String, Object?>{},
      at,
    );
    final two = one.append(EntryType.turnsSwapped, <String, Object?>{}, at);
    expect(one.entries, hasLength(1));
    expect(two.entries, hasLength(2));
    expect(() => one.entries.add(two.entries.last), throwsUnsupportedError);
    expect(() => two.entries.first.data['name'] = 'x', throwsUnsupportedError);
  });

  test('a stored ledger reads back identical and still verifies', () {
    final l = three();
    final back = reloaded(l, (_) {});
    expect(back.head, l.head);
    expect(back.firstBrokenSeq(), isNull);
  });

  test('changing an amount in storage is caught at that entry', () {
    final back = reloaded(three(), (e) => e[1]['data']['amount'] = 5000);
    expect(back.firstBrokenSeq(), 2);
  });

  test('changing a timestamp is caught', () {
    final back = reloaded(
      three(),
      (e) => e[0]['at'] = '2026-12-14T06:05:00.000Z',
    );
    expect(back.firstBrokenSeq(), 1);
  });

  test('removing an entry is caught', () {
    expect(reloaded(three(), (e) => e.removeAt(1)).firstBrokenSeq(), 2);
    // Dropping the newest entry leaves a valid, shorter chain — which is why
    // members compare the code of the entry number they last saw.
    final truncated = reloaded(three(), (e) => e.removeLast());
    expect(truncated.firstBrokenSeq(), isNull);
    expect(truncated.matchesCode(3, three().codeAt(3)!), isFalse);
  });

  test('reordering entries is caught', () {
    final back = reloaded(three(), (e) {
      final x = e[1];
      e[1] = e[2];
      e[2] = x;
    });
    expect(back.firstBrokenSeq(), 2);
  });

  test('an edited entry with a recomputed hash breaks the next link', () {
    final back = reloaded(three(), (e) {
      e[1]['data']['amount'] = 5000;
      e[1]['hash'] = LedgerEntry.fromJson(e[1]).expectedHash;
    });
    expect(back.firstBrokenSeq(), 3);
  });

  test(
    'a rebuilt chain verifies but no longer matches a code noted earlier',
    () {
      final original = three();
      final noted = original.codeAt(2)!;
      final rebuilt = Ledger.empty
          .append(EntryType.circleCreated, <String, Object?>{'name': 'A'}, at)
          .append(EntryType.contributionPaid, <String, Object?>{
            'cycle': 1,
            'amount': 5000,
          }, at);
      expect(rebuilt.firstBrokenSeq(), isNull);
      expect(rebuilt.matchesCode(2, noted), isFalse);
      expect(original.matchesCode(2, noted), isTrue);
    },
  );

  test('matchesCode forgives case, spaces and dashes, and unknown entries', () {
    final l = three();
    final code = l.codeAt(3)!;
    expect(code, matches(RegExp(r'^[0-9A-F]{4}-[0-9A-F]{4}$')));
    expect(l.matchesCode(3, code.toLowerCase().replaceAll('-', ' ')), isTrue);
    expect(l.matchesCode(3, ''), isFalse);
    expect(l.matchesCode(4, code), isFalse);
    expect(l.matchesCode(0, code), isFalse);
    expect(l.codeAt(9), isNull);
  });

  test('fromJson refuses malformed entries and foreign values', () {
    expect(() => Ledger.fromJson('x'), throwsFormatException);
    expect(
      () => Ledger.fromJson(<Object?>[
        <String, Object?>{'seq': 1},
      ]),
      throwsFormatException,
    );
    expect(
      () => reloaded(three(), (e) => e[0]['type'] = 'made_up'),
      throwsFormatException,
    );
    expect(
      () => reloaded(three(), (e) => e[1]['data']['amount'] = 1.5),
      throwsFormatException,
    );
  });
}
