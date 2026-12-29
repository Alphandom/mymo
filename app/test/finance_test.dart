import 'package:flutter_test/flutter_test.dart';
import 'package:mymo/finance.dart';

void main() {
  test('convierte entre tasa efectiva anual y mensual', () {
    expect(monthlyBpFromEa(1200), 95); // 12 % EA ≈ 0,95 % mensual
    expect(eaBpFromMonthly(100), 1268); // 1 % mensual = 12,68 % EA
    expect(eaBpFromMonthly(200), 2682);
    expect(monthlyBpFromEa(0), 0);
  });

  test('suma meses sin desbordar el fin de mes', () {
    expect(addMonths(DateTime(2027, 1, 31), 1), DateTime(2027, 2, 28));
    expect(addMonths(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29));
    expect(addMonths(DateTime(2026, 12, 23), 6), DateTime(2027, 6, 23));
    expect(addMonths(DateTime(2026, 11, 30), 3), DateTime(2027, 2, 28));
  });

  test('cuenta días sin depender del horario de verano', () {
    expect(daysBetween(DateTime(2027, 1, 1), DateTime(2028, 1, 1)), 365);
    expect(daysBetween(DateTime(2027, 3, 1), DateTime(2027, 4, 1)), 31);
  });

  test('interés compuesto con base 365', () {
    // 10.000.000 al 12 % EA por un año exacto = 1.200.000.
    expect(interestCents(1000000000, 1200, 365), 120000000);
    // Medio año: 10M × (1,12^0,5 − 1) ≈ 583.005,25
    expect(interestCents(1000000000, 1200, 182), closeTo(58124000, 50000));
    expect(interestCents(1000000000, 1200, 0), 0);
  });

  test('formatea la tasa', () {
    expect(formatRate(1250), '12,5 %');
    expect(formatRate(1080), '10,8 %');
    expect(formatRate(95), '0,95 %');
    expect(formatRate(1200), '12 %');
  });
}
