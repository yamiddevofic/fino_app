/// Cada cuánto se cobra una suscripción.
enum BillingCycle {
  monthly('Mensual', 'mes', 1),
  quarterly('Trimestral', 'trimestre', 3),
  yearly('Anual', 'año', 12);

  const BillingCycle(this.label, this.per, this.months);

  final String label;

  /// Unidad para "$ 20.000 / mes".
  final String per;
  final int months;
}

/// Un servicio que se cobra cada cierto tiempo (streaming, gimnasio,
/// software). No cuenta en el balance hasta que se registra el pago, que
/// lo convierte en un gasto.
class Subscription {
  const Subscription({
    required this.id,
    required this.name,
    required this.amount,
    required this.cycle,
    required this.nextCharge,
    int? billingDay,
    this.category,
    this.note,
    this.active = true,
    this.dismissed = false,
    this.detectedCharges,
  }) : billingDay = billingDay ?? 0;

  final String id;
  final String name;
  final double amount;
  final BillingCycle cycle;

  /// Fecha del próximo cobro (sin hora).
  final DateTime nextCharge;

  /// Día del mes en que se cobra; recuerda el 31 aunque un mes lo recorte
  /// al 30 o al 28. 0 si se toma de [nextCharge].
  final int billingDay;

  /// Categoría del gasto que se registra al pagar.
  final String? category;
  final String? note;

  /// Pausada o cancelada: no suma al costo ni avisa de cobros.
  final bool active;

  /// Quitada por el usuario: no se muestra y su nombre no se vuelve a
  /// detectar en los gastos.
  final bool dismissed;

  /// Cobros encontrados en los gastos si la detectó la app y el usuario aún
  /// no la guardó; `null` en las guardadas. No se guarda.
  final int? detectedCharges;

  bool get detected => detectedCharges != null;

  /// Día del mes en que se cobra.
  int get chargeDay => _day;

  /// Costo equivalente por mes.
  double get monthlyCost => amount / cycle.months;

  int get _day => billingDay > 0 ? billingDay : nextCharge.day;

  /// Días que faltan para el cobro; negativo si ya pasó.
  int daysUntil(DateTime now) =>
      nextCharge.difference(DateTime(now.year, now.month, now.day)).inDays;

  /// Fecha del cobro siguiente a [nextCharge].
  DateTime get followingCharge {
    final month = nextCharge.month + cycle.months;
    final lastDay = DateTime(nextCharge.year, month + 1, 0).day;
    return DateTime(nextCharge.year, month, _day.clamp(1, lastDay));
  }

  Subscription copyWith({
    String? id,
    String? name,
    double? amount,
    BillingCycle? cycle,
    DateTime? nextCharge,
    int? billingDay,
    Object? category = _keep,
    Object? note = _keep,
    bool? active,
    bool? dismissed,
    Object? detectedCharges = _keep,
  }) => Subscription(
    id: id ?? this.id,
    name: name ?? this.name,
    amount: amount ?? this.amount,
    cycle: cycle ?? this.cycle,
    nextCharge: nextCharge ?? this.nextCharge,
    billingDay: billingDay ?? this.billingDay,
    category: identical(category, _keep) ? this.category : category as String?,
    note: identical(note, _keep) ? this.note : note as String?,
    active: active ?? this.active,
    dismissed: dismissed ?? this.dismissed,
    detectedCharges: identical(detectedCharges, _keep)
        ? this.detectedCharges
        : detectedCharges as int?,
  );

  Map<String, Object?> toJson() => {
    'name': name,
    'amount': amount,
    'cycle': cycle.name,
    'next_charge': _date(nextCharge),
    'billing_day': _day,
    'category': category,
    'note': note,
    'active': active,
    if (dismissed) 'dismissed': true,
  };

  /// `null` si faltan datos o tienen otro tipo.
  static Subscription? fromJson(String id, Map<String, dynamic> json) {
    final name = json['name'], amount = json['amount'];
    final next = DateTime.tryParse('${json['next_charge']}');
    if (name is! String || amount is! num || next == null) return null;
    return Subscription(
      id: id,
      name: name,
      amount: amount.toDouble(),
      cycle:
          BillingCycle.values.asNameMap()[json['cycle']] ??
          BillingCycle.monthly,
      nextCharge: DateTime(next.year, next.month, next.day),
      billingDay: switch (json['billing_day']) {
        final int d when d >= 1 && d <= 31 => d,
        _ => null,
      },
      category: json['category'] as String?,
      note: json['note'] as String?,
      active: json['active'] as bool? ?? true,
      dismissed: json['dismissed'] == true,
    );
  }
}

const _keep = Object();

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
