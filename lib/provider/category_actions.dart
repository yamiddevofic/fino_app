import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/category_advisor.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/record_provider.dart';

/// Pasa la categoría [from] a [to] en la sección [kind] y devuelve cuántos
/// registros cambiaron.
///
/// Si [to] ya existe (sin contar tildes ni mayúsculas) las dos se fusionan
/// y [from] desaparece de la lista; si no, [from] se renombra. [from] puede
/// ser también una categoría que ya no está en la lista pero sigue en
/// algunos registros.
Future<int> moveCategory<T extends FinanceRecord>({
  required CategoryProvider categories,
  required RecordProvider<T> records,
  required RecordKind kind,
  required String from,
  required String to,
}) async {
  final match = categories.find(kind, to);
  // Cambiar solo mayúsculas o tildes de la misma categoría es renombrarla.
  final existing = match == from ? null : match;
  final target = existing ?? to.trim();
  if (target == from) return 0;

  if (existing != null) {
    if (categories.isCustom(kind, from)) await categories.remove(kind, from);
  } else if (categories.isCustom(kind, from)) {
    await categories.rename(kind, from, target);
  } else {
    await categories.add(kind, target);
  }
  return records.recategorize(from, target);
}

/// Aplica las propuestas aceptadas de [adviseCategories]: primero las
/// fusiones, luego las asignaciones y al final quita las categorías sin uso.
Future<void> applySuggestions<T extends FinanceRecord>({
  required CategoryProvider categories,
  required RecordProvider<T> records,
  required RecordKind kind,
  required Iterable<CategorySuggestion> suggestions,
}) async {
  for (final s in suggestions.whereType<MergeCategories>()) {
    for (final from in s.from) {
      await moveCategory(
        categories: categories,
        records: records,
        kind: kind,
        from: from,
        to: s.into,
      );
    }
  }
  final assigns = suggestions.whereType<AssignCategory>().toList();
  for (final s in assigns) {
    // La categoría propuesta puede venir de una fusión que no se aceptó.
    if (categories.find(kind, s.category) == null) {
      await categories.add(kind, s.category);
    }
  }
  await records.setCategories({
    for (final s in assigns)
      s.recordId: categories.find(kind, s.category) ?? s.category,
  });
  for (final s in suggestions.whereType<RemoveUnused>()) {
    await categories.remove(kind, s.name);
  }
}
