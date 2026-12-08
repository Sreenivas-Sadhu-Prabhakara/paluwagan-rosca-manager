/// Calendar dates for the collection schedule.
///
/// A due date is a day on the calendar, not a moment, so every date here is a
/// `DateTime.utc(y, m, d)` at midnight: adding days can never be bent by a
/// time zone or a clock change.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// How often the circle collects.
enum Frequency {
  weekly('weekly', 'Every week', 'linggo-linggo'),
  biweekly('biweekly', 'Every two weeks', 'kada dalawang linggo'),

  /// The 15th and the last day of each month — the usual paydays.
  kinsenas('kinsenas', 'Kinsenas (15th and end of month)', 'kada kinsenas'),
  monthly('monthly', 'Every month', 'buwan-buwan');

  const Frequency(this.code, this.label, this.tagalog);

  /// The value written to the ledger. Never change one that has shipped.
  final String code;
  final String label;
  final String tagalog;

  static Frequency? fromCode(Object? code) {
    for (final f in Frequency.values) {
      if (f.code == code) return f;
    }
    return null;
  }
}

/// Strips the time of day and the time zone from [d].
DateTime dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

/// `2026-12-15`, the form written to the ledger.
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

final RegExp _isoShape = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Reads `YYYY-MM-DD`. Returns null for anything else, including dates that
/// do not exist such as `2026-02-30`.
DateTime? parseIsoDate(Object? value) {
  if (value is! String) return null;
  final m = _isoShape.firstMatch(value);
  if (m == null) return null;
  final y = int.parse(m.group(1)!);
  final mo = int.parse(m.group(2)!);
  final d = int.parse(m.group(3)!);
  if (mo < 1 || mo > 12 || d < 1 || d > daysInMonth(y, mo)) return null;
  return DateTime.utc(y, mo, d);
}

const List<String> _months = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// `Dec 15, 2026`.
String formatDate(DateTime d) => '${_months[d.month - 1]} ${d.day}, ${d.year}';

/// The due date of collection number [cycle] (1-based) for a circle that
/// starts on [start].
///
/// - weekly / biweekly: every 7 or 14 days from the start date.
/// - monthly: the same day each month; a start on the 31st falls on the last
///   day of shorter months and returns to the 31st afterwards.
/// - kinsenas: the 15th and the last day of each month, beginning with the
///   first of those on or after the start date.
DateTime dueDate(DateTime start, Frequency frequency, int cycle) {
  assert(cycle >= 1);
  final s = dateOnly(start);
  final n = cycle - 1;
  switch (frequency) {
    case Frequency.weekly:
      return s.add(Duration(days: 7 * n));
    case Frequency.biweekly:
      return s.add(Duration(days: 14 * n));
    case Frequency.monthly:
      final index = s.year * 12 + (s.month - 1) + n;
      final year = index ~/ 12;
      final month = index % 12 + 1;
      final last = daysInMonth(year, month);
      return DateTime.utc(year, month, s.day > last ? last : s.day);
    case Frequency.kinsenas:
      // Half-months are numbered 0, 1, 2 … from year 0: even = the 15th,
      // odd = the last day.
      final firstHalf = s.day <= 15 ? 0 : 1;
      final index = (s.year * 12 + (s.month - 1)) * 2 + firstHalf + n;
      final year = index ~/ 24;
      final month = (index ~/ 2) % 12 + 1;
      return DateTime.utc(
        year,
        month,
        index.isEven ? 15 : daysInMonth(year, month),
      );
  }
}
