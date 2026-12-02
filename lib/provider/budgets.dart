import 'package:fino_app/models/budget.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/item_store.dart';

const budgetsBoxName = 'budgetsBox';

/// Topes de gasto mensuales por categoría. Cada tope se guarda con la
/// clave de su categoría ([categoryKey]), así que hay uno por categoría.
class BudgetProvider extends ItemStore<CategoryBudget> {
  BudgetProvider() : super('budget', budgetsBoxName);

  @override
  Map<String, Object?> encode(CategoryBudget item) => item.toJson();

  @override
  CategoryBudget? decode(String id, Map<String, dynamic> json) =>
      CategoryBudget.fromJson(json);

  CategoryBudget? of(String category) => items[categoryKey(category)];

  Future<void> put(CategoryBudget budget) =>
      save(categoryKey(budget.category), budget);

  Future<void> delete(String category) => remove(categoryKey(category));

  /// Cómo va cada tope en el mes de [now], del más usado al menos usado.
  List<BudgetStatus> status(List<Expense> expenses, [DateTime? now]) {
    final month = now ?? DateTime.now();
    final spent = <String, double>{};
    for (final e in expenses) {
      final date = e.date, category = e.category;
      if (date == null || category == null) continue;
      if (date.year != month.year || date.month != month.month) continue;
      final key = categoryKey(category);
      spent[key] = (spent[key] ?? 0) + e.amount;
    }
    return [
      for (final MapEntry(:key, :value) in items.entries)
        BudgetStatus(value, spent[key] ?? 0),
    ]..sort((a, b) => b.ratio.compareTo(a.ratio));
  }

  /// Cómo va el tope de [category] en el mes de [now], si tiene uno.
  BudgetStatus? statusOf(
    String? category,
    List<Expense> expenses, [
    DateTime? now,
  ]) {
    if (category == null || of(category) == null) return null;
    final key = categoryKey(category);
    return status(
      expenses,
      now,
    ).where((s) => categoryKey(s.budget.category) == key).firstOrNull;
  }
}
