import 'package:flutter_test/flutter_test.dart';
import 'package:mymo/money.dart';

void main() {
  test('interpreta montos en formato colombiano e inglés', () {
    const cases = {
      '25000': 2500000,
      '25.000': 2500000,
      r'$ 25.000,50': 2500050,
      '1.250.000': 125000000,
      '1,250,000': 125000000,
      '12.99': 1299,
      '12,9': 1290,
      '1,234.56': 123456,
      '0,50': 50,
      '4.123,45': 412345,
    };
    cases.forEach(
      (text, cents) => expect(parseCents(text), cents, reason: text),
    );
  });

  test('rechaza montos ambiguos o inválidos', () {
    for (final text in [
      '',
      'abc',
      '-5',
      '1.2.3',
      '12,',
      '1,2345',
      '0.500',
      '1.23,456',
      '12.34.567',
      '9999999999999999999',
    ]) {
      expect(parseCents(text), isNull, reason: text);
    }
  });

  test('formatea', () {
    expect(formatMoney(2500000), r'$ 25.000');
    expect(formatMoney(-123456789), r'-$ 1.234.567,89');
    expect(formatMoney(1299, Currency.usd), r'US$ 12,99');
    expect(plainNumber(-5), '-0.05');
  });

  test('lo formateado se puede volver a interpretar', () {
    for (final cents in [1, 99, 100, 1299, 100000, 2500050, maxCents]) {
      expect(parseCents(formatNumber(cents)), cents);
    }
  });

  test('convierte a COP redondeando al centavo', () {
    expect(toCopCents(1299, 412345), 5356362); // 12,99 × 4.123,45 = 53.563,6155
    expect(toCopCents(maxCents, 412345), isNull);
  });
}
