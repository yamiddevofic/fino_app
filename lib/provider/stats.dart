import 'dart:math';

import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/charts.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Período que se analiza, siempre terminando en el mes actual.
enum StatsPeriod {
  month(1, 'Mes'),
  quarter(3, '3 meses'),
  half(6, '6 meses'),
  year(12, 'Año');

  const StatsPeriod(this.months, this.label);

  final int months;
  final String label;
}

/// Un gasto pequeño que, repetido, pesa: los «gastos hormiga».
const antExpenseLimit = 15000.0;

/// Total de una categoría en el período y en el anterior.
class CategoryStat {
  const CategoryStat(
    this.name,
    this.total,
    this.previous,
    this.count,
    this.share,
  );

  final String name;
  final double total;
  final double previous;
  final int count;

  /// Parte del total de gastos, entre 0 y 1.
  final double share;

  /// Cambio respecto al período anterior, o `null` si antes no había.
  double? get change => previous > 0 ? (total - previous) / previous : null;
}

/// Gasto que aparece en varios meses: suscripciones, cuotas, hábitos.
class RecurringExpense {
  const RecurringExpense(this.name, this.monthly, this.months);

  final String name;

  /// Promedio por mes en que aparece.
  final double monthly;
  final int months;
}

enum InsightTone { good, warning, info }

/// Observación corta para tomar decisiones.
class Insight {
  const Insight(this.text, this.tone, this.icon);

  final String text;
  final InsightTone tone;
  final IconData icon;
}

/// Estadísticas de un período, calculadas en el dispositivo a partir de los
/// registros. Los registros sin fecha no entran en los períodos.
class FinanceStats {
  FinanceStats._({
    required this.period,
    required this.months,
    required this.closed,
    required this.start,
    required this.end,
    required this.income,
    required this.expense,
    required this.previousIncome,
    required this.previousExpense,
    required this.categories,
    required this.incomeSources,
    required this.antCount,
    required this.antTotal,
    required this.weekdayTotals,
    required this.recurring,
    required this.trend,
    required this.balance,
    required this.averageMonthlyExpense,
    required this.pendingDebts,
    required this.pendingDebtCount,
    required this.oldestDebtDays,
    required this.pendingBuys,
    required this.projectedExpense,
    required this.undated,
  });

  factory FinanceStats.compute({
    required Iterable<FinanceRecord> incomes,
    required Iterable<FinanceRecord> expenses,
    required Iterable<FinanceRecord> debts,
    required Iterable<FinanceRecord> buys,
    required StatsPeriod period,
    DateTime? now,
    // Largo del período en meses, si no es el de [period] (informe de un
    // rango elegido). El período termina en el mes de [now].
    int? months,
    // El período ya terminó: no hay proyección del mes en curso.
    bool closed = false,
  }) {
    final today = DateUtils.dateOnly(now ?? DateTime.now());
    final span = months ?? period.months;
    final start = DateTime(today.year, today.month - span + 1);
    final end = DateTime(today.year, today.month + 1);
    final previousStart = DateTime(start.year, start.month - span);

    bool inRange(FinanceRecord r, DateTime from, DateTime to) {
      final d = r.date;
      return d != null && !d.isBefore(from) && d.isBefore(to);
    }

    double sum(Iterable<FinanceRecord> rs) =>
        rs.fold(0.0, (s, r) => s + r.amount);

    final periodIncomes = incomes.where((r) => inRange(r, start, end)).toList();
    final periodExpenses = expenses
        .where((r) => inRange(r, start, end))
        .toList();
    final previousExpenses = expenses
        .where((r) => inRange(r, previousStart, start))
        .toList();
    final income = sum(periodIncomes);
    final expense = sum(periodExpenses);

    // Categorías de gasto, de mayor a menor.
    final byCategory = <String, List<FinanceRecord>>{};
    for (final r in periodExpenses) {
      byCategory.putIfAbsent(r.category ?? 'Sin categoría', () => []).add(r);
    }
    final previousByCategory = <String, double>{};
    for (final r in previousExpenses) {
      previousByCategory.update(
        r.category ?? 'Sin categoría',
        (v) => v + r.amount,
        ifAbsent: () => r.amount,
      );
    }
    final categories = [
      for (final MapEntry(key: name, value: rs) in byCategory.entries)
        CategoryStat(
          name,
          sum(rs),
          previousByCategory[name] ?? 0,
          rs.length,
          expense > 0 ? sum(rs) / expense : 0,
        ),
    ]..sort((a, b) => b.total.compareTo(a.total));

    final incomeByCategory = <String, double>{};
    for (final r in periodIncomes) {
      incomeByCategory.update(
        r.category ?? 'Sin categoría',
        (v) => v + r.amount,
        ifAbsent: () => r.amount,
      );
    }
    final incomeSources = incomeByCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final ants = periodExpenses.where((r) => r.amount <= antExpenseLimit);

    final weekdayTotals = List<double>.filled(7, 0);
    for (final r in periodExpenses) {
      weekdayTotals[r.date!.weekday - 1] += r.amount;
    }

    // Últimos 6 meses para la tendencia y los gastos que se repiten.
    final trend = [
      for (var i = 5; i >= 0; i--)
        () {
          final m = DateTime(today.year, today.month - i);
          final next = DateTime(m.year, m.month + 1);
          return MonthTotals(
            m,
            sum(incomes.where((r) => inRange(r, m, next))),
            sum(expenses.where((r) => inRange(r, m, next))),
          );
        }(),
    ];

    final sixMonthsAgo = DateTime(today.year, today.month - 5);
    final byName = <String, Map<DateTime, double>>{};
    final displayName = <String, String>{};
    for (final r in expenses.where((r) => inRange(r, sixMonthsAgo, end))) {
      final key = categoryKey(r.name);
      displayName.putIfAbsent(key, () => r.name);
      byName
          .putIfAbsent(key, () => {})
          .update(
            DateTime(r.date!.year, r.date!.month),
            (v) => v + r.amount,
            ifAbsent: () => r.amount,
          );
    }
    // Se repite si aparece en al menos dos meses con un monto parecido
    // (suscripciones, cuotas, hábitos); los montos sueltos no cuentan.
    final recurring = [
      for (final MapEntry(:key, value: months) in byName.entries)
        if (months.length >= 2)
          if (months.values.reduce(min) case final low when low >= 5000)
            if (months.values.reduce(max) <= low * 1.3)
              RecurringExpense(
                displayName[key]!,
                months.values.fold(0.0, (a, b) => a + b) / months.length,
                months.length,
              ),
    ]..sort((a, b) => b.monthly.compareTo(a.monthly));

    // Promedio de gasto de los últimos 3 meses completos (o los que haya).
    final completed = trend.sublist(2, 5).where((m) => m.expenses > 0);
    final averageMonthlyExpense = completed.isEmpty
        ? expense / span
        : completed.fold(0.0, (s, m) => s + m.expenses) / completed.length;

    final pendingDebts = debts.where((r) => !r.done).toList();
    final oldestDebt = pendingDebts
        .map((r) => r.date)
        .whereType<DateTime>()
        .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);

    // Proyección del mes en curso al ritmo de gasto diario actual.
    final monthStart = DateTime(today.year, today.month);
    final daysInMonth = DateUtils.getDaysInMonth(today.year, today.month);
    final spentThisMonth = sum(
      expenses.where((r) => inRange(r, monthStart, end)),
    );
    final projectedExpense = spentThisMonth / today.day * daysInMonth;

    return FinanceStats._(
      period: period,
      months: span,
      closed: closed,
      start: start,
      end: end,
      income: income,
      expense: expense,
      previousIncome: sum(
        incomes.where((r) => inRange(r, previousStart, start)),
      ),
      previousExpense: sum(previousExpenses),
      categories: categories,
      incomeSources: incomeSources,
      antCount: ants.length,
      antTotal: sum(ants),
      weekdayTotals: weekdayTotals,
      recurring: recurring,
      trend: trend,
      balance: sum(incomes) - sum(expenses),
      averageMonthlyExpense: averageMonthlyExpense,
      pendingDebts: sum(pendingDebts),
      pendingDebtCount: pendingDebts.length,
      oldestDebtDays: oldestDebt == null
          ? null
          : today.difference(oldestDebt).inDays,
      pendingBuys: sum(buys.where((r) => !r.done)),
      projectedExpense: projectedExpense,
      undated: [...incomes, ...expenses].where((r) => r.date == null).length,
    );
  }

  final StatsPeriod period;

  /// Meses que abarca el período.
  final int months;

  /// El período ya terminó, así que no se proyecta el mes en curso.
  final bool closed;
  final DateTime start;

  /// Primer día después del período.
  final DateTime end;
  final double income;
  final double expense;
  final double previousIncome;
  final double previousExpense;
  final List<CategoryStat> categories;
  final List<MapEntry<String, double>> incomeSources;
  final int antCount;
  final double antTotal;

  /// Gasto por día de la semana, de lunes a domingo.
  final List<double> weekdayTotals;
  final List<RecurringExpense> recurring;
  final List<MonthTotals> trend;

  /// Ingresos menos gastos de todo el historial.
  final double balance;
  final double averageMonthlyExpense;
  final double pendingDebts;
  final int pendingDebtCount;
  final int? oldestDebtDays;
  final double pendingBuys;

  /// Gasto que tendrá el mes actual si sigue al mismo ritmo.
  final double projectedExpense;

  /// Registros sin fecha, que no entran en los períodos.
  final int undated;

  double get savings => income - expense;

  /// Parte de los ingresos que se ahorró, o `null` sin ingresos.
  double? get savingsRate => income > 0 ? savings / income : null;

  double? get expenseChange => previousExpense > 0
      ? (expense - previousExpense) / previousExpense
      : null;

  double get antShare => expense > 0 ? antTotal / expense : 0;

  double get recurringMonthly => recurring.fold(0.0, (s, r) => s + r.monthly);

  /// Meses de gastos que cubre el balance actual.
  double? get runwayMonths => averageMonthlyExpense > 0 && balance > 0
      ? balance / averageMonthlyExpense
      : null;

  bool get isEmpty => income == 0 && expense == 0;

  /// Resumen para el informe con IA. Solo cifras agregadas y nombres de
  /// categorías: nunca los registros.
  Map<String, Object?> toReportJson() {
    double r(double v) => (v * 100).roundToDouble() / 100;
    final monthLabel = DateFormat.MMM('es');
    return {
      'months': months,
      'from': DateFormat('y-MM').format(start),
      'to': DateFormat('y-MM').format(DateTime(end.year, end.month - 1)),
      'income': r(income),
      'expense': r(expense),
      'savings': r(savings),
      'savingsRate': savingsRate,
      'previousIncome': r(previousIncome),
      'previousExpense': r(previousExpense),
      'expenseChange': expenseChange,
      'categories': [
        for (final c in categories.take(15))
          {
            'name': c.name,
            'total': r(c.total),
            'share': c.share,
            'previous': r(c.previous),
            'change': c.change,
            'count': c.count,
          },
      ],
      'incomeSources': [
        for (final e in incomeSources.take(5))
          {'name': e.key, 'total': r(e.value)},
      ],
      'antExpenses': {
        'limit': antExpenseLimit,
        'count': antCount,
        'total': r(antTotal),
        'share': antShare,
      },
      'recurring': [
        for (final x in recurring.take(10))
          {'name': x.name, 'monthly': r(x.monthly), 'months': x.months},
      ],
      'weekdays': {
        for (final (i, v) in weekdayTotals.indexed) weekdayNames[i]: r(v),
      },
      if (!closed) 'projectedMonthExpense': r(projectedExpense),
      'balance': r(balance),
      'averageMonthlyExpense': r(averageMonthlyExpense),
      'runwayMonths': runwayMonths,
      'pendingDebts': r(pendingDebts),
      'pendingDebtCount': pendingDebtCount,
      'oldestDebtDays': oldestDebtDays,
      'pendingBuys': r(pendingBuys),
      'insights': [for (final i in insights) i.text],
      'trend': [
        for (final m in trend)
          {
            'label': monthLabel.format(m.month),
            'income': r(m.incomes),
            'expense': r(m.expenses),
          },
      ],
    };
  }

  /// Observaciones para tomar decisiones, de la más urgente a la menos.
  List<Insight> get insights {
    final result = <Insight>[];
    final rate = savingsRate;
    if (rate != null && rate < 0) {
      result.add(
        Insight(
          'Gastaste ${formatCop(-savings)} más de lo que ganaste.',
          InsightTone.warning,
          Icons.trending_down_rounded,
        ),
      );
    } else if (rate != null && rate < 0.1) {
      result.add(
        Insight(
          'Ahorras solo el ${_pct(rate)} de lo que ganas. Una meta sana es el 10–20 %.',
          InsightTone.warning,
          Icons.savings_outlined,
        ),
      );
    } else if (rate != null && rate >= 0.2) {
      result.add(
        Insight(
          'Ahorraste el ${_pct(rate)} de tus ingresos. ¡Vas muy bien!',
          InsightTone.good,
          Icons.savings_outlined,
        ),
      );
    }

    if (months == 1 && !closed && projectedExpense > income && income > 0) {
      result.add(
        Insight(
          'Al ritmo actual gastarás ${formatCop(projectedExpense)} este mes y '
          'cerrarás en ${formatCop(income - projectedExpense)}.',
          InsightTone.warning,
          Icons.speed_rounded,
        ),
      );
    }

    final change = expenseChange;
    if (change != null && change >= 0.15) {
      result.add(
        Insight(
          'Gastaste ${_pct(change)} más que en el período anterior.',
          InsightTone.warning,
          Icons.north_east_rounded,
        ),
      );
    } else if (change != null && change <= -0.1) {
      result.add(
        Insight(
          'Gastaste ${_pct(-change)} menos que en el período anterior.',
          InsightTone.good,
          Icons.south_east_rounded,
        ),
      );
    }

    final grower = categories
        .where((c) => (c.change ?? 0) >= 0.3 && c.total - c.previous >= 20000)
        .fold<CategoryStat?>(
          null,
          (a, c) =>
              a == null || c.total - c.previous > a.total - a.previous ? c : a,
        );
    if (grower != null) {
      result.add(
        Insight(
          'En ${grower.name} gastaste ${_pct(grower.change!)} más '
          '(${formatCop(grower.total - grower.previous)} de diferencia).',
          InsightTone.warning,
          Icons.local_fire_department_outlined,
        ),
      );
    }

    if (antShare >= 0.1 && antCount >= 5) {
      result.add(
        Insight(
          '$antCount compras pequeñas suman ${formatCop(antTotal)}: '
          'el ${_pct(antShare)} de tus gastos se va en gastos hormiga.',
          InsightTone.warning,
          Icons.bug_report_outlined,
        ),
      );
    }

    if (recurring.isNotEmpty && income > 0) {
      final monthlyIncome = income / months;
      result.add(
        Insight(
          'Tus gastos que se repiten cada mes suman ${formatCop(recurringMonthly)}, '
          'el ${_pct(recurringMonthly / monthlyIncome)} de lo que ganas al mes.',
          InsightTone.info,
          Icons.autorenew_rounded,
        ),
      );
    }

    final weekdayAverage = weekdayTotals.fold(0.0, (a, b) => a + b) / 7;
    final peak = weekdayTotals.indexOf(weekdayTotals.reduce(max));
    if (weekdayAverage > 0 && weekdayTotals[peak] >= weekdayAverage * 1.6) {
      result.add(
        Insight(
          'Los ${weekdayNames[peak].toLowerCase()} gastas '
          '${(weekdayTotals[peak] / weekdayAverage).toStringAsFixed(1)} veces el promedio diario.',
          InsightTone.info,
          Icons.calendar_today_outlined,
        ),
      );
    }

    if (incomeSources.length > 1 && income > 0) {
      final top = incomeSources.first;
      if (top.value / income >= 0.8) {
        result.add(
          Insight(
            'El ${_pct(top.value / income)} de tus ingresos viene de ${top.key}: '
            'si falla, se va casi todo.',
            InsightTone.info,
            Icons.account_tree_outlined,
          ),
        );
      }
    }

    final runway = runwayMonths;
    if (runway != null) {
      result.add(
        Insight(
          runway < 1
              ? 'Tu saldo no alcanza para un mes de gastos. Construir un colchón es prioridad.'
              : 'Con tu saldo cubrirías ${runway.toStringAsFixed(1)} meses de gastos.',
          runway < 1
              ? InsightTone.warning
              : runway >= 3
              ? InsightTone.good
              : InsightTone.info,
          Icons.shield_outlined,
        ),
      );
    }

    if (pendingDebtCount > 0) {
      result.add(
        Insight(
          'Debes ${formatCop(pendingDebts)} en $pendingDebtCount '
          '${pendingDebtCount == 1 ? 'deuda' : 'deudas'}'
          '${oldestDebtDays == null ? '' : '; la más antigua tiene $oldestDebtDays días'}.',
          InsightTone.info,
          Icons.account_balance_outlined,
        ),
      );
    }

    const order = {
      InsightTone.warning: 0,
      InsightTone.info: 1,
      InsightTone.good: 2,
    };
    return result..sort((a, b) => order[a.tone]!.compareTo(order[b.tone]!));
  }
}

const weekdayNames = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábados',
  'Domingos',
];

String _pct(double value) => '${(value * 100).round()} %';
