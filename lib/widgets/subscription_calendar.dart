import 'package:fino_app/models/subscription.dart';
import 'package:fino_app/provider/subscription_calendar.dart';
import 'package:fino_app/screen/subscriptions_screen.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Meses hacia adelante que se pueden ver.
const _monthsAhead = 11;

const _weekdays = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Calendario mensual de los cobros de las suscripciones: cada día con
/// cobros se marca con un punto por suscripción (de color si viene, rojo si
/// venció, gris si ya se pagó). Al tocar un día se ven sus cobros.
class SubscriptionCalendar extends StatefulWidget {
  const SubscriptionCalendar({
    super.key,
    required this.subscriptions,
    required this.onOpen,
    this.showMonthList = true,
  });

  final List<Subscription> subscriptions;

  /// Al tocar un cobro de la lista.
  final ValueChanged<Subscription> onOpen;

  /// Si bajo el calendario se listan todos los cobros del mes. Sin ella solo
  /// se listan los del día elegido.
  final bool showMonthList;

  @override
  State<SubscriptionCalendar> createState() => _SubscriptionCalendarState();
}

class _SubscriptionCalendarState extends State<SubscriptionCalendar> {
  late final DateTime _first = () {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }();
  late DateTime _month = _first;
  DateTime? _selected;

  int get _offset =>
      (_month.year - _first.year) * 12 + _month.month - _first.month;

  void _move(int months) => setState(() {
    _month = DateTime(_month.year, _month.month + months);
    _selected = null;
  });

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final accent = subscriptionAccent(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final charges = chargesInMonth(widget.subscriptions, _month, now: now);
    final byDay = <int, List<CalendarCharge>>{};
    for (final c in charges) {
      byDay.putIfAbsent(c.date.day, () => []).add(c);
    }
    final total = charges.fold<double>(
      0,
      (sum, c) => sum + c.subscription.amount,
    );

    Color colorOf(ChargeStatus status) => switch (status) {
      ChargeStatus.paid => tokens.textMuted,
      ChargeStatus.overdue => tokens.negative,
      ChargeStatus.upcoming => accent,
    };

    final header = Row(
      children: [
        IconButton(
          tooltip: 'Mes anterior',
          onPressed: _offset > 0 ? () => _move(-1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                _capitalize(DateFormat('MMMM y', 'es').format(_month)),
                key: const ValueKey('calendar-month'),
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                charges.isEmpty
                    ? 'Sin cobros'
                    : '${charges.length == 1 ? '1 cobro' : '${charges.length} cobros'}'
                          ' · ${formatCop(total)}',
                style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Mes siguiente',
          onPressed: _offset < _monthsAhead ? () => _move(1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );

    final leading = DateTime(_month.year, _month.month).weekday - 1;
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final weeks = ((leading + days) / 7).ceil();

    Widget cell(int day) {
      final date = DateTime(_month.year, _month.month, day);
      final dayCharges = byDay[day] ?? const <CalendarCharge>[];
      final has = dayCharges.isNotEmpty;
      final selected = _selected == date;
      final isToday = date == today;
      final overdue = dayCharges.any((c) => c.status == ChargeStatus.overdue);
      final allPaid =
          has && dayCharges.every((c) => c.status == ChargeStatus.paid);
      final tone = overdue
          ? tokens.negative
          : allPaid
          ? tokens.textMuted
          : accent;
      return Padding(
        padding: const EdgeInsets.all(2),
        child: Semantics(
          button: has,
          selected: selected,
          label: has
              ? '$day: ${dayCharges.map((c) => c.subscription.name).join(', ')}'
              : null,
          child: Material(
            color: selected
                ? tone
                : has
                ? tone.withValues(alpha: 0.14)
                : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: isToday && !selected
                  ? BorderSide(color: tokens.brand, width: 1.5)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('calendar-day-$day'),
              onTap: has
                  ? () => setState(() => _selected = selected ? null : date)
                  : null,
              child: SizedBox(
                height: 46,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$day',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: has || isToday
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: selected
                            ? onColor(tone)
                            : has
                            ? tone
                            : date.isBefore(today)
                            ? tokens.textMuted
                            : tokens.text,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 5,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final c in dayCharges.take(3))
                            Container(
                              width: 5,
                              height: 5,
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: selected
                                    ? onColor(tone)
                                    : colorOf(c.status),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final grid = Column(
      children: [
        Row(
          children: [
            for (final w in _weekdays)
              Expanded(
                child: Center(
                  child: Text(
                    w,
                    style: textTheme.labelSmall?.copyWith(
                      color: tokens.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var week = 0; week < weeks; week++)
          Row(
            children: [
              for (var weekday = 0; weekday < 7; weekday++)
                Expanded(
                  child: switch (week * 7 + weekday - leading + 1) {
                    final day when day >= 1 && day <= days => cell(day),
                    _ => const SizedBox(height: 50),
                  },
                ),
            ],
          ),
      ],
    );

    final listed = _selected != null
        ? byDay[_selected!.day] ?? const <CalendarCharge>[]
        : widget.showMonthList
        ? charges
        : const <CalendarCharge>[];

    return SectionCard(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: grid,
          ),
          if (listed.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Divider(height: 1),
            const SizedBox(height: 4),
            for (final c in listed)
              _ChargeRow(
                charge: c,
                color: colorOf(c.status),
                now: today,
                onTap: () => widget.onOpen(c.subscription),
              ),
          ] else if (charges.isEmpty) ...[
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                'No hay cobros este mes.',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Un cobro bajo el calendario: fecha, nombre, estado y monto.
class _ChargeRow extends StatelessWidget {
  const _ChargeRow({
    required this.charge,
    required this.color,
    required this.now,
    required this.onTap,
  });

  final CalendarCharge charge;
  final Color color;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final s = charge.subscription;
    final days = charge.date.difference(now).inDays;
    final status = switch (charge.status) {
      ChargeStatus.paid => 'Pagada',
      ChargeStatus.overdue => chargeWhen(days),
      ChargeStatus.upcoming =>
        days <= 7
            ? chargeWhen(days)
            : _capitalize(DateFormat.EEEE('es').format(charge.date)),
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${charge.date.day}',
                    style: textTheme.titleSmall?.copyWith(
                      color: color,
                      fontWeight: FontWeight.w700,
                      height: 1,
                    ),
                  ),
                  Text(
                    DateFormat.MMM(
                      'es',
                    ).format(charge.date).replaceAll('.', ''),
                    style: textTheme.labelSmall?.copyWith(
                      color: color,
                      fontSize: 9,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                      decoration: charge.status == ChargeStatus.paid
                          ? TextDecoration.lineThrough
                          : null,
                      decorationColor: tokens.textMuted,
                      color: charge.status == ChargeStatus.paid
                          ? tokens.textMuted
                          : tokens.text,
                    ),
                  ),
                  Text(
                    status,
                    style: textTheme.bodySmall?.copyWith(
                      color: charge.status == ChargeStatus.upcoming
                          ? tokens.textMuted
                          : color,
                      fontWeight: charge.status == ChargeStatus.overdue
                          ? FontWeight.w600
                          : null,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatCop(s.amount),
              style: textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFeatures: tabularFigures,
                color: charge.status == ChargeStatus.paid
                    ? tokens.textMuted
                    : tokens.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
