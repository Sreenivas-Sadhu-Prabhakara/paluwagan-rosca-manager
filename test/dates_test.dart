import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/domain/dates.dart';

void main() {
  DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);
  List<String> schedule(DateTime start, Frequency f, int n) => <String>[
    for (var c = 1; c <= n; c++) isoDate(dueDate(start, f, c)),
  ];

  test('weekly and biweekly step by 7 and 14 days across a year end', () {
    expect(schedule(d(2026, 12, 18), Frequency.weekly, 4), <String>[
      '2026-12-18',
      '2026-12-25',
      '2027-01-01',
      '2027-01-08',
    ]);
    expect(schedule(d(2026, 12, 18), Frequency.biweekly, 3), <String>[
      '2026-12-18',
      '2027-01-01',
      '2027-01-15',
    ]);
  });

  test('monthly keeps the day, and the 31st clamps without drifting', () {
    expect(schedule(d(2026, 11, 5), Frequency.monthly, 3), <String>[
      '2026-11-05',
      '2026-12-05',
      '2027-01-05',
    ]);
    expect(schedule(d(2027, 1, 31), Frequency.monthly, 4), <String>[
      '2027-01-31',
      '2027-02-28',
      '2027-03-31',
      '2027-04-30',
    ]);
    // Leap year: 2028 has a 29 February.
    expect(
      isoDate(dueDate(d(2028, 1, 31), Frequency.monthly, 2)),
      '2028-02-29',
    );
  });

  test('kinsenas falls on the 15th and the last day of each month', () {
    expect(schedule(d(2027, 1, 15), Frequency.kinsenas, 5), <String>[
      '2027-01-15',
      '2027-01-31',
      '2027-02-15',
      '2027-02-28',
      '2027-03-15',
    ]);
  });

  test('kinsenas starts at the first payday on or after the start date', () {
    expect(
      isoDate(dueDate(d(2026, 12, 1), Frequency.kinsenas, 1)),
      '2026-12-15',
    );
    expect(
      isoDate(dueDate(d(2026, 12, 16), Frequency.kinsenas, 1)),
      '2026-12-31',
    );
    expect(
      isoDate(dueDate(d(2026, 12, 31), Frequency.kinsenas, 1)),
      '2026-12-31',
    );
    expect(
      isoDate(dueDate(d(2026, 12, 16), Frequency.kinsenas, 2)),
      '2027-01-15',
    );
  });

  test('parseIsoDate accepts real dates only', () {
    expect(parseIsoDate('2026-12-15'), d(2026, 12, 15));
    expect(parseIsoDate('2028-02-29'), d(2028, 2, 29));
    for (final bad in <Object?>[
      '2027-02-29',
      '2026-13-01',
      '2026-1-5',
      '15/12/2026',
      '',
      null,
      20261215,
    ]) {
      expect(parseIsoDate(bad), isNull, reason: '$bad');
    }
  });

  test('dateOnly drops the time and formatDate reads naturally', () {
    expect(dateOnly(DateTime(2026, 12, 15, 23, 59)), d(2026, 12, 15));
    expect(formatDate(d(2026, 12, 5)), 'Dec 5, 2026');
  });

  test('every frequency code round-trips and unknown codes are refused', () {
    for (final f in Frequency.values) {
      expect(Frequency.fromCode(f.code), f);
    }
    expect(Frequency.fromCode('daily'), isNull);
  });
}
