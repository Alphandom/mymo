/// Cálculos de tasas. Las tasas se guardan como enteros en centésimas de
/// punto porcentual (12,5 % → 1250), igual que los montos en centavos.
library;

import 'dart:math';

import 'money.dart';

/// Tasa mensual equivalente a una tasa efectiva anual.
double monthlyRate(int eaBp) => pow(1 + eaBp / 10000, 1 / 12) - 1.0;

int monthlyBpFromEa(int eaBp) => (monthlyRate(eaBp) * 10000).round();

int eaBpFromMonthly(int monthlyBp) =>
    ((pow(1 + monthlyBp / 10000, 12) - 1) * 10000).round();

/// "12,5 %", "10,8 %", "12 %"
String formatRate(int bp) {
  final text = formatNumber(bp);
  return '${text.contains(',') && text.endsWith('0') ? text.substring(0, text.length - 1) : text} %';
}

/// Suma meses sin desbordar: 31 de enero + 1 mes = 28 o 29 de febrero.
DateTime addMonths(DateTime day, int months) {
  final first = DateTime(day.year, day.month + months);
  final lastDay = DateTime(first.year, first.month + 1, 0).day;
  return DateTime(first.year, first.month, min(day.day, lastDay));
}

/// Días de calendario entre dos fechas, sin afectarse por zonas horarias.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Interés compuesto con tasa efectiva anual sobre [days] días (base 365).
/// Es una estimación: cada banco tiene su convención y retiene impuestos.
int interestCents(int principalCents, int eaBp, int days) => days <= 0
    ? 0
    : (principalCents * (pow(1 + eaBp / 10000, days / 365) - 1)).round();
