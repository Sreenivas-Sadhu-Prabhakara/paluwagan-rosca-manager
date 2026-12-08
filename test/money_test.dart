import 'package:flutter_test/flutter_test.dart';
import 'package:paluwagan/domain/money.dart';

void main() {
  test('formatPeso groups thousands and shows centavos only when present', () {
    const cases = <int, String>{
      0: '₱0',
      5: '₱0.05',
      50000: '₱500',
      100000: '₱1,000',
      123450: '₱1,234.50',
      100000000: '₱1,000,000',
      -5000: '-₱50',
    };
    cases.forEach((centavos, text) => expect(formatPeso(centavos), text));
  });

  test('parsePeso reads the ways people type an amount', () {
    const cases = <String, int>{
      '500': 50000,
      ' 1,000 ': 100000,
      '1000.5': 100050,
      '1000.50': 100050,
      '₱1,000.50': 100050,
      'P500': 50000,
      'php 500': 50000,
      '0.01': 1,
      '10000000': maxAmountCentavos,
    };
    cases.forEach(
      (text, centavos) => expect(parsePeso(text), centavos, reason: text),
    );
  });

  test('parsePeso refuses anything that is not plainly an amount', () {
    for (final bad in <String>[
      '',
      '0',
      '0.00',
      '-500',
      '1.234',
      'five hundred',
      '500 pesos',
      '1e3',
      '5..0',
      '.50',
      '10000000.01',
      '99999999999999999999',
    ]) {
      expect(parsePeso(bad), isNull, reason: bad);
    }
  });

  test('a formatted amount parses back to itself', () {
    for (final c in <int>[1, 99, 100, 123456, 50000, maxAmountCentavos]) {
      expect(parsePeso(formatPeso(c)), c);
    }
  });
}
