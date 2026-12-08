/// A paluwagan circle: its rules, and the state they produce from the ledger.
///
/// Nothing about a circle is stored except its ledger. Who has paid, whose
/// turn it is and how much is in hand are all worked out by replaying the
/// entries ([CircleState.fold]), and every new entry is checked against the
/// same rules before it is allowed in ([Circle.append]). The screen and the
/// ledger therefore cannot disagree.
///
/// The model: every member — including the one receiving — puts in the same
/// hulog each cycle; one member takes the whole pot (members × hulog) each
/// cycle; there are as many cycles as members, so everyone receives once.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

import 'dates.dart';
import 'ledger.dart';
import 'money.dart';

const int minMembers = 2;
const int maxMembers = 50;
const int maxNameLength = 40;
const int maxCircleNameLength = 60;
const int maxNoteLength = 200;

/// How a contribution reached the organiser.
const List<String> paymentMethods = <String>['gcash', 'cash', 'other'];

/// Thrown when an entry would break a rule of the circle. The [message] is
/// written for the organiser to read.
class LedgerRuleError implements Exception {
  const LedgerRuleError(this.message);

  final String message;

  @override
  String toString() => message;
}

class Member {
  const Member(this.id, this.name);

  /// `m1`, `m2` … in the order the members were first listed. Never reused.
  final String id;
  final String name;
}

/// One contribution line.
class Contribution {
  const Contribution({
    required this.seq,
    required this.cycle,
    required this.memberId,
    required this.amount,
    required this.method,
    required this.reference,
    required this.voided,
  });

  final int seq;
  final int cycle;
  final String memberId;
  final int amount;
  final String method;
  final String reference;
  final bool voided;
}

/// One release of the pot.
class Payout {
  const Payout({
    required this.seq,
    required this.cycle,
    required this.memberId,
    required this.amount,
    required this.shortfall,
    required this.voided,
  });

  final int seq;
  final int cycle;
  final String memberId;
  final int amount;

  /// How much of the pot had not been collected when it was released — money
  /// the organiser advanced (abono) and is still owed by the late members.
  final int shortfall;
  final bool voided;
}

enum PayStatus { unpaid, partial, paid }

/// What the organiser types in to start a circle.
class CircleSetup {
  const CircleSetup({
    required this.name,
    required this.contribution,
    required this.frequency,
    required this.start,
    required this.memberNames,
  });

  final String name;
  final int contribution;
  final Frequency frequency;
  final DateTime start;

  /// In payout order: the first name receives the first pot.
  final List<String> memberNames;

  Map<String, Object?> toData() => <String, Object?>{
    'name': name.trim(),
    'contribution': contribution,
    'frequency': frequency.code,
    'start': isoDate(start),
    'members': <Object?>[for (final n in memberNames) n.trim()],
  };

  /// The first thing wrong with this setup, or null if a circle can start.
  String? get problem {
    try {
      CircleState.fold(
        Ledger.empty.append(EntryType.circleCreated, toData(), start).entries,
      );
      return null;
    } on LedgerRuleError catch (e) {
      return e.message;
    }
  }
}

String _nameKey(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Everything that is true of a circle after replaying its ledger.
class CircleState {
  CircleState._();

  late String _name;
  late int _contribution;
  late Frequency _frequency;
  late DateTime _start;
  final List<Member> _members = <Member>[];
  final List<String> _order = <String>[];
  final List<Contribution> _contributions = <Contribution>[];
  final List<Payout> _payouts = <Payout>[];
  bool _created = false;

  /// Replays [entries] from the first to the last, enforcing every rule.
  /// Throws [LedgerRuleError] naming the first entry that breaks one.
  static CircleState fold(List<LedgerEntry> entries) {
    final state = CircleState._();
    for (final entry in entries) {
      try {
        state._apply(entry);
      } on LedgerRuleError catch (e) {
        throw LedgerRuleError(
          entries.last == entry
              ? e.message
              : 'Entry #${entry.seq}: ${e.message}',
        );
      }
    }
    if (!state._created) {
      throw const LedgerRuleError('The ledger does not start a circle.');
    }
    return state;
  }

  // ---- what the circle is ------------------------------------------------

  String get name => _name;

  /// The hulog: what each member puts in each cycle, in centavos.
  int get contribution => _contribution;
  Frequency get frequency => _frequency;
  DateTime get start => _start;
  List<Member> get members => List<Member>.unmodifiable(_members);

  /// One cycle per member, so everyone receives exactly once.
  int get cycles => _order.length;

  /// What the receiving member takes home each cycle.
  int get pot => _contribution * _members.length;

  Member member(String id) => _members.firstWhere((m) => m.id == id);

  /// Who receives the pot of [cycle].
  Member recipient(int cycle) => member(_order[cycle - 1]);

  /// The cycle in which [memberId] receives.
  int turnOf(String memberId) => _order.indexOf(memberId) + 1;

  DateTime due(int cycle) => dueDate(_start, _frequency, cycle);

  // ---- contributions -----------------------------------------------------

  /// Every contribution line, including voided ones.
  List<Contribution> get contributions =>
      List<Contribution>.unmodifiable(_contributions);

  /// What [memberId] has put in for [cycle], ignoring voided lines.
  int paid(int cycle, String memberId) {
    var sum = 0;
    for (final c in _contributions) {
      if (!c.voided && c.cycle == cycle && c.memberId == memberId) {
        sum += c.amount;
      }
    }
    return sum;
  }

  int remaining(int cycle, String memberId) =>
      _contribution - paid(cycle, memberId);

  PayStatus status(int cycle, String memberId) {
    final p = paid(cycle, memberId);
    if (p == 0) return PayStatus.unpaid;
    return p < _contribution ? PayStatus.partial : PayStatus.paid;
  }

  /// What has come in for [cycle] from everyone.
  int collected(int cycle) {
    var sum = 0;
    for (final c in _contributions) {
      if (!c.voided && c.cycle == cycle) sum += c.amount;
    }
    return sum;
  }

  bool isFullyCollected(int cycle) => collected(cycle) == pot;

  /// Members who still owe something for [cycle], in their listed order.
  List<Member> unpaidMembers(int cycle) => <Member>[
    for (final m in _members)
      if (remaining(cycle, m.id) > 0) m,
  ];

  /// What [memberId] owes for every cycle due on or before [today].
  int arrears(String memberId, DateTime today) {
    final day = dateOnly(today);
    var sum = 0;
    for (var cycle = 1; cycle <= cycles; cycle++) {
      if (due(cycle).isAfter(day)) break;
      sum += remaining(cycle, memberId);
    }
    return sum;
  }

  /// Everything [memberId] has put in so far, across all cycles.
  int totalPaidBy(String memberId) {
    var sum = 0;
    for (final c in _contributions) {
      if (!c.voided && c.memberId == memberId) sum += c.amount;
    }
    return sum;
  }

  // ---- payouts -----------------------------------------------------------

  /// Every payout line, including voided ones.
  List<Payout> get payouts => List<Payout>.unmodifiable(_payouts);

  /// The standing payout of [cycle], or null if the pot has not been released.
  Payout? payoutOf(int cycle) {
    for (final p in _payouts) {
      if (!p.voided && p.cycle == cycle) return p;
    }
    return null;
  }

  /// The first cycle whose pot has not been released, or null once everyone
  /// has received.
  int? get currentCycle {
    for (var cycle = 1; cycle <= cycles; cycle++) {
      if (payoutOf(cycle) == null) return cycle;
    }
    return null;
  }

  bool get isComplete => currentCycle == null;

  int get totalCollected {
    var sum = 0;
    for (final c in _contributions) {
      if (!c.voided) sum += c.amount;
    }
    return sum;
  }

  int get totalPaidOut {
    var sum = 0;
    for (final p in _payouts) {
      if (!p.voided) sum += p.amount;
    }
    return sum;
  }

  /// Collected minus released: the circle's money the organiser is holding.
  /// Negative means the organiser has advanced their own money (abono).
  int get cashInHand => totalCollected - totalPaidOut;

  // ---- the rules ---------------------------------------------------------

  void _apply(LedgerEntry entry) {
    final d = entry.data;
    if (entry.type == EntryType.circleCreated) {
      if (_created) throw const LedgerRuleError('The circle already exists.');
      _create(d);
      return;
    }
    if (!_created) {
      throw const LedgerRuleError('The ledger does not start a circle.');
    }
    switch (entry.type) {
      case EntryType.circleCreated:
        break; // handled above
      case EntryType.contributionPaid:
        _contribute(entry.seq, d);
      case EntryType.payoutReleased:
        _release(entry.seq, d);
      case EntryType.entryVoided:
        _void(entry.seq, d);
      case EntryType.turnsSwapped:
        _swap(d);
      case EntryType.memberRenamed:
        _rename(d);
    }
  }

  void _create(Map<String, Object?> d) {
    final name = _text(d, 'name', 'circle name', maxCircleNameLength);
    final contribution = _amount(d, 'contribution', 'contribution');
    final frequency = Frequency.fromCode(d['frequency']);
    if (frequency == null) {
      throw const LedgerRuleError('Choose how often the circle collects.');
    }
    final start = parseIsoDate(d['start']);
    if (start == null) {
      throw const LedgerRuleError('Choose the date of the first collection.');
    }
    final names = d['members'];
    if (names is! List || names.length < minMembers) {
      throw const LedgerRuleError(
        'A circle needs at least $minMembers members.',
      );
    }
    if (names.length > maxMembers) {
      throw const LedgerRuleError(
        'A circle can have at most $maxMembers members.',
      );
    }
    final seen = <String>{};
    for (var i = 0; i < names.length; i++) {
      final n = _checkName(names[i]);
      if (!seen.add(_nameKey(n))) {
        throw LedgerRuleError(
          '"$n" is listed twice. For a second hand, add them as "$n (2)".',
        );
      }
      _members.add(Member('m${i + 1}', n));
      _order.add('m${i + 1}');
    }
    _name = name;
    _contribution = contribution;
    _frequency = frequency;
    _start = start;
    _created = true;
  }

  void _contribute(int seq, Map<String, Object?> d) {
    final cycle = _cycle(d, 'cycle');
    final memberId = _memberId(d);
    final amount = _amount(d, 'amount', 'amount');
    final method = d['method'];
    if (method is! String || !paymentMethods.contains(method)) {
      throw const LedgerRuleError('Choose how the contribution was paid.');
    }
    final reference = d['ref'] ?? '';
    if (reference is! String || reference.length > maxNoteLength) {
      throw const LedgerRuleError('The reference is too long.');
    }
    final left = remaining(cycle, memberId);
    if (left == 0) {
      throw LedgerRuleError(
        '${member(memberId).name} has already paid cycle $cycle in full.',
      );
    }
    if (amount > left) {
      throw LedgerRuleError(
        '${member(memberId).name} only owes ${formatPeso(left)} for cycle '
        '$cycle. An extra amount belongs to another cycle.',
      );
    }
    _contributions.add(
      Contribution(
        seq: seq,
        cycle: cycle,
        memberId: memberId,
        amount: amount,
        method: method,
        reference: reference,
        voided: false,
      ),
    );
  }

  void _release(int seq, Map<String, Object?> d) {
    final cycle = _cycle(d, 'cycle');
    final memberId = _memberId(d);
    if (payoutOf(cycle) != null) {
      throw LedgerRuleError(
        'The pot of cycle $cycle has already been released.',
      );
    }
    if (_order[cycle - 1] != memberId) {
      throw LedgerRuleError(
        'Cycle $cycle is ${recipient(cycle).name}\'s turn, not '
        '${member(memberId).name}\'s. Swap the turns first if they agreed to.',
      );
    }
    final amount = d['amount'];
    if (amount != pot) {
      throw LedgerRuleError(
        'The payout must be the whole pot, ${formatPeso(pot)}.',
      );
    }
    final shortfall = pot - collected(cycle);
    if (d['short'] != shortfall) {
      throw LedgerRuleError(
        'The amount still uncollected for cycle $cycle is '
        '${formatPeso(shortfall)}; the entry says otherwise.',
      );
    }
    _payouts.add(
      Payout(
        seq: seq,
        cycle: cycle,
        memberId: memberId,
        amount: pot,
        shortfall: shortfall,
        voided: false,
      ),
    );
  }

  void _void(int seq, Map<String, Object?> d) {
    final target = d['entry'];
    _text(d, 'reason', 'reason', maxNoteLength);
    if (target is! int || target < 1 || target >= seq) {
      throw const LedgerRuleError('There is no such earlier entry to void.');
    }
    final ci = _contributions.indexWhere((c) => c.seq == target);
    if (ci >= 0) {
      final c = _contributions[ci];
      if (c.voided) throw LedgerRuleError('Entry #$target is already voided.');
      _contributions[ci] = Contribution(
        seq: c.seq,
        cycle: c.cycle,
        memberId: c.memberId,
        amount: c.amount,
        method: c.method,
        reference: c.reference,
        voided: true,
      );
      return;
    }
    final pi = _payouts.indexWhere((p) => p.seq == target);
    if (pi >= 0) {
      final p = _payouts[pi];
      if (p.voided) throw LedgerRuleError('Entry #$target is already voided.');
      _payouts[pi] = Payout(
        seq: p.seq,
        cycle: p.cycle,
        memberId: p.memberId,
        amount: p.amount,
        shortfall: p.shortfall,
        voided: true,
      );
      return;
    }
    throw LedgerRuleError(
      'Entry #$target is not a contribution or a payout, so it cannot be voided.',
    );
  }

  void _swap(Map<String, Object?> d) {
    final a = _cycle(d, 'a');
    final b = _cycle(d, 'b');
    if (a == b) throw const LedgerRuleError('Choose two different turns.');
    for (final cycle in <int>[a, b]) {
      if (payoutOf(cycle) != null) {
        throw LedgerRuleError(
          'Cycle $cycle has already been paid out, so its turn cannot move.',
        );
      }
    }
    final held = _order[a - 1];
    _order[a - 1] = _order[b - 1];
    _order[b - 1] = held;
  }

  void _rename(Map<String, Object?> d) {
    final memberId = _memberId(d);
    final name = _checkName(d['name']);
    final index = _members.indexWhere((m) => m.id == memberId);
    if (d['was'] != _members[index].name) {
      throw const LedgerRuleError('The old name in the entry does not match.');
    }
    if (_nameKey(name) != _nameKey(_members[index].name) &&
        _members.any((m) => _nameKey(m.name) == _nameKey(name))) {
      throw LedgerRuleError('Another member is already called "$name".');
    }
    if (name == _members[index].name) {
      throw const LedgerRuleError('That is already the name.');
    }
    _members[index] = Member(memberId, name);
  }

  // ---- field readers -----------------------------------------------------

  static String _text(
    Map<String, Object?> d,
    String key,
    String what,
    int max,
  ) {
    final v = d[key];
    if (v is! String || v.trim().isEmpty) {
      throw LedgerRuleError('Enter the $what.');
    }
    if (v.length > max) {
      throw LedgerRuleError('The $what is too long (at most $max characters).');
    }
    return v;
  }

  static String _checkName(Object? v) {
    if (v is! String || v.trim().isEmpty) {
      throw const LedgerRuleError('Every member needs a name.');
    }
    if (v.length > maxNameLength) {
      throw LedgerRuleError(
        '"$v" is too long (at most $maxNameLength characters).',
      );
    }
    return v;
  }

  static int _amount(Map<String, Object?> d, String key, String what) {
    final v = d[key];
    if (v is! int || v <= 0) {
      throw LedgerRuleError('Enter the $what as an amount above zero.');
    }
    if (v > maxAmountCentavos) {
      throw LedgerRuleError(
        'The $what cannot be more than ${formatPeso(maxAmountCentavos)}.',
      );
    }
    return v;
  }

  int _cycle(Map<String, Object?> d, String key) {
    final v = d[key];
    if (v is! int || v < 1 || v > cycles) {
      throw LedgerRuleError('There is no cycle $v; the circle has $cycles.');
    }
    return v;
  }

  String _memberId(Map<String, Object?> d) {
    final v = d['member'];
    if (v is! String || !_members.any((m) => m.id == v)) {
      throw const LedgerRuleError('That member is not in this circle.');
    }
    return v;
  }
}

/// A circle as the app holds it: an id, its ledger, and the state the ledger
/// produces.
class Circle {
  Circle._(this.id, this.ledger, this.state, this.brokenAt);

  /// Unique on this phone only.
  final String id;
  final Ledger ledger;
  final CircleState state;

  /// The number of the first entry that fails the hash check, or null when
  /// the whole chain verifies. A circle with a broken chain is shown but
  /// accepts no new entries.
  final int? brokenAt;

  /// Starts a circle. Throws [LedgerRuleError] if the setup is not valid.
  static Circle create(String id, CircleSetup setup, DateTime at) {
    final ledger = Ledger.empty.append(
      EntryType.circleCreated,
      setup.toData(),
      at,
    );
    return Circle._(id, ledger, CircleState.fold(ledger.entries), null);
  }

  /// A new circle with one more entry — the only way anything changes.
  /// Throws [LedgerRuleError] if the entry breaks a rule; nothing is written.
  Circle append(EntryType type, Map<String, Object?> data, DateTime at) {
    if (brokenAt != null) {
      throw LedgerRuleError(
        'This ledger failed its check at entry #$brokenAt, so nothing more '
        'can be added to it.',
      );
    }
    final next = ledger.append(type, data, at);
    return Circle._(id, next, CircleState.fold(next.entries), null);
  }

  // ---- the entries the screens write -------------------------------------

  Circle recordContribution({
    required int cycle,
    required String memberId,
    required int amount,
    required String method,
    String reference = '',
    required DateTime at,
  }) => append(EntryType.contributionPaid, <String, Object?>{
    'cycle': cycle,
    'member': memberId,
    'amount': amount,
    'method': method,
    if (reference.trim().isNotEmpty) 'ref': reference.trim(),
  }, at);

  /// Releases the pot of [cycle] to whoever holds that turn, recording how
  /// much of it was still uncollected at that moment.
  Circle releasePayout(int cycle, DateTime at) {
    if (cycle < 1 || cycle > state.cycles) {
      throw LedgerRuleError('There is no cycle $cycle.');
    }
    return append(EntryType.payoutReleased, <String, Object?>{
      'cycle': cycle,
      'member': state.recipient(cycle).id,
      'amount': state.pot,
      'short': state.pot - state.collected(cycle),
    }, at);
  }

  Circle voidEntry(int seq, String reason, DateTime at) => append(
    EntryType.entryVoided,
    <String, Object?>{'entry': seq, 'reason': reason.trim()},
    at,
  );

  Circle swapTurns(int a, int b, DateTime at) =>
      append(EntryType.turnsSwapped, <String, Object?>{'a': a, 'b': b}, at);

  Circle renameMember(String memberId, String name, DateTime at) {
    if (!state.members.any((m) => m.id == memberId)) {
      throw const LedgerRuleError('That member is not in this circle.');
    }
    return append(EntryType.memberRenamed, <String, Object?>{
      'member': memberId,
      'name': name.trim(),
      'was': state.member(memberId).name,
    }, at);
  }

  // ---- storage -----------------------------------------------------------

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'entries': ledger.toJson(),
  };

  /// Reads a stored circle. Throws [FormatException] if it is not shaped like
  /// one and [LedgerRuleError] if its entries break the circle's rules. A
  /// broken hash chain does not throw: it is reported in [brokenAt].
  static Circle fromJson(Object? json) {
    if (json is! Map || json['id'] is! String) {
      throw const FormatException('Circle is not an object with an id');
    }
    final ledger = Ledger.fromJson(json['entries']);
    return Circle._(
      json['id'] as String,
      ledger,
      CircleState.fold(ledger.entries),
      ledger.firstBrokenSeq(),
    );
  }
}
