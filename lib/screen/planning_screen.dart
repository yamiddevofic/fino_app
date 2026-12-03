import 'package:fino_app/models/budget.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/screen/budgets_screen.dart';
import 'package:fino_app/screen/subscriptions_screen.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/subscription_calendar.dart';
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
    // Cada sección abre su módulo desde el título; el detalle (vencidas,
    // topes superados) ya se ve en el calendario y en las barras.
    Widget manage(String key, VoidCallback onPressed) => TextButton(
      key: ValueKey(key),
      onPressed: onPressed,
      child: const Text('Administrar'),
    );

    final calendar = [
      block(
        SectionLabel(
          'Calendario de cobros',
          trailing: manage(
            'open-subscriptions',
            () => _openSubscriptions(context),
          ),
        ),
      ),
      block(
        subs.active.isEmpty
            ? const _NoSubscriptions()
            : SubscriptionCalendar(
                subscriptions: subs.all,
                onOpen: (s) => editSubscription(context, s),
              ),
      ),
    ];
    final caps = [
      block(
        SectionLabel(
          'Topes del mes',
          trailing: manage('open-budgets', () => _openBudgets(context)),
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
                  children: calendar,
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
            children: [...calendar, gap, ...caps],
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
}

/// Sin suscripciones activas, el calendario no tiene nada que mostrar.
class _NoSubscriptions extends StatelessWidget {
  const _NoSubscriptions();

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SectionCard(
      child: Row(
        children: [
          AccentIcon(
            icon: Icons.calendar_month_rounded,
            color: subscriptionAccent(context),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              'Aquí verás en qué día se cobra cada suscripción. Las '
              'detectamos solas en tus gastos.',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: tokens.textMuted),
            ),
          ),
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
