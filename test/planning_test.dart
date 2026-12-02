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
