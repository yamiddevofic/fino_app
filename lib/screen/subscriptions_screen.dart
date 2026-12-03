import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/models/subscription.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/amount_field.dart';
import 'package:fino_app/widgets/charts.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/subscription_calendar.dart';
import 'package:fino_app/widgets/swipe_to_delete.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Color de acento de las suscripciones.
Color subscriptionAccent(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF22D3EE)
    : const Color(0xFF0891B2);

/// "Hoy", "Mañana", "En 3 días", "Vencida hace 2 días".
String chargeWhen(int days) => switch (days) {
  0 => 'Hoy',
  1 => 'Mañana',
  -1 => 'Venció ayer',
  < 0 => 'Venció hace ${-days} días',
  _ => 'En $days días',
};

String _chargesText(Subscription s) =>
    s.detectedCharges == 1 ? 'un gasto' : '${s.detectedCharges} gastos';

/// Abre el formulario para crear una suscripción, o para revisar y guardar
/// [initial], y guarda el resultado.
Future<void> editSubscription(
  BuildContext context, [
  Subscription? initial,
]) async {
  final subs = context.read<SubscriptionProvider>();
  final result = await showModalBottomSheet<Subscription>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SubscriptionForm(initial: initial),
  );
  if (result != null) await subs.put(result);
}

class SubscriptionsScreen extends StatelessWidget {
  const SubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final subs = context.watch<SubscriptionProvider>();
    final accent = subscriptionAccent(context);
    final all = subs.all;
    final detected = subs.detected.length;
    final due = subs.dueSoon();
    final dueIds = {for (final s in due) s.id};
    final later = [
      for (final s in all)
        if (!dueIds.contains(s.id)) s,
    ];
    final bottom = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Suscripciones'),
        actions: [
          IconButton(
            key: const ValueKey('add-subscription'),
            tooltip: 'Agregar una a mano',
            onPressed: () => _edit(context),
            icon: const Icon(Icons.add_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, bottom + 96),
        children: [
          ContentWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FadeSlideIn(
                  child: _Summary(subs: subs, accent: accent),
                ),
                const SizedBox(height: 16),
                if (detected > 0) ...[
                  FadeSlideIn(
                    index: 1,
                    child: _DetectedNote(count: detected, accent: accent),
                  ),
                  const SizedBox(height: 8),
                ],
                if (subs.active.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const SectionLabel('Calendario'),
                  FadeSlideIn(
                    index: 1,
                    child: SubscriptionCalendar(
                      subscriptions: all,
                      onOpen: (s) => _edit(context, s),
                      showMonthList: false,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                const SizedBox(height: 8),
                if (all.isEmpty)
                  SectionCard(
                    child: Column(
                      children: [
                        EmptyState(
                          color: accent,
                          title: 'Aún no vemos suscripciones',
                          message:
                              'Las detectamos solas en tus gastos: un mismo '
                              'nombre que se cobra cada mes, trimestre o año '
                              'con un monto parecido, como Netflix o el '
                              'gimnasio.',
                        ),
                        TextButton.icon(
                          style: TextButton.styleFrom(foregroundColor: accent),
                          onPressed: () => _edit(context),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Agregar una a mano'),
                        ),
                      ],
                    ),
                  )
                else ...[
                  if (due.isNotEmpty) ...[
                    const SectionLabel('Próximos cobros'),
                    FadeSlideIn(
                      index: 1,
                      child: SectionCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (final (i, s) in due.indexed) ...[
                              if (i > 0) const Divider(indent: 70, height: 1),
                              SwipeToDelete(
                                key: ValueKey('due-${s.id}'),
                                onDelete: () => _delete(context, s),
                                child: _SubscriptionTile(
                                  subscription: s,
                                  onTap: () => _edit(context, s),
                                  onPay: () => _pay(context, s),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  if (later.isNotEmpty) ...[
                    SectionLabel(due.isEmpty ? 'Todas' : 'Más adelante'),
                    FadeSlideIn(
                      index: 2,
                      child: SectionCard(
                        padding: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (final (i, s) in later.indexed) ...[
                              if (i > 0) const Divider(indent: 70, height: 1),
                              SwipeToDelete(
                                key: ValueKey(s.id),
                                onDelete: () => _delete(context, s),
                                child: _SubscriptionTile(
                                  subscription: s,
                                  onTap: () => _edit(context, s),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, [Subscription? initial]) =>
      editSubscription(context, initial);

  Future<void> _pay(BuildContext context, Subscription s) async {
    final subs = context.read<SubscriptionProvider>();
    final expenses = context.read<RecordProvider<Expense>>();
    final messenger = ScaffoldMessenger.of(context);
    await subs.markPaid(s, expenses);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Registramos ${formatCop(s.amount)} de ${s.name} en Gastos.',
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context, Subscription s) async {
    final subs = context.read<SubscriptionProvider>();
    final messenger = ScaffoldMessenger.of(context);
    await subs.delete(s);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          s.detected
              ? 'Quitamos ${s.name}: no la volveremos a sugerir.'
              : 'Eliminaste ${s.name}.',
        ),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => subs.restore(s),
        ),
      ),
    );
  }
}

/// Aviso de las suscripciones que se encontraron en los gastos.
class _DetectedNote extends StatelessWidget {
  const _DetectedNote({required this.count, required this.accent});

  final int count;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.22)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.auto_awesome_rounded, size: 20, color: accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: count == 1
                        ? 'Encontramos 1 suscripción en tus gastos. '
                        : 'Encontramos $count suscripciones en tus gastos. ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const TextSpan(
                    text:
                        'Toca una para revisarla o deslízala si no es una '
                        'suscripción.',
                  ),
                ],
              ),
              style: textTheme.bodySmall?.copyWith(color: tokens.text),
            ),
          ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.subs, required this.accent});

  final SubscriptionProvider subs;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final active = subs.active;
    final next = active.isEmpty ? null : active.first;
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AccentIcon(icon: Icons.autorenew_rounded, color: accent),
              const SizedBox(width: 12),
              Text(
                'Pagas al mes',
                style: textTheme.bodyMedium?.copyWith(color: tokens.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AnimatedAmount(
            value: subs.monthlyTotal,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: tabularFigures,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              '${formatCop(subs.monthlyTotal * 12)} al año',
              active.length == 1 ? '1 activa' : '${active.length} activas',
            ].join(' · '),
            style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
          ),
          if (next != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.event_rounded, size: 18, color: accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Próximo cobro: ${next.name}, '
                      '${chargeWhen(next.daysUntil(DateTime.now())).toLowerCase()}',
                      style: textTheme.bodySmall?.copyWith(color: tokens.text),
                    ),
                  ),
                  Text(
                    formatCop(next.amount),
                    style: textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SubscriptionTile extends StatelessWidget {
  const _SubscriptionTile({
    required this.subscription,
    required this.onTap,
    this.onPay,
  });

  final Subscription subscription;
  final VoidCallback onTap;

  /// Si se da, muestra el botón para registrar el pago.
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final s = subscription;
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final accent = subscriptionAccent(context);
    final days = s.daysUntil(DateTime.now());
    final late = days < 0;
    final details = s.active
        ? '${DateFormat.MMMd('es').format(s.nextCharge)} · ${chargeWhen(days)}'
        : 'Pausada';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Opacity(
              opacity: s.active ? 1 : 0.45,
              child: AccentIcon(
                icon: RecordKind.expense.iconFor(
                  s.category ?? SubscriptionProvider.defaultCategory,
                ),
                color: accent,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          s.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            color: s.active ? tokens.text : tokens.textMuted,
                          ),
                        ),
                      ),
                      if (s.detected) ...[
                        const SizedBox(width: 6),
                        Tooltip(
                          message: 'Detectada en tus gastos',
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            size: 15,
                            color: accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: late && s.active
                          ? tokens.negative
                          : tokens.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatCop(s.amount),
                  style: textTheme.titleSmall?.copyWith(
                    fontFeatures: tabularFigures,
                  ),
                ),
                Text(
                  '/ ${s.cycle.per}',
                  style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
                ),
              ],
            ),
            if (onPay != null) ...[
              const SizedBox(width: 8),
              IconButton.filledTonal(
                style: IconButton.styleFrom(
                  backgroundColor: accent.withValues(alpha: 0.14),
                  foregroundColor: accent,
                ),
                tooltip: 'Registrar pago de ${s.name}',
                onPressed: onPay,
                icon: const Icon(Icons.check_rounded),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Formulario para crear o editar una suscripción.
class SubscriptionForm extends StatefulWidget {
  const SubscriptionForm({super.key, this.initial});

  final Subscription? initial;

  @override
  State<SubscriptionForm> createState() => _SubscriptionFormState();
}

class _SubscriptionFormState extends State<SubscriptionForm> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: AmountField.initialText(widget.initial?.amount),
  );
  late final _name = TextEditingController(text: widget.initial?.name);
  late BillingCycle _cycle = widget.initial?.cycle ?? BillingCycle.monthly;
  late DateTime _next = widget.initial?.nextCharge ?? _today();
  late String? _category =
      widget.initial?.category ?? SubscriptionProvider.defaultCategory;
  late bool _active = widget.initial?.active ?? true;

  bool get _editing => widget.initial != null;
  bool get _detected => widget.initial?.detected ?? false;

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  @override
  void dispose() {
    _amount.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      helpText: 'Próximo cobro',
      initialDate: _next,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 5),
    );
    if (picked != null) setState(() => _next = picked);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final changedDate = _next != widget.initial?.nextCharge;
    final base =
        widget.initial ??
        Subscription(
          id: newRecordId(),
          name: '',
          amount: 0,
          cycle: _cycle,
          nextCharge: _next,
        );
    Navigator.pop(
      context,
      base.copyWith(
        name: _name.text.trim(),
        amount: parseAmount(_amount.text),
        cycle: _cycle,
        nextCharge: _next,
        // Si se elige otra fecha, ese pasa a ser el día de cobro.
        billingDay: changedDate || !_editing ? _next.day : null,
        category: _category,
        active: _active,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final accent = subscriptionAccent(context);
    final textTheme = Theme.of(context).textTheme;
    final categories = context.watch<CategoryProvider>().all(
      RecordKind.expense,
    );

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
                _detected
                    ? 'Suscripción detectada'
                    : _editing
                    ? 'Editar suscripción'
                    : 'Nueva suscripción',
                style: textTheme.titleLarge,
              ),
              if (_detected) ...[
                const SizedBox(height: 4),
                Text(
                  'La encontramos en ${_chargesText(widget.initial!)} '
                  'con este nombre. Revisa los datos y guárdala.',
                  style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
                ),
              ],
              const SizedBox(height: 20),
              AmountField(
                controller: _amount,
                accent: accent,
                autofocus: !_editing,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('subscription-name'),
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nombre',
                  hintText: 'Netflix, gimnasio, iCloud…',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Ingresa un nombre'
                    : null,
              ),
              const SizedBox(height: 20),
              Text('Se cobra', style: textTheme.labelMedium),
              const SizedBox(height: 8),
              SegmentedButton<BillingCycle>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  selectedBackgroundColor: accent.withValues(alpha: 0.16),
                  selectedForegroundColor: accent,
                ),
                segments: [
                  for (final c in BillingCycle.values)
                    ButtonSegment(value: c, label: Text(c.label)),
                ],
                selected: {_cycle},
                onSelectionChanged: (s) => setState(() => _cycle = s.first),
              ),
              const SizedBox(height: 16),
              Material(
                color: tokens.surfaceMuted,
                borderRadius: BorderRadius.circular(14),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: Icon(Icons.event_outlined, color: tokens.textMuted),
                  title: const Text('Próximo cobro'),
                  subtitle: Text(DateFormat.yMMMMd('es').format(_next)),
                  trailing: Icon(Icons.chevron_right, color: tokens.textMuted),
                  onTap: _pickDate,
                ),
              ),
              const SizedBox(height: 20),
              Text('Categoría del gasto', style: textTheme.labelMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in categories)
                    ChoiceChip(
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
                      onSelected: (selected) =>
                          setState(() => _category = selected ? c : null),
                    ),
                ],
              ),
              if (_editing) ...[
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _active,
                  activeThumbColor: accent,
                  onChanged: (v) => setState(() => _active = v),
                  title: const Text('Activa'),
                  subtitle: Text(
                    'Pausada no suma al costo ni avisa de cobros.',
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SheetSubmitButton(
                label: _detected
                    ? 'Guardar'
                    : _editing
                    ? 'Guardar cambios'
                    : 'Agregar',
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
