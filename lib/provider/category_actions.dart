import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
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
