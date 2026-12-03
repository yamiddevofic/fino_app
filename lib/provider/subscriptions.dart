import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/subscription.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/item_store.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/subscription_detector.dart';

const subscriptionsBoxName = 'subscriptionsBox';

/// Suscripciones del usuario: las que detecta en [expenses] y las que el
/// usuario guardó (al editar una detectada o al agregarla a mano).
class SubscriptionProvider extends ItemStore<Subscription> {
  SubscriptionProvider({this.expenses, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super('subscription', subscriptionsBoxName) {
    expenses?.addListener(notifyListeners);
  }

  /// Gastos donde se buscan las suscripciones y sus pagos.
  final RecordProvider<Expense>? expenses;
  final DateTime Function() _clock;

  List<Subscription>? _all;
  DateTime? _allDay;

  /// Categoría del gasto si la suscripción no tiene una.
  static const defaultCategory = 'Servicios';

  /// Días antes del cobro desde los que se avisa.
  static const soonDays = 7;

  @override
  Map<String, Object?> encode(Subscription item) => item.toJson();

  @override
  Subscription? decode(String id, Map<String, dynamic> json) =>
      Subscription.fromJson(id, json);

  @override
  void notifyListeners() {
    _all = null;
    super.notifyListeners();
  }

  @override
  void dispose() {
    expenses?.removeListener(notifyListeners);
    super.dispose();
  }

  /// Las guardadas (al día con los pagos registrados en Gastos) y las
  /// detectadas; activas primero y, dentro de cada grupo, por fecha del
  /// próximo cobro. Las quitadas no aparecen.
  List<Subscription> get all {
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    if (_all != null && _allDay == today) return _all!;
    final stored = items.values;
    final records = expenses?.records ?? const <Expense>[];
    _allDay = today;
    return _all = [
      for (final s in stored)
        if (!s.dismissed) withPayments(s, records, now),
      ...detectSubscriptions(
        records,
        now: now,
        skip: {for (final s in stored) categoryKey(s.name)},
      ),
    ]..sort(_order);
  }

  static int _order(Subscription a, Subscription b) {
    if (a.active != b.active) return a.active ? -1 : 1;
    final byDate = a.nextCharge.compareTo(b.nextCharge);
    return byDate != 0 ? byDate : a.name.compareTo(b.name);
  }

  /// Detectadas que el usuario aún no revisó.
  List<Subscription> get detected => all.where((s) => s.detected).toList();

  List<Subscription> get active => all.where((s) => s.active).toList();

  double get monthlyTotal => active.fold(0, (sum, s) => sum + s.monthlyCost);

  /// Activas que se cobran en los próximos [soonDays] días o ya vencieron.
  List<Subscription> dueSoon([DateTime? now]) => [
    for (final s in active)
      if (s.daysUntil(now ?? DateTime.now()) <= soonDays) s,
  ];

  /// Guarda [s]. Una detectada se guarda con un id nuevo y deja de
  /// detectarse.
  Future<void> put(Subscription s) {
    final saved = s.detected
        ? s.copyWith(id: newRecordId(), detectedCharges: null)
        : s;
    return save(saved.id, saved);
  }

  /// Quita [s] de la lista. Queda anotada como quitada para que su nombre
  /// no se vuelva a detectar en los gastos.
  Future<void> delete(Subscription s) => put(s.copyWith(dismissed: true));

  /// Deshace [delete]: una detectada se vuelve a detectar y una guardada
  /// vuelve tal como estaba.
  Future<void> restore(Subscription s) async {
    if (!s.detected) return put(s);
    final key = categoryKey(s.name);
    for (final MapEntry(key: id, value: item) in items.entries) {
      if (item.dismissed && categoryKey(item.name) == key) await remove(id);
    }
  }

  /// Registra el cobro como gasto con la fecha del cobro (o hoy, si aún no
  /// llega) y pasa la suscripción al cobro siguiente. Una detectada pasa
  /// sola al ver el gasto nuevo.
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
    if (!s.detected) await put(s.copyWith(nextCharge: s.followingCharge));
  }
}
