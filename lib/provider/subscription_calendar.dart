import 'package:fino_app/models/subscription.dart';

/// Cómo está un cobro del calendario.
enum ChargeStatus {
  /// Ya pasó y se registró: el próximo cobro de la suscripción es posterior.
  paid,

  /// Ya pasó y no se ha registrado el pago.
  overdue,

  /// Hoy o más adelante.
  upcoming,
}

/// Un cobro de una suscripción en una fecha.
typedef CalendarCharge = ({
  Subscription subscription,
  DateTime date,
  ChargeStatus status,
});

DateTime _onDay(int year, int month, int day) {
  final lastDay = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, day.clamp(1, lastDay));
}

/// Cobros de las suscripciones activas de [subscriptions] en el mes de
/// [month], ordenados por fecha y nombre. Cada una se cobra en su día del
/// mes, cada [BillingCycle.months] meses contados desde su próximo cobro:
/// una trimestral solo aparece en los meses que le tocan.
List<CalendarCharge> chargesInMonth(
  Iterable<Subscription> subscriptions,
  DateTime month, {
  required DateTime now,
}) {
  final today = DateTime(now.year, now.month, now.day);
  final index = month.year * 12 + month.month - 1;
  final charges = <CalendarCharge>[];
  for (final s in subscriptions) {
    if (!s.active) continue;
    final next = s.nextCharge;
    final offset = index - (next.year * 12 + next.month - 1);
    if (offset % s.cycle.months != 0) continue;
    final date = _onDay(month.year, month.month, s.chargeDay);
    final due = DateTime(next.year, next.month, next.day);
    charges.add((
      subscription: s,
      date: date,
      status: date.isBefore(due)
          ? ChargeStatus.paid
          : date.isBefore(today)
          ? ChargeStatus.overdue
          : ChargeStatus.upcoming,
    ));
  }
  return charges..sort((a, b) {
    final byDate = a.date.compareTo(b.date);
    return byDate != 0
        ? byDate
        : a.subscription.name.compareTo(b.subscription.name);
  });
}
