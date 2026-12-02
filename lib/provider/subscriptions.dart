import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/subscription.dart';
import 'package:fino_app/provider/item_store.dart';
import 'package:fino_app/provider/record_provider.dart';

const subscriptionsBoxName = 'subscriptionsBox';

/// Suscripciones del usuario.
class SubscriptionProvider extends ItemStore<Subscription> {
  SubscriptionProvider() : super('subscription', subscriptionsBoxName);

  /// Categoría del gasto si la suscripción no tiene una.
  static const defaultCategory = 'Servicios';

  /// Días antes del cobro desde los que se avisa.
  static const soonDays = 7;

  @override
  Map<String, Object?> encode(Subscription item) => item.toJson();

  @override
  Subscription? decode(String id, Map<String, dynamic> json) =>
      Subscription.fromJson(id, json);

  /// Activas primero y, dentro de cada grupo, por fecha del próximo cobro.
  List<Subscription> get all => items.values.toList()
    ..sort((a, b) {
      if (a.active != b.active) return a.active ? -1 : 1;
      final byDate = a.nextCharge.compareTo(b.nextCharge);
      return byDate != 0 ? byDate : a.name.compareTo(b.name);
    });

  List<Subscription> get active => all.where((s) => s.active).toList();

  double get monthlyTotal => active.fold(0, (sum, s) => sum + s.monthlyCost);

  /// Activas que se cobran en los próximos [soonDays] días o ya vencieron.
  List<Subscription> dueSoon([DateTime? now]) => [
    for (final s in active)
      if (s.daysUntil(now ?? DateTime.now()) <= soonDays) s,
  ];

  Future<void> put(Subscription s) => save(s.id, s);

  Future<void> delete(Subscription s) => remove(s.id);

  /// Registra el cobro como gasto con la fecha del cobro (o hoy, si aún no
  /// llega) y pasa la suscripción al cobro siguiente.
  Future<void> markPaid(
    Subscription s,
    RecordProvider<Expense> expenses, [
    DateTime? now,
  ]) async {
    final today = now ?? DateTime.now();
    final date = s.nextCharge.isAfter(today) ? today : s.nextCharge;
    await expenses.add(
      Expense(
        name: s.name,
        amount: s.amount,
        date: date,
        category: s.category ?? defaultCategory,
        note: 'Suscripción',
        id: newRecordId(),
      ),
    );
    await put(s.copyWith(nextCharge: s.followingCharge));
  }
}
