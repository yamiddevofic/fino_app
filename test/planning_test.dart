import 'dart:convert';
import 'dart:io';

import 'package:fino_app/main.dart';
import 'package:fino_app/models/budget.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/subscription.dart';
import 'package:fino_app/provider/backup.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/buy_provider.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/debts_provider.dart';
import 'package:fino_app/provider/expenses_provider.dart';
import 'package:fino_app/provider/incomes_provider.dart';
import 'package:fino_app/provider/subscription_detector.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/provider/sync_outbox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

Subscription sub({
  String id = 'netflix',
  double amount = 45000,
  BillingCycle cycle = BillingCycle.monthly,
  required DateTime next,
  int? day,
  bool active = true,
}) => Subscription(
  id: id,
  name: id,
  amount: amount,
  cycle: cycle,
  nextCharge: next,
  billingDay: day,
  active: active,
);

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('fino_planning_test_');
    Hive.init(tempDir.path);
    registerAdapters();
  });

  setUp(openBoxes);

  tearDown(() => Hive.deleteFromDisk());

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('Subscription', () {
    test('el cobro siguiente conserva el día aunque un mes sea más corto', () {
      var s = sub(next: DateTime(2026, 1, 31), day: 31);
      s = s.copyWith(nextCharge: s.followingCharge);
      expect(s.nextCharge, DateTime(2026, 2, 28));
      s = s.copyWith(nextCharge: s.followingCharge);
      expect(s.nextCharge, DateTime(2026, 3, 31));

      final yearly = sub(
        next: DateTime(2026, 12, 15),
        cycle: BillingCycle.yearly,
      );
      expect(yearly.followingCharge, DateTime(2027, 12, 15));
    });

    test('costo mensual y días hasta el cobro', () {
      expect(
        sub(
          next: DateTime(2026),
          amount: 120000,
          cycle: BillingCycle.yearly,
        ).monthlyCost,
        10000,
      );
      expect(
        sub(
          next: DateTime(2026),
          amount: 30000,
          cycle: BillingCycle.quarterly,
        ).monthlyCost,
        10000,
      );
      final s = sub(next: DateTime(2026, 12, 5));
      expect(s.daysUntil(DateTime(2026, 12, 2, 18)), 3);
      expect(s.daysUntil(DateTime(2026, 12, 7)), -2);
    });

    test('el JSON va y vuelve; un JSON incompleto se descarta', () {
      final s = sub(next: DateTime(2026, 12, 5), day: 5);
      final back = Subscription.fromJson(s.id, s.toJson())!;
      expect(back.toJson(), s.toJson());
      expect(Subscription.fromJson('x', {'name': 'Sin monto'}), isNull);
    });
  });

  group('detección', () {
    final now = DateTime(2026, 12, 2);
    Expense spent(String name, double amount, DateTime date) => Expense(
      name: name,
      amount: amount,
      date: date,
      category: 'Entretenimiento',
    );

    test('encuentra cobros mensuales, trimestrales y anuales', () {
      final found = detectSubscriptions([
        // Mensual con un mes sin registrar y una pequeña subida de precio.
        spent('Spotify', 16900, DateTime(2026, 7, 10)),
        spent('Spotify', 16900, DateTime(2026, 8, 11)),
        spent('spotify ', 16900, DateTime(2026, 10, 9)),
        spent('Spotify', 19900, DateTime(2026, 11, 10)),
        // Dos cobros iguales bastan.
        spent('Gimnasio', 90000, DateTime(2026, 10, 25)),
        spent('Gimnasio', 90000, DateTime(2026, 11, 26)),
        spent('Seguro', 300000, DateTime(2026, 3, 1)),
        spent('Seguro', 300000, DateTime(2026, 9, 1)),
        spent('Dominio', 80000, DateTime(2025, 12, 5)),
        spent('Dominio', 85000, DateTime(2026, 12, 1)),
      ], now: now);

      final byName = {for (final s in found) s.name: s};
      expect(byName.keys, unorderedEquals(['Spotify', 'Gimnasio', 'Dominio']));
      final spotify = byName['Spotify']!;
      expect(spotify.cycle, BillingCycle.monthly);
      expect(spotify.amount, 19900);
      expect(spotify.nextCharge, DateTime(2026, 12, 10));
      expect(spotify.category, 'Entretenimiento');
      expect(spotify.detectedCharges, 4);
      expect(byName['Gimnasio']!.nextCharge, DateTime(2026, 12, 26));
      expect(byName['Dominio']!.cycle, BillingCycle.yearly);
      expect(byName['Dominio']!.nextCharge, DateTime(2027, 12, 1));
    });

    test('con poco historial usa la categoría y los servicios conocidos', () {
      Expense sub(String name, double amount, DateTime date) => Expense(
        name: name,
        amount: amount,
        date: date,
        category: 'Suscripciones',
      );
      final found = detectSubscriptions([
        // Un solo cobro en la categoría de suscripciones.
        sub('Hosting', 37960, DateTime(2026, 11, 4)),
        sub('Gemini Pro x3 meses', 20000, DateTime(2026, 11, 5)),
        // Dos cobros seguidos que no forman un ciclo.
        sub('Netflix', 32900, DateTime(2026, 11, 5)),
        sub('Netflix', 22134, DateTime(2026, 11, 22)),
        // Un servicio conocido fuera de la categoría.
        spent('Spotify', 18500, DateTime(2026, 11, 10)),
        // Ya no se cobra.
        sub('CapCut', 8800, DateTime(2026, 10, 1)),
        // Pago por uso, aunque esté en la categoría.
        sub('Creditos en OpenRouter', 39594, DateTime(2026, 11, 5)),
        sub('Open Router tokens', 36960, DateTime(2026, 11, 10)),
        // Un solo gasto cualquiera no es una suscripción.
        spent('Cine', 30000, DateTime(2026, 11, 20)),
      ], now: now);

      final byName = {for (final s in found) s.name: s};
      expect(
        byName.keys,
        unorderedEquals([
          'Hosting',
          'Gemini Pro x3 meses',
          'Netflix',
          'Spotify',
        ]),
      );
      expect(byName['Hosting']!.cycle, BillingCycle.monthly);
      expect(byName['Hosting']!.nextCharge, DateTime(2026, 12, 4));
      expect(byName['Hosting']!.detectedCharges, 1);
      expect(byName['Gemini Pro x3 meses']!.cycle, BillingCycle.quarterly);
      expect(byName['Gemini Pro x3 meses']!.nextCharge, DateTime(2027, 2, 5));
      // El menor es una compra suelta: la suscripción es el de 32.900.
      expect(byName['Netflix']!.amount, 32900);
      expect(byName['Netflix']!.nextCharge, DateTime(2026, 12, 5));
      expect(byName['Netflix']!.detectedCharges, 1);
      expect(byName['Spotify']!.category, 'Entretenimiento');
    });

    test('ignora compras frecuentes, montos que cambian y lo cancelado', () {
      final found = detectSubscriptions([
        // Cada semana: no es una suscripción.
        for (var i = 0; i < 8; i++)
          spent('Mercado', 120000, DateTime(2026, 10, 1 + i * 7)),
        // Mensual pero con montos muy distintos.
        spent('Restaurante', 40000, DateTime(2026, 9, 5)),
        spent('Restaurante', 90000, DateTime(2026, 10, 5)),
        spent('Restaurante', 60000, DateTime(2026, 11, 5)),
        // Solo dos cobros mensuales con montos distintos.
        spent('Uber', 20000, DateTime(2026, 10, 15)),
        spent('Uber', 23000, DateTime(2026, 11, 15)),
        // Dejó de cobrarse hace meses.
        spent('HBO', 30000, DateTime(2026, 4, 3)),
        spent('HBO', 30000, DateTime(2026, 5, 3)),
        spent('HBO', 30000, DateTime(2026, 6, 3)),
        // Montos pequeños.
        spent('Tinto', 1500, DateTime(2026, 10, 2)),
        spent('Tinto', 1500, DateTime(2026, 11, 2)),
      ], now: now);
      expect(found, isEmpty);

      final skipped = detectSubscriptions(
        [
          spent('Netflix', 45000, DateTime(2026, 10, 5)),
          spent('Netflix', 45000, DateTime(2026, 11, 5)),
        ],
        now: now,
        skip: {'netflix'},
      );
      expect(skipped, isEmpty);
    });

    test('las guardadas toman el pago registrado en Gastos', () {
      final s = sub(next: DateTime(2026, 11, 15), day: 15);
      final paid = withPayments(s, [
        spent('NETFLIX', 45000, DateTime(2026, 11, 14)),
      ], now);
      expect(paid.nextCharge, DateTime(2026, 12, 15));
      // Un pago viejo no la mueve hacia atrás.
      final old = withPayments(s, [
        spent('netflix', 45000, DateTime(2026, 9, 15)),
      ], now);
      expect(old.nextCharge, DateTime(2026, 11, 15));
      // Una compra suelta con el mismo nombre no es el pago.
      final extra = withPayments(s, [
        spent('Netflix', 12000, DateTime(2026, 11, 14)),
      ], now);
      expect(extra.nextCharge, DateTime(2026, 11, 15));
    });

    test('se guardan, se quitan y se pueden recuperar', () async {
      final expenses = ExpenseProvider();
      final subs = SubscriptionProvider(expenses: expenses, clock: () => now);
      for (final month in [9, 10, 11]) {
        await expenses.add(spent('Netflix', 45000, DateTime(2026, month, 5)));
      }
      final detected = subs.all.single;
      expect(detected.detected, isTrue);
      expect(subs.monthlyTotal, 45000);
      expect(subs.items, isEmpty);

      // Quitarla la oculta y no se vuelve a detectar.
      await subs.delete(detected);
      expect(subs.all, isEmpty);
      final marker = subs.items.values.single;
      expect(marker.dismissed, isTrue);
      expect(marker.id, isNot(startsWith('auto:')));
      await subs.restore(detected);
      expect(subs.items, isEmpty);
      expect(subs.all.single.detected, isTrue);

      // Guardarla le da un id propio y sigue al día con los pagos.
      await subs.put(subs.all.single.copyWith(amount: 50000));
      final saved = subs.all.single;
      expect(saved.detected, isFalse);
      expect(saved.amount, 50000);
      expect(saved.id, isNot(startsWith('auto:')));
      expect(saved.nextCharge, DateTime(2026, 12, 5));
      await expenses.add(spent('Netflix', 50000, DateTime(2026, 12, 2)));
      expect(subs.all.single.nextCharge, DateTime(2027, 1, 5));
    });
  });

  test('registrar el pago crea el gasto y pasa al cobro siguiente', () async {
    final subs = SubscriptionProvider();
    final expenses = ExpenseProvider();
    final outbox = SyncOutbox();
    await subs.put(sub(next: DateTime(2026, 12, 1), day: 1));
    expect(outbox.items.single, (
      'subscription',
      'netflix',
      PendingChange.upsert,
    ));

    await subs.markPaid(subs.all.single, expenses, DateTime(2026, 12, 2));

    final expense = expenses.records.single;
    expect(expense.amount, 45000);
    expect(expense.date, DateTime(2026, 12, 1));
    expect(expense.category, SubscriptionProvider.defaultCategory);
    expect(subs.all.single.nextCharge, DateTime(2027, 1, 1));
    expect(subs.dueSoon(DateTime(2026, 12, 2)), isEmpty);
  });

  test('total mensual y próximos cobros ignoran las pausadas', () async {
    final subs = SubscriptionProvider();
    await subs.put(sub(id: 'a', next: DateTime(2026, 12, 4)));
    await subs.put(
      sub(
        id: 'b',
        next: DateTime(2026, 12, 3),
        amount: 120000,
        cycle: BillingCycle.yearly,
      ),
    );
    await subs.put(sub(id: 'c', next: DateTime(2026, 12, 3), active: false));
    await subs.put(sub(id: 'd', next: DateTime(2027, 2, 1)));

    expect(subs.monthlyTotal, 45000 + 10000 + 45000);
    expect(subs.dueSoon(DateTime(2026, 12, 2)).map((s) => s.id), ['b', 'a']);
    expect(subs.all.last.id, 'c');
  });

  test('los topes suman solo los gastos del mes de su categoría', () async {
    final budgets = BudgetProvider();
    await budgets.put(const CategoryBudget(category: 'Comida', limit: 100000));
    await budgets.put(const CategoryBudget(category: 'Ocio', limit: 50000));
    await budgets.put(const CategoryBudget(category: 'Salud', limit: 50000));
    final expenses = [
      Expense(
        name: 'Mercado',
        amount: 70000,
        date: DateTime(2026, 12, 1),
        category: 'Comida',
      ),
      Expense(
        name: 'Almuerzo',
        amount: 15000,
        date: DateTime(2026, 12, 2),
        category: 'comida',
      ),
      Expense(
        name: 'Mes pasado',
        amount: 90000,
        date: DateTime(2026, 11, 30),
        category: 'Comida',
      ),
      Expense(
        name: 'Cine',
        amount: 60000,
        date: DateTime(2026, 12, 2),
        category: 'Ocio',
      ),
    ];

    final status = budgets.status(expenses, DateTime(2026, 12, 2));
    expect(status.map((s) => s.budget.category), ['Ocio', 'Comida', 'Salud']);
    expect(status.map((s) => s.spent), [60000, 85000, 0]);
    expect(status.map((s) => s.level), [
      BudgetLevel.over,
      BudgetLevel.near,
      BudgetLevel.ok,
    ]);
    expect(
      budgets.statusOf('COMIDA', expenses, DateTime(2026, 12, 2))!.left,
      15000,
    );
    expect(budgets.statusOf('Transporte', expenses), isNull);

    // Un tope por categoría: guardar otra vez la misma lo reemplaza.
    await budgets.put(const CategoryBudget(category: 'comida', limit: 200000));
    expect(budgets.items, hasLength(3));
  });

  test('el respaldo incluye suscripciones y topes', () async {
    BackupSources sources() => BackupSources(
      incomes: IncomeProvider(),
      expenses: ExpenseProvider(),
      debts: DebtProvider(),
      buys: BuyProvider(),
      categories: CategoryProvider(),
      items: [SubscriptionProvider(), BudgetProvider()],
    );
    final subs = SubscriptionProvider();
    final budgets = BudgetProvider();
    await subs.put(sub(next: DateTime(2026, 12, 5)));
    await budgets.put(const CategoryBudget(category: 'Ocio', limit: 50000));
    final json = sources().export();

    await subs.delete(subs.all.single);
    await budgets.delete('Ocio');
    await subs.put(sub(id: 'otra', next: DateTime(2026, 12, 9)));
    await sources().restore(parseBackup(json));
    expect(subs.all.map((s) => s.id), ['netflix']);
    expect(budgets.of('Ocio')!.limit, 50000);

    // Un respaldo anterior, sin estos módulos, no los borra al restaurar.
    final old = jsonDecode(json) as Map<String, Object?>..remove('items');
    await sources().restore(parseBackup(jsonEncode(old)));
    expect(subs.all, hasLength(1));

    // Combinar agrega solo los que faltan.
    await budgets.delete('Ocio');
    final result = await sources().merge(parseBackup(json));
    expect(budgets.of('Ocio'), isNotNull);
    expect(result.added, 1);
  });
}
