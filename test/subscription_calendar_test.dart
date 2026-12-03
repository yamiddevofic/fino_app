import 'package:fino_app/models/subscription.dart';
import 'package:fino_app/provider/subscription_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 2);
  Subscription sub(
    String name,
    DateTime next, {
    BillingCycle cycle = BillingCycle.monthly,
    int? day,
    bool active = true,
  }) => Subscription(
    id: name,
    name: name,
    amount: 10000,
    cycle: cycle,
    nextCharge: next,
    billingDay: day,
    active: active,
  );
  List<(String, DateTime, ChargeStatus)> month(
    List<Subscription> subs,
    int year,
    int month,
  ) => [
    for (final c in chargesInMonth(subs, DateTime(year, month), now: now))
      (c.subscription.name, c.date, c.status),
  ];

  test('marca cada cobro como pagado, vencido o por venir', () {
    final subs = [
      // Ya se pagó la de diciembre: la próxima es en enero.
      sub('Spotify', DateTime(2027, 1, 5)),
      sub('Netflix', DateTime(2026, 12, 10)),
      // No se ha pagado la de noviembre.
      sub('Gimnasio', DateTime(2026, 11, 28)),
      sub('Pausada', DateTime(2026, 12, 15), active: false),
    ];
    expect(month(subs, 2026, 12), [
      ('Spotify', DateTime(2026, 12, 5), ChargeStatus.paid),
      ('Netflix', DateTime(2026, 12, 10), ChargeStatus.upcoming),
      ('Gimnasio', DateTime(2026, 12, 28), ChargeStatus.upcoming),
    ]);
    expect(
      month(subs, 2026, 11),
      contains(('Gimnasio', DateTime(2026, 11, 28), ChargeStatus.overdue)),
    );
    expect(month(subs, 2027, 1).length, 3);
  });

  test('las trimestrales y anuales solo salen en sus meses', () {
    final subs = [
      sub('Gemini', DateTime(2027, 2, 5), cycle: BillingCycle.quarterly),
      sub('Dominio', DateTime(2027, 6, 1), cycle: BillingCycle.yearly),
    ];
    expect(month(subs, 2026, 11).map((c) => c.$1), ['Gemini']);
    expect(month(subs, 2026, 12), isEmpty);
    expect(month(subs, 2027, 2).map((c) => c.$1), ['Gemini']);
    expect(month(subs, 2027, 3), isEmpty);
    expect(month(subs, 2027, 5).map((c) => c.$1), ['Gemini']);
    expect(month(subs, 2027, 6).map((c) => c.$1), ['Dominio']);
  });

  test('el día 31 se recorta en los meses cortos', () {
    final subs = [sub('Arriendo', DateTime(2027, 1, 31), day: 31)];
    expect(month(subs, 2027, 2).single.$2, DateTime(2027, 2, 28));
    expect(month(subs, 2027, 3).single.$2, DateTime(2027, 3, 31));
  });
}
