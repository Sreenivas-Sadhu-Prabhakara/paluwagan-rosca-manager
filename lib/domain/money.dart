/// Money for the paluwagan book.
///
/// Every amount is a whole number of **centavos** in an `int`. Integers, not
/// `double`, so a pot of many contributions always adds up to the centavo.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// The largest single amount the app accepts: ₱10,000,000.00. A typo guard,
/// not a legal limit.
const int maxAmountCentavos = 1000000000;

/// Formats centavos as pesos: `₱1,000`, `₱1,234.50`, `-₱50`.
///
/// Centavos are shown only when there are some, because a paluwagan hulog is
/// almost always a round peso figure and `₱500` reads faster than `₱500.00`.
String formatPeso(int centavos) {
  final negative = centavos < 0;
  final abs = centavos.abs();
  final pesos = (abs ~/ 100).toString();
  final cents = abs % 100;

  final grouped = StringBuffer();
  for (var i = 0; i < pesos.length; i++) {
    if (i > 0 && (pesos.length - i) % 3 == 0) grouped.write(',');
    grouped.write(pesos[i]);
  }
  final tail = cents == 0 ? '' : '.${cents.toString().padLeft(2, '0')}';
  return '${negative ? '-' : ''}₱$grouped$tail';
}

final RegExp _amountShape = RegExp(r'^\d+(\.\d{1,2})?$');

/// Reads a typed peso amount into centavos, or returns null if it is not one.
///
/// Accepts `500`, `1,000`, `1000.5`, `₱1,000.50`, `P500`, `PHP 500`. Rejects
/// zero, negatives, more than two decimals, anything above
/// [maxAmountCentavos] and anything that is not plainly a number — a
/// mis-typed amount must fail loudly rather than be guessed at.
int? parsePeso(String input) {
  var s = input.trim().toLowerCase();
  for (final marker in const ['₱', 'php', 'p']) {
    if (s.startsWith(marker)) {
      s = s.substring(marker.length).trim();
      break;
    }
  }
  s = s.replaceAll(',', '');
  if (!_amountShape.hasMatch(s)) return null;

  final parts = s.split('.');
  if (parts[0].length > 9) return null;
  final pesos = int.parse(parts[0]);
  final cents = parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0'));
  final total = pesos * 100 + cents;
  if (total <= 0 || total > maxAmountCentavos) return null;
  return total;
}
