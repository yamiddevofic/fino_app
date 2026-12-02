import 'package:fino_app/models/buys_model.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/incomes_model.dart';
import 'package:fino_app/provider/stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final now = DateTime(2026, 11, 15);

Expense e(String name, double amount, DateTime date, [String? category]) =>
    Expense(name: name, amount: amount, date: date, category: category);

Income i(double amount, DateTime date, [String category = 'Freelance']) =>
    Income(name: 'Pago', amount: amount, date: date, category: category);

FinanceStats compute({
  List<Income> incomes = const [],
  List<Expense> expenses = const [],
  List<Debt> debts = const [],
  List<Buy> buys = const [],
  StatsPeriod period = StatsPeriod.month,
}) => FinanceStats.compute(
  incomes: incomes,
  expenses: expenses,
  debts: debts,
  buys: buys,
  period: period,
  now: now,
);

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  test('resume el mes y lo compara con el anterior', () {
    final s = compute(
      incomes: [
        i(1000000, DateTime(2026, 11, 1)),
        i(500000, DateTime(2026, 10, 1)),
      ],
      expenses: [
        e('Arriendo', 400000, DateTime(2026, 11, 2), 'Vivienda'),
        e('Mercado', 200000, DateTime(2026, 11, 3), 'Comida'),
        e('Arriendo', 400000, DateTime(2026, 10, 2), 'Vivienda'),
        e('Viejo', 1, DateTime(2026, 8, 1)),
        Expense(name: 'Sin fecha', amount: 99),
      ],
    );
    expect(s.income, 1000000);
    expect(s.expense, 600000);
    expect(s.savingsRate, closeTo(0.4, 1e-9));
    expect(s.expenseChange, closeTo(0.5, 1e-9));
    expect(s.categories.first.name, 'Vivienda');
    expect(s.categories.first.share, closeTo(2 / 3, 1e-9));
    expect(s.categories.first.change, 0);
    expect(s.undated, 1);
  });

  test('el período de 3 meses incluye los dos meses anteriores', () {
    final s = compute(
      period: StatsPeriod.quarter,
      expenses: [
        e('A', 100, DateTime(2026, 9, 30)),
        e('B', 100, DateTime(2026, 8, 31)),
      ],
    );
    expect(s.expense, 100);
    expect(s.previousExpense, 100);
  });

  test('detecta gastos hormiga, recurrentes y el día de más gasto', () {
    final s = compute(
      incomes: [i(1000000, DateTime(2026, 11, 1))],
      expenses: [
        for (var d = 1; d <= 6; d++) e('Café', 5000, DateTime(2026, 11, d)),
        // Sábado 7 y 14 de noviembre: compras grandes.
        e('Salida', 300000, DateTime(2026, 11, 7)),
        e('Salida', 300000, DateTime(2026, 11, 14)),
        e('Netflix', 32900, DateTime(2026, 9, 5)),
        e('Netflix', 32900, DateTime(2026, 10, 5)),
        e('Netflix', 34900, DateTime(2026, 11, 5)),
        // Montos muy distintos: no es un gasto fijo.
        e('Comida', 2000, DateTime(2026, 10, 1)),
        e('Comida', 90000, DateTime(2026, 11, 1)),
      ],
    );
    expect(s.antCount, 6);
    expect(s.antTotal, 30000);
    expect(s.recurring.map((r) => r.name), ['Netflix']);
    expect(s.recurring.single.months, 3);
    expect(s.weekdayTotals[5], 600000);
    expect(
      s.insights.map((x) => x.text),
      contains(startsWith('Los sábados gastas')),
    );
  });

  test('avisa si se gasta más de lo que se gana y proyecta el mes', () {
    final s = compute(
      incomes: [i(300000, DateTime(2026, 11, 1))],
      expenses: [e('Todo', 400000, DateTime(2026, 11, 10))],
    );
    expect(s.savings, -100000);
    // 400.000 en 15 días → 800.000 en los 30 de noviembre.
    expect(s.projectedExpense, closeTo(800000, 1e-6));
    final warnings = s.insights.where((x) => x.tone == InsightTone.warning);
    expect(
      warnings.map((x) => x.text),
      contains(startsWith('Gastaste \$ 100.000 más')),
    );
    expect(
      warnings.map((x) => x.text),
      contains(startsWith('Al ritmo actual')),
    );
  });

  test('colchón, deudas e ingresos concentrados', () {
    final s = compute(
      incomes: [
        i(3000000, DateTime(2026, 8, 1)),
        i(950000, DateTime(2026, 11, 1)),
        i(50000, DateTime(2026, 11, 2), 'Regalo'),
      ],
      expenses: [
        for (final m in [8, 9, 10]) e('Gasto', 500000, DateTime(2026, m, 1)),
      ],
      debts: [
        Debt(name: 'Primo', amount: 30000, date: DateTime(2026, 10, 1)),
        Debt(name: 'Pagada', amount: 1, done: true),
      ],
    );
    // Balance 2.500.000 / 500.000 al mes = 5 meses.
    expect(s.runwayMonths, closeTo(5, 1e-9));
    expect(s.pendingDebts, 30000);
    expect(s.oldestDebtDays, 45);
    final texts = s.insights.map((x) => x.text);
    expect(
      texts,
      contains(startsWith('El 95 % de tus ingresos viene de Freelance')),
    );
    expect(texts, contains(startsWith('Con tu saldo cubrirías 5.0 meses')));
  });

  test('el resumen para la IA no incluye los registros', () {
    final json = compute(
      incomes: [i(1000, DateTime(2026, 11, 1))],
      expenses: [e('Nombre privado', 500, DateTime(2026, 11, 2), 'Comida')],
    ).toReportJson();
    expect(json['income'], 1000);
    expect((json['categories'] as List).single, containsPair('name', 'Comida'));
    expect(json.toString(), isNot(contains('Nombre privado')));
  });

  test('un informe de varios meses ya cerrados no proyecta el mes', () {
    final s = FinanceStats.compute(
      incomes: [
        i(300000, DateTime(2026, 8, 5)),
        i(100000, DateTime(2026, 6, 1)),
      ],
      expenses: [
        e('Mercado', 500000, DateTime(2026, 8, 20), 'Comida'),
        e('Bus', 50000, DateTime(2026, 7, 3), 'Transporte'),
        e('Fuera del rango', 70000, DateTime(2026, 9, 1), 'Comida'),
      ],
      debts: const [],
      buys: const [],
      period: StatsPeriod.month,
      months: 2,
      now: DateTime(2026, 8, 31),
      closed: true,
    );
    expect(s.start, DateTime(2026, 7));
    expect(s.income, 300000);
    expect(s.expense, 550000);
    // Comparado con los dos meses anteriores (mayo y junio).
    expect(s.previousIncome, 100000);
    final json = s.toReportJson();
    expect(json['months'], 2);
    expect(json['from'], '2026-07');
    expect(json['to'], '2026-08');
    expect(json.containsKey('projectedMonthExpense'), isFalse);
    expect(
      s.insights.map((x) => x.text),
      isNot(contains(startsWith('Al ritmo actual'))),
    );
  });
}
