/// Tope de gasto mensual para una categoría de gastos.
class CategoryBudget {
  const CategoryBudget({required this.category, required this.limit});

  final String category;

  /// Máximo que se quiere gastar al mes.
  final double limit;

  Map<String, Object?> toJson() => {'category': category, 'limit': limit};

  static CategoryBudget? fromJson(Map<String, dynamic> json) {
    final category = json['category'], limit = json['limit'];
    if (category is! String || limit is! num || limit <= 0) return null;
    return CategoryBudget(category: category, limit: limit.toDouble());
  }
}

enum BudgetLevel { ok, near, over }

/// Cómo va un tope en el mes.
class BudgetStatus {
  const BudgetStatus(this.budget, this.spent);

  /// Desde esta fracción del tope se avisa que está cerca.
  static const nearRatio = 0.8;

  final CategoryBudget budget;
  final double spent;

  double get ratio => spent / budget.limit;
  double get left => budget.limit - spent;

  BudgetLevel get level => spent > budget.limit
      ? BudgetLevel.over
      : ratio >= nearRatio
      ? BudgetLevel.near
      : BudgetLevel.ok;
}
