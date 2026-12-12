import 'package:fino_app/models/buys_model.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/incomes_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/report_service.dart';
import 'package:fino_app/provider/stats.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/charts.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/report_card.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Estadísticas para entender a dónde va el dinero y decidir mejor.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  StatsPeriod _period = StatsPeriod.month;

  @override
  Widget build(BuildContext context) {
    final stats = FinanceStats.compute(
      incomes: context.watch<RecordProvider<Income>>().records,
      expenses: context.watch<RecordProvider<Expense>>().records,
      debts: context.watch<RecordProvider<Debt>>().records,
      buys: context.watch<RecordProvider<Buy>>().records,
      period: _period,
    );
    final tokens = AppTokens.of(context);

    final wide = isWideLayout(context);
    var section = 0;
    Widget block(Widget child) => FadeSlideIn(index: section++, child: child);
    // [first] quita el margen superior al encabezar una columna.
    Widget label(String text, {bool first = false}) => block(
      Padding(
        padding: EdgeInsets.only(top: first ? 0 : 24),
        child: SectionLabel(text),
      ),
    );

    final periodSelector = SegmentedButton<StatsPeriod>(
      segments: [
        for (final p in StatsPeriod.values)
          ButtonSegment(
            value: p,
            // Una sola línea: con letra grande "3 meses" se partía en dos.
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(p.label, maxLines: 1, softWrap: false),
            ),
          ),
      ],
      selected: {_period},
      showSelectedIcon: false,
      onSelectionChanged: (s) => setState(() => _period = s.first),
    );

    // Cómo vas y qué hacer: resumen, alertas, informe y categorías.
    final overview = [
      block(_Summary(stats: stats)),
      if (stats.insights case final insights when insights.isNotEmpty) ...[
        label('Para tomar decisiones'),
        block(_Insights(insights: insights)),
      ],
      ReportCard(stats: (period) => _reportStats(context, period)),
      if (stats.categories.isNotEmpty) ...[
        label('En qué se va tu dinero'),
        block(_Categories(stats: stats)),
      ],
    ];

    // Hábitos y evolución.
    final habits = [
      label('Gastos hormiga', first: wide),
      block(_AntExpenses(stats: stats)),
      if (stats.recurring.isNotEmpty) ...[
        label('Se repiten cada mes'),
        block(_Recurring(stats: stats)),
      ],
      label('Tu semana'),
      block(_Weekdays(stats: stats)),
      label('Últimos 6 meses'),
      block(
        SectionCard(
          child: MonthlyBars(
            months: stats.trend,
            incomeColor: RecordKind.income.accent(context),
            expenseColor: RecordKind.expense.accent(context),
          ),
        ),
      ),
      label('Tu colchón'),
      block(_Cushion(stats: stats)),
    ];

    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );

    final horizontal = wide ? 32.0 : 20.0;
    return Scaffold(
      appBar: AppBar(title: const Text('Estadísticas')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          horizontal,
          8,
          horizontal,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          ContentWidth(
            maxWidth: wide ? wideContentMaxWidth : contentMaxWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(width: 480, child: periodSelector),
                  )
                else
                  periodSelector,
                const SizedBox(height: 16),
                if (stats.isEmpty)
                  EmptyState(
                    color: tokens.brand,
                    title: 'Sin movimientos en este período',
                    message:
                        'Registra ingresos y gastos con fecha para ver tus '
                        'estadísticas.',
                  )
                else ...[
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: column(overview)),
                        const SizedBox(width: 24),
                        Expanded(child: column(habits)),
                      ],
                    )
                  else ...[
                    ...overview,
                    ...habits,
                  ],
                  if (stats.undated > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        '${stats.undated} registros sin fecha no entran en '
                        'estas cuentas.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Resumen de [period] para el informe con IA. Un período que ya terminó se
/// calcula a su último día y sin proyectar el mes en curso.
Map<String, Object?> _reportStats(BuildContext context, ReportPeriod period) {
  final closed = !period.includesCurrentMonth();
  return FinanceStats.compute(
    incomes: context.read<RecordProvider<Income>>().records,
    expenses: context.read<RecordProvider<Expense>>().records,
    debts: context.read<RecordProvider<Debt>>().records,
    buys: context.read<RecordProvider<Buy>>().records,
    period: StatsPeriod.month,
    months: period.months,
    now: closed ? DateTime(period.to.year, period.to.month + 1, 0) : null,
    closed: closed,
  ).toReportJson();
}

/// Cambio de gasto para el resumen. Desde el doble se muestra como veces
/// ("×91") porque un "+8967 %" no se lee de un vistazo.
String _changeLabel(double value) {
  if (value >= 1) return '×${NumberFormat('#,##0.#', 'es').format(1 + value)}';
  return '${value >= 0 ? '+' : '−'}${(value.abs() * 100).round()} %';
}

class _Summary extends StatelessWidget {
  const _Summary({required this.stats});

  final FinanceStats stats;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final rate = stats.savingsRate;
    final change = stats.expenseChange;
    final range = stats.period == StatsPeriod.month
        ? DateFormat.yMMMM('es').format(stats.start)
        : '${DateFormat.yMMM('es').format(stats.start)} – '
              '${DateFormat.yMMM('es').format(DateTime(stats.end.year, stats.end.month - 1))}';

    // Los montos se encogen en vez de empujar a su vecino.
    Widget amount(double value, Color color, TextStyle? style) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        formatCop(value),
        maxLines: 1,
        style: style?.copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          fontFeatures: tabularFigures,
        ),
      ),
    );

    Widget caption(String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: textTheme.labelMedium?.copyWith(color: tokens.textMuted),
    );

    Widget figure(String label, double value, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          caption(label),
          const SizedBox(height: 2),
          amount(value, color, textTheme.titleMedium),
        ],
      ),
    );

    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProgressRing(
                value: (rate ?? 0).clamp(0, 1),
                color: (rate ?? 0) < 0.1 ? tokens.negative : tokens.positive,
                trackColor: tokens.surfaceMuted,
                size: 76,
                stroke: 8,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          rate == null ? '—' : '${(rate * 100).round()}%',
                          style: textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text('ahorro', style: textTheme.labelSmall),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      range[0].toUpperCase() + range.substring(1),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.bodySmall?.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    caption('Ahorro'),
                    amount(
                      stats.savings,
                      stats.savings < 0 ? tokens.negative : tokens.positive,
                      textTheme.titleLarge,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              figure(
                'Ingresos',
                stats.income,
                RecordKind.income.accent(context),
              ),
              const SizedBox(width: 16),
              figure('Gastos', stats.expense, tokens.text),
            ],
          ),
          if (change != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: caption('Gastos frente al período anterior')),
                const SizedBox(width: 12),
                Text(
                  _changeLabel(change),
                  style: textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontFeatures: tabularFigures,
                    color: change > 0 ? tokens.negative : tokens.positive,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Insights extends StatelessWidget {
  const _Insights({required this.insights});

  final List<Insight> insights;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, insight) in insights.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 56),
            ListTile(
              leading: Icon(
                insight.icon,
                color: switch (insight.tone) {
                  InsightTone.warning => tokens.negative,
                  InsightTone.good => tokens.positive,
                  InsightTone.info => tokens.brand,
                },
              ),
              title: Text(
                insight.text,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Barra horizontal con etiqueta, valor y nota.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.value,
    required this.fraction,
    required this.color,
    this.note,
    this.noteColor,
  });

  final String label;
  final double value;
  final double fraction;
  final Color color;
  final String? note;
  final Color? noteColor;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(width: 8),
                // El cambio y el monto se encogen juntos antes que desbordar.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.55,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (note != null) ...[
                          Text(
                            note!,
                            style: textTheme.bodySmall?.copyWith(
                              color: noteColor ?? tokens.textMuted,
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          formatCop(value),
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1),
              minHeight: 6,
              color: color,
              backgroundColor: tokens.surfaceMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _Categories extends StatelessWidget {
  const _Categories({required this.stats});

  final FinanceStats stats;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final color = RecordKind.expense.accent(context);
    final top = stats.categories.first.total;
    return SectionCard(
      child: Column(
        children: [
          for (final c in stats.categories)
            _Bar(
              label: '${c.name} · ${(c.share * 100).round()} %',
              value: c.total,
              fraction: top > 0 ? c.total / top : 0,
              color: color,
              note: c.change == null ? null : _changeLabel(c.change!),
              noteColor: (c.change ?? 0) > 0.1
                  ? tokens.negative
                  : (c.change ?? 0) < -0.1
                  ? tokens.positive
                  : null,
            ),
        ],
      ),
    );
  }
}

class _AntExpenses extends StatelessWidget {
  const _AntExpenses({required this.stats});

  final FinanceStats stats;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return SectionCard(
      child: Row(
        children: [
          AccentIcon(icon: Icons.bug_report_outlined, color: tokens.negative),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${stats.antCount} compras de hasta '
                  '${formatCop(antExpenseLimit)}',
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'Suman ${formatCop(stats.antTotal)}, el '
                  '${(stats.antShare * 100).round()} % de tus gastos. Pequeñas '
                  'por separado, grandes juntas.',
                  style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Recurring extends StatelessWidget {
  const _Recurring({required this.stats});

  final FinanceStats stats;

  @override
  Widget build(BuildContext context) {
    final top = stats.recurring.first.monthly;
    final color = RecordKind.debt.accent(context);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${formatCop(stats.recurringMonthly)} al mes en total',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 6),
          for (final r in stats.recurring.take(8))
            _Bar(
              label: r.name,
              value: r.monthly,
              fraction: top > 0 ? r.monthly / top : 0,
              color: color,
              note: '${r.months} meses',
            ),
        ],
      ),
    );
  }
}

class _Weekdays extends StatelessWidget {
  const _Weekdays({required this.stats});

  final FinanceStats stats;

  @override
  Widget build(BuildContext context) {
    final totals = stats.weekdayTotals;
    final top = totals.reduce((a, b) => a > b ? a : b);
    final color = RecordKind.buy.accent(context);
    return SectionCard(
      child: Column(
        children: [
          for (final (i, total) in totals.indexed)
            _Bar(
              label: weekdayNames[i],
              value: total,
              fraction: top > 0 ? total / top : 0,
              color: color,
            ),
        ],
      ),
    );
  }
}

class _Cushion extends StatelessWidget {
  const _Cushion({required this.stats});

  final FinanceStats stats;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final runway = stats.runwayMonths;

    Widget row(String label, String value, [Color? color]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: textTheme.bodyMedium)),
          Text(
            value,
            style: textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: color,
              fontFeatures: tabularFigures,
            ),
          ),
        ],
      ),
    );

    return SectionCard(
      child: Column(
        children: [
          row(
            'Balance total',
            formatCop(stats.balance),
            stats.balance < 0 ? tokens.negative : null,
          ),
          row('Gasto promedio al mes', formatCop(stats.averageMonthlyExpense)),
          row(
            'Meses que cubre tu balance',
            runway == null ? '—' : runway.toStringAsFixed(1),
            runway == null || runway < 1 ? tokens.negative : tokens.positive,
          ),
          row('Deudas por pagar', formatCop(stats.pendingDebts)),
          row('Compras por hacer', formatCop(stats.pendingBuys)),
        ],
      ),
    );
  }
}
