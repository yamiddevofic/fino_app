import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/models/budget.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/settlement.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/screen/budgets_screen.dart';
import 'package:fino_app/widgets/charts.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/price_dialog.dart';
import 'package:fino_app/widgets/record_form_sheet.dart';
import 'package:fino_app/widgets/record_tile.dart';
import 'package:fino_app/widgets/swipe_to_delete.dart';
import 'package:fino_app/widgets/wave_card.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Pantalla de una sección (ingresos, gastos, deudas o compras): total,
/// filtro por mes y lista de registros.
class RecordsScreen<T extends FinanceRecord> extends StatefulWidget {
  const RecordsScreen({super.key, required this.kind});

  final RecordKind kind;

  @override
  State<RecordsScreen<T>> createState() => _RecordsScreenState<T>();
}

/// Filtro activo: `null` es "Todo", [_noDate] son los registros sin fecha y
/// cualquier otra fecha es el primer día de un mes.
final _noDate = DateTime(0);

class _RecordsScreenState<T extends FinanceRecord>
    extends State<RecordsScreen<T>> {
  DateTime? _month;

  RecordKind get kind => widget.kind;

  bool _matches(FinanceRecord r) {
    final month = _month;
    if (month == null) return true;
    final date = r.date;
    if (month == _noDate) return date == null;
    return date != null && date.year == month.year && date.month == month.month;
  }

  Future<void> _add() async {
    final provider = context.read<RecordProvider<T>>();
    final record = await showRecordForm<T>(
      context,
      kind: kind,
      builder: provider.builder,
    );
    if (record == null) return;
    await provider.add(record);
    if (record is Expense && mounted) _warnBudget(record);
  }

  /// Avisa si el gasto [record] dejó su categoría cerca o por encima del
  /// tope del mes.
  void _warnBudget(Expense record) {
    final date = record.date ?? DateTime.now();
    final now = DateTime.now();
    if (date.year != now.year || date.month != now.month) return;
    final status = context.read<BudgetProvider>().statusOf(
      record.category,
      context.read<RecordProvider<Expense>>().records,
    );
    if (status == null || status.level == BudgetLevel.ok) return;
    final over = status.level == BudgetLevel.over;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          over
              ? 'Pasaste el tope de ${status.budget.category}: '
                    '${formatCop(status.spent)} de ${formatCop(status.budget.limit)}.'
              : 'Llevas el ${(status.ratio * 100).round()} % del tope de '
                    '${status.budget.category}. ${budgetLeftText(status)}.',
        ),
      ),
    );
  }

  Future<void> _edit(T original) async {
    final provider = context.read<RecordProvider<T>>();
    final updated = await showRecordForm<T>(
      context,
      kind: kind,
      builder: provider.builder,
      initial: original,
    );
    if (updated != null) await provider.update(original, updated);
  }

  Future<void> _toggleSettled(T record) async {
    final records = context.read<RecordProvider<T>>();
    final expenses = context.read<RecordProvider<Expense>>();
    final messenger = ScaffoldMessenger.of(context);

    double? price;
    if (!record.done && record.pricePending) {
      price = await showPriceDialog(
        context,
        itemName: record.name,
        accent: kind.accent(context),
      );
      if (price == null) return;
    }

    final settling = !record.done;
    final amount = price ?? record.amount;
    await toggleSettled(
      records: records,
      expenses: expenses,
      kind: kind,
      record: record,
      price: price,
    );

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            settling
                ? 'Se registró un gasto de ${formatCop(amount)}'
                : 'Se quitó el gasto de ${formatCop(amount)}',
          ),
        ),
      );
  }

  Future<void> _delete(T record) async {
    final provider = context.read<RecordProvider<T>>();
    final messenger = ScaffoldMessenger.of(context);
    final copy = await provider.delete(record);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Se eliminó "${copy.name}"'),
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: () => provider.add(copy),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final accent = kind.accent(context);
    final textTheme = Theme.of(context).textTheme;
    final all = context.watch<RecordProvider<T>>().records;

    final months = <DateTime>{
      for (final r in all)
        if (r.date != null) DateTime(r.date!.year, r.date!.month),
    }.toList()..sort((a, b) => b.compareTo(a));
    final hasUndated = all.any((r) => r.date == null);
    if (_month != null &&
        !months.contains(_month) &&
        !(_month == _noDate && hasUndated)) {
      _month = null;
    }

    final visible = all.where(_matches).toList();
    // En deudas y compras el total relevante es lo que falta: lo pagado ya
    // está registrado como gasto.
    final total = visible
        .where((r) => !kind.canMarkDone || !r.done)
        .fold<double>(0, (s, r) => s + r.amount);
    final totalLabel = kind.canMarkDone
        ? kind == RecordKind.debt
              ? 'Por pagar'
              : 'Por comprar'
        : 'Total de ${kind.title.toLowerCase()}';
    final monthLabel = DateFormat.yMMMM('es');

    // La barra de navegación se dibuja encima del contenido (extendBody),
    // así que su alto llega aquí como relleno inferior.
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final wide = isWideLayout(context);

    final summary = FadeSlideIn(
      child: WaveCard(
        accent: accent,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _month == null
                        ? totalLabel
                        : _month == _noDate
                        ? '$totalLabel · sin fecha'
                        : '$totalLabel · ${monthLabel.format(_month!)}',
                    style: textTheme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: AnimatedAmount(
                      value: total,
                      style: textTheme.headlineMedium?.copyWith(color: accent),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _countLabel(visible),
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            AccentIcon(icon: kind.icon, color: accent, size: 52),
          ],
        ),
      ),
    );

    final hasFilters = months.isNotEmpty || hasUndated;
    final chips = [
      _filterChip('Todo', null, accent),
      for (final m in months)
        _filterChip(
          _capitalize(
            DateFormat(
              m.year == DateTime.now().year ? 'MMMM' : 'MMM y',
              'es',
            ).format(m),
          ),
          m,
          accent,
        ),
      if (hasUndated) _filterChip('Sin fecha', _noDate, accent),
    ];

    final list = visible.isEmpty
        ? EmptyState(
            color: accent,
            title: 'Aún no hay ${kind.title.toLowerCase()}',
            message:
                'Toca "Agregar ${kind.singular}" para registrar el primero.',
          )
        : SectionCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < visible.length; i++) ...[
                  if (i > 0) const Divider(indent: 70, height: 1),
                  FadeSlideIn(
                    key: ObjectKey(visible[i]),
                    index: i,
                    child: _dismissible(visible[i]),
                  ),
                ],
              ],
            ),
          );

    final List<Widget> slivers;
    if (wide) {
      // Dos columnas: el resumen, el filtro y el reparto por categoría a la
      // izquierda; la lista completa a la derecha.
      final byCategory = _categoryTotals(visible);
      slivers = [
        SliverToBoxAdapter(
          child: ContentWidth(
            maxWidth: wideContentMaxWidth,
            child: Padding(
              padding: EdgeInsets.fromLTRB(32, 8, 32, bottomInset + 168),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 380,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        summary,
                        if (hasFilters) ...[
                          const SizedBox(height: 24),
                          const SectionLabel('Mes'),
                          Wrap(runSpacing: 8, children: chips),
                        ],
                        // Sin categorías el reparto no aporta nada.
                        if (byCategory.any((e) => e.$1 != null)) ...[
                          const SizedBox(height: 24),
                          const SectionLabel('Por categoría'),
                          _CategoryBreakdown(kind: kind, totals: byCategory),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 24),
                  Expanded(child: list),
                ],
              ),
            ),
          ),
        ),
      ];
    } else {
      slivers = [
        SliverToBoxAdapter(
          child: ContentWidth(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: summary,
            ),
          ),
        ),
        if (hasFilters)
          SliverToBoxAdapter(
            child: ContentWidth(
              child: SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                  children: chips,
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: ContentWidth(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 168),
              child: list,
            ),
          ),
        ),
      ];
    }

    return Stack(
      children: [
        CustomScrollView(slivers: slivers),
        Positioned(
          right: wide ? 32 : 20,
          bottom: bottomInset + (wide ? 24 : 16),
          child: FloatingActionButton.extended(
            heroTag: kind.name,
            backgroundColor: accent,
            foregroundColor: kind.onAccent(context),
            onPressed: _add,
            icon: const Icon(Icons.add_rounded),
            label: Text(
              'Agregar ${kind.singular}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
      ],
    );
  }

  /// Suma por categoría de los registros visibles, de mayor a menor. En
  /// deudas y compras solo cuenta lo pendiente, igual que el total.
  List<(String?, double)> _categoryTotals(List<T> records) {
    final totals = <String?, double>{};
    for (final r in records) {
      if (kind.canMarkDone && r.done) continue;
      totals[r.category] = (totals[r.category] ?? 0) + r.amount;
    }
    return [
      for (final e in totals.entries)
        if (e.value > 0) (e.key, e.value),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
  }

  Widget _dismissible(T record) => SwipeToDelete(
    key: ObjectKey(record),
    onDelete: () => _delete(record),
    child: RecordTile(
      record: record,
      kind: kind,
      onTap: () => _edit(record),
      onToggleDone: kind.canMarkDone ? () => _toggleSettled(record) : null,
    ),
  );

  /// "5 registros"; en deudas y compras añade cuántas faltan:
  /// "5 registros · 2 pendientes" o "5 registros · todas canceladas".
  String _countLabel(List<T> records) {
    final count = records.length == 1
        ? '1 registro'
        : '${records.length} registros';
    if (!kind.canMarkDone || records.isEmpty) return count;
    final pending = records.where((r) => !r.done).length;
    if (pending == 0) return '$count · todas ${kind.doneLabel!.toLowerCase()}s';
    final label = kind.pendingLabel!.toLowerCase();
    // "pendiente" lleva plural; "por comprar" no cambia.
    final plural = pending == 1 || label.contains(' ') ? label : '${label}s';
    return '$count · $pending $plural';
  }

  Widget _filterChip(String label, DateTime? value, Color accent) {
    final selected = _month == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        selectedColor: accent.withValues(alpha: 0.16),
        labelStyle: TextStyle(
          color: selected ? accent : AppTokens.of(context).text,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
        ),
        onSelected: (_) => setState(() => _month = value),
      ),
    );
  }
}

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Reparto del total por categoría, con una barra proporcional a la mayor.
class _CategoryBreakdown extends StatelessWidget {
  const _CategoryBreakdown({required this.kind, required this.totals});

  final RecordKind kind;
  final List<(String?, double)> totals;

  /// Categorías que se muestran; el resto se agrupa en "Otras".
  static const _maxRows = 6;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final accent = kind.accent(context);
    final textTheme = Theme.of(context).textTheme;

    final rows = totals.length <= _maxRows
        ? totals
        : [
            ...totals.take(_maxRows - 1),
            (
              'Otras',
              totals.skip(_maxRows - 1).fold<double>(0, (s, e) => s + e.$2),
            ),
          ];
    final max = rows.first.$2;

    return SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (final (category, amount) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              child: Row(
                children: [
                  AccentIcon(
                    icon: kind.iconFor(category),
                    color: accent,
                    size: 32,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                category ?? 'Sin categoría',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodyMedium,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              formatCop(amount),
                              style: textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                fontFeatures: tabularFigures,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: max > 0 ? amount / max : 0,
                            minHeight: 4,
                            color: accent,
                            backgroundColor: tokens.surfaceMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
