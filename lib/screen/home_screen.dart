import 'package:fino_app/models/buys_model.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/incomes_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/models/budget.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/screen/budgets_screen.dart';
import 'package:fino_app/screen/search_screen.dart';
import 'package:fino_app/screen/subscriptions_screen.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/charts.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/record_tile.dart';
import 'package:fino_app/widgets/wave_card.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onOpenSection});

  /// Abre la pestaña de una sección al tocar su fila en el desglose.
  final ValueChanged<RecordKind>? onOpenSection;

  @override
  Widget build(BuildContext context) {
    final incomes = context.watch<RecordProvider<Income>>();
    final expenses = context.watch<RecordProvider<Expense>>();
    final debts = context.watch<RecordProvider<Debt>>();
    final buys = context.watch<RecordProvider<Buy>>();
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    // El balance solo cuenta dinero que ya se movió. Las deudas y compras
    // pendientes se restan aparte, en el balance proyectado; al marcarlas
    // como listas se registran como gastos.
    final balance = incomes.total - expenses.total;
    final pendingTotal = debts.pendingTotal + buys.pendingTotal;
    final projected = balance - pendingTotal;
    final committed = incomes.total > 0
        ? expenses.total / incomes.total
        : (expenses.total > 0 ? 1.0 : 0.0);

    final recent =
        <(RecordKind, FinanceRecord)>[
          for (final r in incomes.records) (RecordKind.income, r),
          for (final r in expenses.records) (RecordKind.expense, r),
        ]..sort((a, b) {
          final da = a.$2.date, db = b.$2.date;
          if (da == null) return db == null ? 0 : 1;
          if (db == null) return -1;
          return db.compareTo(da);
        });

    final breakdown = [
      (RecordKind.income, incomes.total, null),
      (RecordKind.expense, expenses.total, null),
      (RecordKind.debt, debts.pendingTotal, _debtNote(debts)),
      (RecordKind.buy, buys.pendingTotal, _buyNote(buys)),
    ];
    final maxBreakdown = breakdown.fold<double>(
      0,
      (m, e) => e.$2 > m ? e.$2 : m,
    );

    final wide = isWideLayout(context);
    var section = 0;
    Widget block(Widget child) => FadeSlideIn(index: section++, child: child);

    final balanceCard = block(
      WaveCard(
        accent: tokens.brand,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Balance general', style: textTheme.labelMedium),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: AnimatedAmount(
                      value: balance,
                      style: textTheme.headlineMedium?.copyWith(
                        color: balance < 0 ? tokens.negative : tokens.text,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Ingresos − gastos',
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                  if (pendingTotal > 0) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Proyectado: ${formatCop(projected)}',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabularFigures,
                        color: projected < 0 ? tokens.negative : tokens.text,
                      ),
                    ),
                    Text(
                      'Tras pagar lo pendiente',
                      style: textTheme.bodySmall?.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            ProgressRing(
              value: committed,
              color: committed >= 1 ? tokens.negative : tokens.brand,
              trackColor: tokens.surfaceMuted,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${(committed * 100).clamp(0, 999).round()}%',
                    style: textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                  Text(
                    'usado',
                    style: textTheme.labelSmall?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final breakdownSection = [
      block(const SectionLabel('Desglose')),
      block(
        SectionCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final (kind, total, note) in breakdown)
                _BreakdownRow(
                  kind: kind,
                  total: total,
                  share: maxBreakdown > 0 ? total / maxBreakdown : 0,
                  note: note,
                  onTap: onOpenSection == null
                      ? null
                      : () => onOpenSection!(kind),
                ),
            ],
          ),
        ),
      ),
    ];

    final planningSection = [
      block(const SectionLabel('Planificación')),
      block(
        SectionCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              _subscriptionsRow(context),
              const Divider(indent: 70, height: 1),
              _budgetsRow(context, expenses.records),
            ],
          ),
        ),
      ),
    ];

    final chartSection = [
      block(
        SectionLabel(
          'Últimos 6 meses',
          trailing: _Legend(
            incomeColor: RecordKind.income.accent(context),
            expenseColor: RecordKind.expense.accent(context),
          ),
        ),
      ),
      block(
        SectionCard(
          child: MonthlyBars(
            months: _lastMonths(incomes.records, expenses.records),
            incomeColor: RecordKind.income.accent(context),
            expenseColor: RecordKind.expense.accent(context),
          ),
        ),
      ),
    ];

    // En pantallas anchas la columna de movimientos tiene sitio para más.
    final recentCount = wide ? 8 : 5;
    final recentSection = [
      block(const SectionLabel('Movimientos recientes')),
      block(
        recent.isEmpty
            ? SectionCard(
                child: EmptyState(
                  color: tokens.brand,
                  title: 'Sin movimientos todavía',
                  message: wide
                      ? 'Registra tus ingresos y gastos desde el menú lateral.'
                      : 'Registra tus ingresos y gastos desde las pestañas de abajo.',
                ),
              )
            : SectionCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    for (final (i, (kind, record))
                        in recent.take(recentCount).indexed) ...[
                      if (i > 0) const Divider(indent: 70, height: 1),
                      RecordTile(record: record, kind: kind),
                    ],
                  ],
                ),
              ),
      ),
    ];

    const gap = SizedBox(height: 24, width: 24);
    final Widget layout = wide
        // Dos columnas: el estado actual a la izquierda y la evolución y los
        // movimientos a la derecha.
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    balanceCard,
                    gap,
                    ...breakdownSection,
                    gap,
                    ...planningSection,
                  ],
                ),
              ),
              gap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...chartSection, gap, ...recentSection],
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              balanceCard,
              gap,
              ...breakdownSection,
              gap,
              ...planningSection,
              gap,
              ...chartSection,
              gap,
              ...recentSection,
            ],
          );

    final horizontal = wide ? 32.0 : 20.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        horizontal,
        8,
        horizontal,
        MediaQuery.paddingOf(context).bottom + 96,
      ),
      children: [
        ContentWidth(
          maxWidth: wide ? wideContentMaxWidth : contentMaxWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SearchBarButton(key: ValueKey('home-search')),
              const SizedBox(height: 16),
              layout,
            ],
          ),
        ),
      ],
    );
  }

  /// En deudas y compras el desglose muestra lo pendiente; lo ya pagado
  /// está en los gastos.

  Widget _subscriptionsRow(BuildContext context) {
    final subs = context.watch<SubscriptionProvider>();
    final due = subs.dueSoon();
    final active = subs.active;
    final accent = subscriptionAccent(context);
    return _PlanningRow(
      key: const ValueKey('open-subscriptions'),
      icon: Icons.autorenew_rounded,
      color: accent,
      title: 'Suscripciones',
      subtitle: active.isEmpty
          ? 'Las detectamos en tus gastos'
          : due.isNotEmpty
          ? '${due.first.name}: ${chargeWhen(due.first.daysUntil(DateTime.now())).toLowerCase()}'
          : '${active.length} activas',
      value: active.isEmpty ? null : '${formatCop(subs.monthlyTotal)}/mes',
      alert: due.any((s) => s.daysUntil(DateTime.now()) <= 0)
          ? AppTokens.of(context).negative
          : null,
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SubscriptionsScreen()),
      ),
    );
  }

  Widget _budgetsRow(BuildContext context, List<Expense> expenses) {
    final statuses = context.watch<BudgetProvider>().status(expenses);
    final over = statuses.where((s) => s.level == BudgetLevel.over).length;
    final near = statuses.where((s) => s.level == BudgetLevel.near).length;
    final worst = statuses.isEmpty ? null : statuses.first;
    return _PlanningRow(
      key: const ValueKey('open-budgets'),
      icon: Icons.speed_rounded,
      color: RecordKind.expense.accent(context),
      title: 'Topes de gasto',
      subtitle: statuses.isEmpty
          ? 'Pon un límite mensual a tus categorías'
          : over > 0
          ? over == 1
                ? '${worst!.budget.category} pasó su tope'
                : '$over categorías pasaron su tope'
          : near > 0
          ? '${worst!.budget.category} está cerca de su tope'
          : 'Vas dentro de tus ${statuses.length} topes',
      value: worst == null ? null : '${(worst.ratio * 100).round()} %',
      alert: worst == null || worst.level == BudgetLevel.ok
          ? null
          : budgetColor(context, worst.level),
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const BudgetsScreen())),
    );
  }

  static String? _debtNote(RecordProvider<Debt> debts) {
    if (debts.records.isEmpty) return null;
    final pending = debts.pending.length;
    if (pending == 0) return 'Todas pagadas';
    return pending == 1 ? '1 por pagar' : '$pending por pagar';
  }

  static String? _buyNote(RecordProvider<Buy> buys) {
    if (buys.records.isEmpty) return null;
    final pending = buys.pending.length;
    if (pending == 0) return 'Todas compradas';
    final noPrice = buys.pending.where((b) => b.pricePending).length;
    return [
      '$pending por comprar',
      if (noPrice > 0) '$noPrice sin precio',
    ].join(' · ');
  }

  static List<MonthTotals> _lastMonths(
    List<FinanceRecord> incomes,
    List<FinanceRecord> expenses,
  ) {
    final now = DateTime.now();
    double sum(List<FinanceRecord> records, DateTime month) => records
        .where(
          (r) =>
              r.date != null &&
              r.date!.year == month.year &&
              r.date!.month == month.month,
        )
        .fold(0.0, (s, r) => s + r.amount);

    return [
      for (var i = 5; i >= 0; i--)
        () {
          final month = DateTime(now.year, now.month - i);
          return MonthTotals(month, sum(incomes, month), sum(expenses, month));
        }(),
    ];
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.kind,
    required this.total,
    required this.share,
    this.note,
    this.onTap,
  });

  final RecordKind kind;
  final double total;
  final double share;
  final String? note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final accent = kind.accent(context);
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            AccentIcon(icon: kind.icon, color: accent, size: 36),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          kind.title,
                          style: textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Text(
                        formatCop(total),
                        style: textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontFeatures: tabularFigures,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: share),
                      duration: const Duration(milliseconds: 1100),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => LinearProgressIndicator(
                        value: v,
                        minHeight: 4,
                        color: accent,
                        backgroundColor: tokens.surfaceMuted,
                      ),
                    ),
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      note!,
                      style: textTheme.labelSmall?.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.incomeColor, required this.expenseColor});

  final Color incomeColor;
  final Color expenseColor;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: AppTokens.of(context).textMuted);
    Widget dot(Color c) => Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        dot(incomeColor),
        const SizedBox(width: 4),
        Text('Ingresos', style: style),
        const SizedBox(width: 10),
        dot(expenseColor),
        const SizedBox(width: 4),
        Text('Gastos', style: style),
      ],
    );
  }
}

/// Fila de la sección Planificación que abre un módulo.
class _PlanningRow extends StatelessWidget {
  const _PlanningRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.value,
    this.alert,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? value;

  /// Color del aviso (tope pasado, cobro vencido), si hay uno.
  final Color? alert;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            AccentIcon(icon: icon, color: color),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: alert ?? tokens.textMuted,
                      fontWeight: alert == null ? null : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            if (value case final value?) ...[
              const SizedBox(width: 8),
              Text(
                value,
                style: textTheme.titleSmall?.copyWith(
                  fontFeatures: tabularFigures,
                  color: alert ?? tokens.text,
                ),
              ),
            ],
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, color: tokens.textMuted),
          ],
        ),
      ),
    );
  }
}
