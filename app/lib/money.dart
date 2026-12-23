/// Dinero siempre como enteros en centavos. Nunca usar double para montos.
library;

enum Currency {
  cop('COP', r'$'),
  usd('USD', r'US$'),
  eur('EUR', '€');

  const Currency(this.code, this.symbol);

  final String code;
  final String symbol;
}

/// Tope de 999.999.999.999,99 para que sumas y conversiones quepan en 64 bits.
const maxCents = 99999999999999;

/// Interpreta lo que se escribe a mano y devuelve centavos, o null si no es
/// un monto válido.
///
/// Acepta los dos estilos: "25.000", "25.000,50", "12.99" y "1,234.56".
/// Un solo separador seguido de exactamente tres cifras se toma como miles.
int? parseCents(String input) {
  final text = input.replaceAll(RegExp(r'[\s$€]'), '');
  if (!RegExp(r'^\d[\d.,]*$').hasMatch(text)) return null;

  final lastSeparator = text.lastIndexOf(RegExp('[.,]'));
  var whole = text;
  var decimals = '';
  if (lastSeparator >= 0) {
    final separator = text[lastSeparator];
    final other = separator == '.' ? ',' : '.';
    final tail = text.substring(lastSeparator + 1);
    final isDecimal =
        text.contains(other) ||
        (separator.allMatches(text).length == 1 && tail.length != 3);
    if (isDecimal) {
      if (tail.isEmpty || tail.length > 2) return null;
      whole = text.substring(0, lastSeparator);
      decimals = tail;
    }
    // Lo que quede en la parte entera debe estar bien agrupado en miles.
    if (whole.contains(RegExp('[.,]')) &&
        !RegExp(r'^[1-9]\d{0,2}(\.\d{3})+$|^[1-9]\d{0,2}(,\d{3})+$')
            .hasMatch(whole)) {
      return null;
    }
    whole = whole.replaceAll(RegExp('[.,]'), '');
  }

  final cents = int.tryParse('$whole${decimals.padRight(2, '0')}');
  return cents == null || cents > maxCents ? null : cents;
}

/// "25.000" o "25.000,50" (sin símbolo).
String formatNumber(int cents) {
  final absolute = cents.abs();
  final whole = (absolute ~/ 100).toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]}.',
  );
  final rest = absolute % 100;
  final decimals = rest == 0 ? '' : ',${rest.toString().padLeft(2, '0')}';
  return '${cents < 0 ? '-' : ''}$whole$decimals';
}

String formatMoney(int cents, [Currency currency = Currency.cop]) =>
    '${cents < 0 ? '-' : ''}${currency.symbol} ${formatNumber(cents.abs())}';

/// Formato neutro para CSV: "25000.50".
String plainNumber(int cents) =>
    '${cents < 0 ? '-' : ''}${cents.abs() ~/ 100}.'
    '${(cents.abs() % 100).toString().padLeft(2, '0')}';

/// Convierte a centavos de COP. [rateCents] son centavos de COP por cada
/// unidad de la moneda original. Devuelve null si el resultado excede el tope.
int? toCopCents(int amountCents, int rateCents) {
  final result =
      (BigInt.from(amountCents) * BigInt.from(rateCents) + BigInt.from(50)) ~/
      BigInt.from(100);
  return result > BigInt.from(maxCents) ? null : result.toInt();
}
