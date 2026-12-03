import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/subscription.dart';
import 'package:fino_app/provider/category_provider.dart';

/// Monto mínimo de un cobro para considerarlo una suscripción.
const minSubscriptionCharge = 2000.0;

/// Días que se revisan hacia atrás: algo más de un año, para ver dos cobros
/// de una suscripción anual.
const _lookbackDays = 400;

/// Largo de cada ciclo en días y cuánto se puede correr un cobro (pagos o
/// registros hechos unos días antes o después).
const _cycleDays = {
  BillingCycle.monthly: 30.44,
  BillingCycle.quarterly: 91.31,
  BillingCycle.yearly: 365.25,
};
const _toleranceDays = {
  BillingCycle.monthly: 5,
  BillingCycle.quarterly: 10,
  BillingCycle.yearly: 15,
};

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Fecha con el día [day] en el mes [month] de [year], recortado al último
/// día de ese mes.
DateTime _onDay(int year, int month, int day) {
  final lastDay = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, day.clamp(1, lastDay));
}

/// Cobro que sigue a un pago hecho en [paid]: el pago cubre el cobro de [s]
/// más cercano a esa fecha, y el siguiente llega un ciclo después.
DateTime chargeAfterPayment(Subscription s, DateTime paid) {
  final day = _day(paid);
  var covered = _onDay(day.year, day.month, s.chargeDay);
  for (final shift in [-1, 1]) {
    final other = _onDay(day.year, day.month + shift, s.chargeDay);
    if (other.difference(day).inDays.abs() <
        covered.difference(day).inDays.abs()) {
      covered = other;
    }
  }
  return _onDay(covered.year, covered.month + s.cycle.months, s.chargeDay);
}

/// Ciclo en que se repiten las fechas [dates] (ordenadas), o `null`. Se
/// admiten meses sin registrar (un salto de dos ciclos), pero no cobros más
/// seguidos que el ciclo.
BillingCycle? _cycleOf(List<DateTime> dates) {
  final gaps = [
    for (var i = 1; i < dates.length; i++)
      dates[i].difference(dates[i - 1]).inDays,
  ];
  for (final cycle in BillingCycle.values) {
    final days = _cycleDays[cycle]!, tolerance = _toleranceDays[cycle]!;
    var exact = 0, skipped = 0;
    var fits = true;
    for (final gap in gaps) {
      final n = (gap / days).round();
      if (n < 1 || (gap - n * days).abs() > tolerance * n) {
        fits = false;
        break;
      }
      n == 1 ? exact++ : skipped++;
    }
    if (fits && exact > 0 && exact >= skipped) return cycle;
  }
  return null;
}

/// Categorías de gasto que el usuario usa para sus suscripciones.
final _subscriptionCategory = RegExp(r'suscrip|subscri|membres|streaming');

/// Servicios que casi siempre se cobran por suscripción, y palabras del
/// nombre que lo dicen.
final _subscriptionName = RegExp(
  r'\b(netflix|spotify|deezer|disney|hbo|prime video|amazon prime|'
  r'youtube premium|youtube music|apple music|apple tv|icloud|google one|'
  r'gemini|chatgpt|claude|copilot|midjourney|capcut|canva|adobe|'
  r'microsoft 365|office 365|game pass|playstation plus|ps plus|'
  r'crunchyroll|paramount|mubi|vix|duolingo|dropbox|notion|'
  r'suscripcion|membresia|mensualidad)\b',
);

/// Pagos por uso: créditos, tokens o recargas. Aunque estén en la categoría
/// de suscripciones no se cobran solos cada ciclo, así que piden los mismos
/// cobros regulares que cualquier gasto.
final payPerUseWords = RegExp(
  r'\b(creditos?|tokens?|recargas?|recargue|saldo|top ?up|por uso)\b',
);

/// Si [category] es una categoría de suscripciones.
bool isSubscriptionCategory(String? category) =>
    _subscriptionCategory.hasMatch(categoryKey(category ?? ''));

/// Ciclo que dice el nombre ("x3 meses", "anual"), o `null`.
BillingCycle? _cycleInName(String key) {
  if (RegExp(r'\b(anual|ano|12 meses|x12)\b').hasMatch(key)) {
    return BillingCycle.yearly;
  }
  if (RegExp(r'\b(trimestral|3 meses|x3)\b').hasMatch(key)) {
    return BillingCycle.quarterly;
  }
  return null;
}

BillingCycle? _cycleOfCharges(List<Expense> charges) => charges.length < 2
    ? null
    : _cycleOf([for (final c in charges) _day(c.date!)]);

/// Los cobros de [charges] cercanos al mayor: el precio de la suscripción.
List<Expense> _mainCharges(List<Expense> charges) {
  final top = charges.map((c) => c.amount).reduce((a, b) => a > b ? a : b);
  return [
    for (final c in charges)
      if (c.amount >= top * _paymentShare) c,
  ];
}

/// Parte del precio que debe tener un gasto para contar como el cobro de la
/// suscripción, y no como una compra suelta con el mismo nombre.
const _paymentShare = .75;

/// Suscripciones que se ven en los gastos: un mismo nombre que se cobra
/// cada mes, trimestre o año con un monto parecido y que sigue vigente.
///
/// Una mensual pide tres cobros, o dos con el mismo monto; una trimestral o
/// anual, dos. Basta un cobro si el gasto está en una categoría de
/// suscripciones o es un servicio conocido (Netflix, Spotify...): entonces
/// el ciclo sale de las fechas, del nombre o es mensual. Los nombres de [skip] (con [categoryKey]) no se revisan: son
/// las suscripciones guardadas y las que el usuario quitó.
List<Subscription> detectSubscriptions(
  Iterable<Expense> expenses, {
  required DateTime now,
  Set<String> skip = const {},
}) {
  final today = _day(now);
  final from = today.subtract(const Duration(days: _lookbackDays));
  final groups = <String, List<Expense>>{};
  for (final e in expenses) {
    final date = e.date;
    if (date == null || date.isAfter(now) || date.isBefore(from)) continue;
    if (e.amount < minSubscriptionCharge || e.pricePending) continue;
    final key = categoryKey(e.name);
    if (key.isEmpty || skip.contains(key)) continue;
    groups.putIfAbsent(key, () => []).add(e);
  }

  final found = <Subscription>[];
  for (final MapEntry(:key, value: group) in groups.entries) {
    var charges = group;
    final hinted =
        !payPerUseWords.hasMatch(key) &&
        (_subscriptionName.hasMatch(key) ||
            charges.any((c) => isSubscriptionCategory(c.category)));
    if (charges.length < 2 && !hinted) continue;
    charges.sort((a, b) => a.date!.compareTo(b.date!));
    var cycle = _cycleOfCharges(charges);
    if (hinted && cycle == null && charges.length > 1) {
      // Cobros sin ciclo: la suscripción es el mayor y los menores son
      // compras sueltas con el mismo nombre (un alquiler, un extra).
      charges = _mainCharges(charges);
      cycle = _cycleOfCharges(charges);
    }
    final last = charges.last;
    if (hinted) {
      cycle ??= _cycleInName(key) ?? BillingCycle.monthly;
    } else {
      if (cycle == null) continue;
      // El precio puede subir un poco, pero no variar como un mercado.
      if (charges.any(
        (c) => (c.amount - last.amount).abs() > last.amount * .25,
      )) {
        continue;
      }
      final sameAmount = charges.every(
        (c) => (c.amount - last.amount).abs() <= last.amount * .02,
      );
      if (cycle == BillingCycle.monthly && charges.length < 3 && !sameAmount) {
        continue;
      }
    }

    // Si dejó de aparecer, se canceló.
    final lastDate = _day(last.date!);
    final idle = today.difference(lastDate).inDays;
    if (idle > _cycleDays[cycle]! * 1.5 + _toleranceDays[cycle]!) continue;

    found.add(
      Subscription(
        id: 'auto:$key',
        name: last.name.trim(),
        amount: last.amount,
        cycle: cycle,
        nextCharge: _onDay(
          lastDate.year,
          lastDate.month + cycle.months,
          lastDate.day,
        ),
        billingDay: lastDate.day,
        category: last.category,
        detectedCharges: charges.length,
      ),
    );
  }
  return found;
}

/// [s] con el próximo cobro al día según los gastos con su nombre: si el
/// usuario registró el pago en Gastos, el cobro ya pasó al siguiente. Un
/// gasto mucho menor que el precio es una compra suelta, no el pago.
Subscription withPayments(
  Subscription s,
  Iterable<Expense> expenses,
  DateTime now,
) {
  final key = categoryKey(s.name);
  DateTime? lastPaid;
  for (final e in expenses) {
    final date = e.date;
    if (date == null || date.isAfter(now)) continue;
    if (categoryKey(e.name) != key) continue;
    if (e.amount < s.amount * _paymentShare) continue;
    if (lastPaid == null || date.isAfter(lastPaid)) lastPaid = date;
  }
  if (lastPaid == null) return s;
  final next = chargeAfterPayment(s, lastPaid);
  return next.isAfter(s.nextCharge) ? s.copyWith(nextCharge: next) : s;
}
