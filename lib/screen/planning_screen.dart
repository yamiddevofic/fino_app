import 'package:fino_app/models/budget.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/models/subscription.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/screen/budgets_screen.dart';
import 'package:fino_app/screen/subscriptions_screen.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/charts.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/wave_card.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

void _openSubscriptions(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const SubscriptionsScreen()));

void _openBudgets(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const BudgetsScreen()));

/// Pestaña Planificación: lo que se viene (cobros de suscripciones) y los
/// límites del mes (topes de gasto), con acceso a cada módulo.
class PlanningScreen extends StatelessWidget {
  const PlanningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final subs = context.watch<SubscriptionProvider>();
    final expenses = context.watch<RecordProvider<Expense>>().records;
    final statuses = context.watch<BudgetProvider>().status(expenses);
    final wide = isWideLayout(context);

    var section = 0;
    Widget block(Widget child) => FadeSlideIn(index: section++, child: child);

    final summary = [block(_Summary(subs: subs, statuses: statuses))];
    final upcoming = [
      block(const SectionLabel('Próximos cobros')),
      block(_Upcoming(due: subs.dueSoon())),
    ];
    final manage = [
      block(const SectionLabel('Administrar')),
      block(
        SectionCard(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              _subscriptionsRow(context, subs),
              const Divider(indent: 70, height: 1),
              _budgetsRow(context, statuses),
            ],
          ),
        ),
      ),
    ];
    final caps = [
      block(
        SectionLabel(
          'Topes del mes',
          trailing: statuses.isEmpty
              ? null
              : TextButton(
                  onPressed: () => _openBudgets(context),
                  child: const Text('Ver todos'),
                ),
        ),
      ),
      block(_Caps(statuses: statuses)),
    ];

    const gap = SizedBox(height: 24, width: 24);
    final Widget layout = wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [...summary, gap, ...upcoming, gap, ...manage],
                ),
              ),
              gap,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: caps,
                ),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...summary,
              gap,
              ...upcoming,
              gap,
              ...caps,
              gap,
              ...manage,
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
          child: layout,
        ),
      ],
    );
  }

  Widget _subscriptionsRow(BuildContext context, SubscriptionProvider subs) {
    final due = subs.dueSoon();
    final active = subs.active;
    return _PlanningRow(
      key: const ValueKey('open-subscriptions'),
      icon: Icons.autorenew_rounded,
      color: subscriptionAccent(context),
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
      onTap: () => _openSubscriptions(context),
    );
  }

  Widget _budgetsRow(BuildContext context, List<BudgetStatus> statuses) {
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
      onTap: () => _openBudgets(context),
    );
  }
}

/// Lo comprometido cada mes en suscripciones y cómo van los topes.
class _Summary extends StatelessWidget {
  const _Summary({required this.subs, required this.statuses});

  final SubscriptionProvider subs;
  final List<BudgetStatus> statuses;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final active = subs.active.length;
    final spent = statuses.fold<double>(0, (sum, s) => sum + s.spent);
    final limit = statuses.fold<double>(0, (sum, s) => sum + s.budget.limit);
    final over = statuses.where((s) => s.level == BudgetLevel.over).length;

    Widget stat(String label, Widget value, String note, {Color? noteColor}) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: textTheme.labelMedium),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: value,
            ),
            const SizedBox(height: 4),
            Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall?.copyWith(
                color: noteColor ?? tokens.textMuted,
                fontWeight: noteColor == null ? null : FontWeight.w600,
              ),
            ),
          ],
        );

    return WaveCard(
      accent: tokens.brand,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: stat(
              'Suscripciones',
              AnimatedAmount(
                value: subs.monthlyTotal,
                style: textTheme.headlineSmall?.copyWith(
                  color: subscriptionAccent(context),
                ),
              ),
              active == 0
                  ? 'Ninguna activa'
                  : '${active == 1 ? '1 activa' : '$active activas'} · al mes',
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: stat(
              'Gastado en topes',
              AnimatedAmount(
                value: spent,
                style: textTheme.headlineSmall?.copyWith(
                  color: over > 0
                      ? tokens.negative
                      : RecordKind.expense.accent(context),
                ),
              ),
              statuses.isEmpty
                  ? 'Sin topes definidos'
                  : over > 0
                  ? over == 1
                        ? '1 tope superado'
                        : '$over topes superados'
                  : 'de ${formatCop(limit)}',
              noteColor: over > 0 ? tokens.negative : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// Cobros de los próximos 7 días, o los ya vencidos.
class _Upcoming extends StatelessWidget {
  const _Upcoming({required this.due});

  final List<Subscription> due;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final accent = subscriptionAccent(context);
    if (due.isEmpty) {
      return SectionCard(
        child: Row(
          children: [
            AccentIcon(icon: Icons.event_available_rounded, color: accent),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'No hay cobros en los próximos 7 días.',
                style: textTheme.bodyMedium?.copyWith(color: tokens.textMuted),
              ),
            ),
          ],
        ),
      );
    }
    final now = DateTime.now();
    return SectionCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (i, s) in due.indexed) ...[
            if (i > 0) const Divider(indent: 70, height: 1),
            InkWell(
              onTap: () => _openSubscriptions(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    AccentIcon(icon: Icons.autorenew_rounded, color: accent),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            chargeWhen(s.daysUntil(now)),
                            style: textTheme.bodySmall?.copyWith(
                              color: s.daysUntil(now) <= 0
                                  ? tokens.negative
                                  : tokens.textMuted,
                              fontWeight: s.daysUntil(now) <= 0
                                  ? FontWeight.w600
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      formatCop(s.amount),
                      style: textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Cada tope con su barra de avance, del más apretado al más holgado.
class _Caps extends StatelessWidget {
  const _Caps({required this.statuses});

  final List<BudgetStatus> statuses;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final accent = RecordKind.expense.accent(context);
    if (statuses.isEmpty) {
      return SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AccentIcon(icon: Icons.speed_rounded, color: accent),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'Ponle un límite mensual a una categoría y te avisamos '
                    'cuando te acerques.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: accent),
                onPressed: () => _openBudgets(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Poner un tope'),
              ),
            ),
          ],
        ),
      );
    }
    return SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (final s in statuses)
            InkWell(
              onTap: () => _openBudgets(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.budget.category,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          '${formatCop(s.spent)} de ${formatCop(s.budget.limit)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: tokens.textMuted,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    BudgetBar(
                      ratio: s.ratio,
                      color: budgetColor(context, s.level),
                      height: 6,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      budgetLeftText(s),
                      style: textTheme.bodySmall?.copyWith(
                        color: s.level == BudgetLevel.ok
                            ? tokens.textMuted
                            : budgetColor(context, s.level),
                        fontWeight: s.level == BudgetLevel.ok
                            ? null
                            : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fila que abre un módulo de planificación.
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
