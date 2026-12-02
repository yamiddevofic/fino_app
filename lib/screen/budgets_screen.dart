import 'package:fino_app/models/budget.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/amount_field.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/swipe_to_delete.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Color de un tope según cómo va: verde, ámbar o rojo.
Color budgetColor(BuildContext context, BudgetLevel level) {
  final tokens = AppTokens.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (level) {
    BudgetLevel.ok => tokens.positive,
    BudgetLevel.near =>
      dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
    BudgetLevel.over => tokens.negative,
  };
}

/// "Te quedan $ 20.000" o "Te pasaste $ 5.000".
String budgetLeftText(BudgetStatus s) => s.left >= 0
    ? 'Te quedan ${formatCop(s.left)}'
    : 'Te pasaste ${formatCop(-s.left)}';

class BudgetsScreen extends StatelessWidget {
  const BudgetsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final budgets = context.watch<BudgetProvider>();
    final expenses = context.watch<RecordProvider<Expense>>().records;
    final accent = RecordKind.expense.accent(context);
    final statuses = budgets.status(expenses);
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(title: const Text('Topes de gasto')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'budgets',
        backgroundColor: accent,
        foregroundColor: RecordKind.expense.onAccent(context),
        onPressed: () => _edit(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text(
          'Agregar tope',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, bottom + 96),
        children: [
          ContentWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (statuses.isEmpty)
                  SectionCard(
                    child: EmptyState(
                      color: accent,
                      title: 'Sin topes',
                      message:
                          'Define cuánto quieres gastar al mes en una '
                          'categoría y te avisamos al acercarte.',
                    ),
                  )
                else ...[
                  FadeSlideIn(child: _Overview(statuses: statuses)),
                  const SizedBox(height: 24),
                  SectionLabel(DateFormat.yMMMM('es').format(DateTime.now())),
                  for (final (i, s) in statuses.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: FadeSlideIn(
                        index: i + 1,
                        child: SwipeToDelete(
                          key: ValueKey(s.budget.category),
                          onDelete: () => _delete(context, s.budget),
                          child: BudgetCard(
                            status: s,
                            onTap: () => _edit(context, s.budget),
                          ),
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

  Future<void> _edit(BuildContext context, [CategoryBudget? initial]) async {
    final budgets = context.read<BudgetProvider>();
    final taken = budgets.items.values.map((b) => b.category).toSet();
    final options = context
        .read<CategoryProvider>()
        .all(RecordKind.expense)
        .where((c) => c == initial?.category || !taken.contains(c))
        .toList();
    if (options.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Todas las categorías ya tienen tope.')),
      );
      return;
    }
    final result = await showModalBottomSheet<CategoryBudget>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => BudgetForm(initial: initial, categories: options),
    );
    if (result == null) return;
    if (initial != null && initial.category != result.category) {
      await budgets.delete(initial.category);
    }
    await budgets.put(result);
  }

  Future<void> _delete(BuildContext context, CategoryBudget budget) async {
    final budgets = context.read<BudgetProvider>();
    final messenger = ScaffoldMessenger.of(context);
    await budgets.delete(budget.category);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Quitaste el tope de ${budget.category}.'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => budgets.put(budget),
        ),
      ),
    );
  }
}

/// Total de los topes del mes.
class _Overview extends StatelessWidget {
  const _Overview({required this.statuses});

  final List<BudgetStatus> statuses;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final limit = statuses.fold(0.0, (sum, s) => sum + s.budget.limit);
    final spent = statuses.fold(0.0, (sum, s) => sum + s.spent);
    final over = statuses.where((s) => s.level == BudgetLevel.over).length;
    final near = statuses.where((s) => s.level == BudgetLevel.near).length;
    final total = BudgetStatus(
      CategoryBudget(category: '', limit: limit),
      spent,
    );
    final color = budgetColor(context, total.level);
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Gastado este mes en categorías con tope',
            style: textTheme.bodyMedium?.copyWith(color: tokens.textMuted),
          ),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: formatCop(spent),
                  style: textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: '  de ${formatCop(limit)}',
                  style: textTheme.bodyMedium?.copyWith(
                    color: tokens.textMuted,
                  ),
                ),
              ],
            ),
            style: const TextStyle(fontFeatures: tabularFigures),
          ),
          const SizedBox(height: 14),
          BudgetBar(ratio: total.ratio, color: color, height: 10),
          const SizedBox(height: 12),
          Text(
            over > 0
                ? '$over ${over == 1 ? 'categoría pasó' : 'categorías pasaron'} su tope'
                      '${near > 0 ? ' y $near ${near == 1 ? 'está cerca' : 'están cerca'}' : ''}.'
                : near > 0
                ? '$near ${near == 1 ? 'categoría está cerca' : 'categorías están cerca'} de su tope.'
                : 'Vas dentro de todos tus topes.',
            style: textTheme.bodySmall?.copyWith(
              color: over > 0
                  ? tokens.negative
                  : near > 0
                  ? budgetColor(context, BudgetLevel.near)
                  : tokens.positive,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Barra de progreso redondeada de un tope; se llena animada.
class BudgetBar extends StatelessWidget {
  const BudgetBar({
    super.key,
    required this.ratio,
    required this.color,
    this.height = 8,
  });

  final double ratio;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: ratio.clamp(0, 1)),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, value, _) => LinearProgressIndicator(
          value: value,
          minHeight: height,
          color: color,
          backgroundColor: tokens.surfaceMuted,
        ),
      ),
    );
  }
}

/// Tarjeta de un tope: categoría, barra y lo que queda.
class BudgetCard extends StatelessWidget {
  const BudgetCard({super.key, required this.status, this.onTap});

  final BudgetStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final s = status;
    final color = budgetColor(context, s.level);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AccentIcon(
                    icon: RecordKind.expense.iconFor(s.budget.category),
                    color: RecordKind.expense.accent(context),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.budget.category, style: textTheme.titleSmall),
                        const SizedBox(height: 2),
                        Text(
                          '${formatCop(s.spent)} de ${formatCop(s.budget.limit)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: tokens.textMuted,
                            fontFeatures: tabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${(s.ratio * 100).round()} %',
                      style: textTheme.labelMedium?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              BudgetBar(ratio: s.ratio, color: color),
              const SizedBox(height: 8),
              Text(
                budgetLeftText(s),
                style: textTheme.bodySmall?.copyWith(
                  color: s.level == BudgetLevel.over
                      ? tokens.negative
                      : tokens.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Formulario para crear o editar un tope.
class BudgetForm extends StatefulWidget {
  const BudgetForm({super.key, this.initial, required this.categories});

  final CategoryBudget? initial;

  /// Categorías que se pueden elegir (las que aún no tienen tope).
  final List<String> categories;

  @override
  State<BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends State<BudgetForm> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: AmountField.initialText(widget.initial?.limit),
  );
  late String _category = widget.initial?.category ?? widget.categories.first;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      CategoryBudget(category: _category, limit: parseAmount(_amount.text)!),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final accent = RecordKind.expense.accent(context);
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.initial == null ? 'Nuevo tope' : 'Editar tope',
                style: textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                'Lo máximo que quieres gastar al mes en una categoría.',
                style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
              ),
              const SizedBox(height: 20),
              AmountField(
                controller: _amount,
                accent: accent,
                autofocus: widget.initial == null,
                label: 'Tope mensual',
              ),
              const SizedBox(height: 20),
              Text('Categoría', style: textTheme.labelMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in widget.categories)
                    ChoiceChip(
                      avatar: Icon(
                        RecordKind.expense.iconFor(c),
                        size: 18,
                        color: _category == c ? accent : tokens.textMuted,
                      ),
                      label: Text(c),
                      selected: _category == c,
                      showCheckmark: false,
                      selectedColor: accent.withValues(alpha: 0.16),
                      labelStyle: TextStyle(
                        color: _category == c ? accent : tokens.text,
                        fontWeight: _category == c
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                      onSelected: (_) => setState(() => _category = c),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              SheetSubmitButton(
                label: widget.initial == null ? 'Agregar' : 'Guardar cambios',
                accent: accent,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
