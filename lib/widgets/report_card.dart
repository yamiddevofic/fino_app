import 'package:fino_app/provider/report_service.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/report_view.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Nombre del período de un informe: "noviembre de 2026", "septiembre a
/// noviembre de 2026" o "noviembre de 2025 a enero de 2026".
String reportPeriodName(ReportPeriod period) {
  final full = DateFormat.yMMMM('es');
  if (period.months == 1) return full.format(period.from);
  final from = period.from.year == period.to.year
      ? DateFormat.MMMM('es').format(period.from)
      : full.format(period.from);
  return '$from a ${full.format(period.to)}';
}

/// Tarjeta del informe con IA: elegir el mes o los meses, generarlo (con
/// algunas regeneraciones por período) y abrir los ya generados.
class ReportCard extends StatefulWidget {
  const ReportCard({super.key, required this.stats});

  /// Resumen del período que se envía a la IA, calculado al pedirlo.
  final Map<String, Object?> Function(ReportPeriod period) stats;

  @override
  State<ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<ReportCard> {
  List<MonthlyReport>? _reports;
  String? _error;
  bool _busy = false;
  ReportPeriod _period = ReportPeriod.current();

  ReportService? get _service => context.read<ReportService?>();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final service = _service;
    if (service == null || !service.signedIn) return;
    try {
      final reports = await service.list();
      if (mounted) setState(() => _reports = reports);
    } on Exception {
      if (mounted) setState(() => _error = 'No hay conexión.');
    }
  }

  Future<void> _pickPeriod() async {
    final period = await showDialog<ReportPeriod>(
      context: context,
      builder: (_) => PeriodDialog(initial: _period),
    );
    if (period != null && mounted) {
      setState(() {
        _period = period;
        _error = null;
      });
    }
  }

  /// Genera el informe del período elegido; si [current] existe, lo
  /// regenera.
  Future<void> _generate([MonthlyReport? current]) async {
    final service = _service;
    if (service == null) return;
    final period = _period;
    final name = reportPeriodName(period);
    final regenerate = current != null;
    final left = current?.regenerationsLeft ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          regenerate ? '¿Regenerar el informe?' : '¿Generar el informe?',
        ),
        content: Text(
          [
            regenerate
                ? 'Se hará un informe nuevo de $name con tus cifras de hoy y '
                      'reemplazará al actual. ${left == 1 ? 'Es la última vez que puedes regenerarlo.' : 'Puedes regenerarlo $left veces más.'}'
                : 'Informe de $name. Luego puedes regenerarlo '
                      '${ReportService.maxGenerations - 1} veces.',
            if (!regenerate && period.includesCurrentMonth())
              'Como el mes aún no termina, saldrá mejor cerca de fin de '
                  'mes, cuando tengas todos tus registros.',
            if (!regenerate)
              'A la IA se envía solo el resumen de tus estadísticas, no tus '
                  'registros.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Ahora no'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(regenerate ? 'Regenerar' : 'Generar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final report = await service.generate(
        period,
        widget.stats(period),
        regenerate: regenerate,
      );
      if (!mounted) return;
      setState(() {
        _reports = [
          report,
          ...?_reports?.where((r) => r.period != report.period),
        ];
      });
      _open(report);
    } on ReportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(MonthlyReport report) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => ReportScreen(report: report)));

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ReportService?>();
    if (service == null) return const SizedBox.shrink();
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final reports = _reports ?? const <MonthlyReport>[];
    final current = reports.where((r) => r.period == _period).firstOrNull;
    final others = reports.where((r) => r.period != _period).toList();

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: SectionCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                AccentIcon(
                  icon: Icons.auto_awesome_rounded,
                  color: tokens.brand,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Informe con IA', style: textTheme.titleSmall),
                      const SizedBox(height: 2),
                      Text(
                        !service.signedIn
                            ? 'Inicia sesión con tu cuenta para usarlo.'
                            : 'Consejos personalizados con tus cifras y '
                                  'cuánto podrías ahorrar. Elige un mes o '
                                  'varios.',
                        style: textTheme.bodySmall?.copyWith(
                          color: tokens.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: textTheme.bodySmall?.copyWith(color: tokens.negative),
              ),
            ],
            if (service.signedIn) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                key: const ValueKey('report-period'),
                onPressed: _busy ? null : _pickPeriod,
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                ),
                icon: const Icon(Icons.date_range_rounded),
                label: Text(_capitalize(reportPeriodName(_period))),
              ),
              const SizedBox(height: 10),
              if (current != null) ...[
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : () => _open(current),
                        icon: const Icon(Icons.article_outlined),
                        label: const Text('Ver informe'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _busy || current.regenerationsLeft == 0
                          ? null
                          : () => _generate(current),
                      icon: _busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded),
                      label: Text(_busy ? 'Regenerando…' : 'Regenerar'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  switch (current.regenerationsLeft) {
                    0 => 'Ya usaste las regeneraciones de este informe.',
                    1 => 'Puedes regenerarlo 1 vez más.',
                    final n => 'Puedes regenerarlo $n veces más.',
                  },
                  style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
                ),
              ] else
                FilledButton.icon(
                  onPressed: _busy || _reports == null ? null : _generate,
                  icon: _busy
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome_rounded),
                  label: Text(
                    _busy ? 'Generando… (hasta 1 minuto)' : 'Generar informe',
                  ),
                ),
              if (others.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final r in others)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.history_rounded),
                    title: Text('Informe de ${reportPeriodName(r.period)}'),
                    onTap: () => _open(r),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Elige el período del informe: atajos comunes o un rango de meses.
class PeriodDialog extends StatefulWidget {
  const PeriodDialog({super.key, required this.initial, this.now});

  final ReportPeriod initial;

  /// Fecha de hoy; las pruebas la fijan.
  final DateTime? now;

  /// Meses hacia atrás que se pueden elegir; igual que MAX_MONTHS_BACK en
  /// la función.
  static const monthsBack = 24;

  @override
  State<PeriodDialog> createState() => _PeriodDialogState();
}

class _PeriodDialogState extends State<PeriodDialog> {
  late DateTime _from = widget.initial.from;
  late DateTime _to = widget.initial.to;

  DateTime get _current => ReportPeriod.current(widget.now).from;

  /// Meses elegibles, del más reciente al más antiguo.
  List<DateTime> get _options => [
    for (var i = 0; i < PeriodDialog.monthsBack; i++)
      DateTime(_current.year, _current.month - i),
  ];

  Map<String, ReportPeriod> get _presets {
    final c = _current;
    return {
      'Este mes': ReportPeriod.month(c),
      'Mes pasado': ReportPeriod.month(DateTime(c.year, c.month - 1)),
      'Últimos 3 meses': ReportPeriod(DateTime(c.year, c.month - 2), c),
      'Últimos 6 meses': ReportPeriod(DateTime(c.year, c.month - 5), c),
      'Este año': ReportPeriod(DateTime(c.year), c),
    };
  }

  String? get _problem {
    if (_from.isAfter(_to)) return '"Desde" no puede ser después de "Hasta".';
    if (ReportPeriod(_from, _to).months > ReportPeriod.maxMonths) {
      return 'Elige como máximo ${ReportPeriod.maxMonths} meses.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final selected = ReportPeriod(_from, _to);
    final label = DateFormat.yMMMM('es');
    Widget monthField(
      String text,
      DateTime value,
      ValueChanged<DateTime> onChanged,
    ) => DropdownButtonFormField<DateTime>(
      initialValue: value,
      decoration: InputDecoration(labelText: text),
      isExpanded: true,
      items: [
        for (final m in _options)
          DropdownMenuItem(value: m, child: Text(_capitalize(label.format(m)))),
      ],
      onChanged: (m) {
        if (m != null) setState(() => onChanged(m));
      },
    );

    return AlertDialog(
      title: const Text('Período del informe'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final MapEntry(key: name, value: period)
                      in _presets.entries)
                    ChoiceChip(
                      label: Text(name),
                      selected: selected == period,
                      showCheckmark: false,
                      onSelected: (_) => setState(() {
                        _from = period.from;
                        _to = period.to;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              // La clave obliga a reconstruir los campos al usar un atajo.
              Row(
                key: ValueKey(selected.key),
                children: [
                  Expanded(child: monthField('Desde', _from, (m) => _from = m)),
                  const SizedBox(width: 12),
                  Expanded(child: monthField('Hasta', _to, (m) => _to = m)),
                ],
              ),
              if (_problem case final problem?) ...[
                const SizedBox(height: 12),
                Text(
                  problem,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTokens.of(context).negative,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _problem == null
              ? () => Navigator.pop(context, selected)
              : null,
          child: const Text('Elegir'),
        ),
      ],
    );
  }
}

/// Informe a pantalla completa, con exportación a PDF.
class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key, required this.report});

  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    final fileName = 'fino-informe-${report.period.key}';
    return Scaffold(
      appBar: AppBar(
        title: Text('Informe de ${reportPeriodName(report.period)}'),
        actions: [
          if (!ReportView.hasOwnExport)
            TextButton.icon(
              onPressed: () => ReportView.exportPdf(report.html, fileName),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Exportar PDF'),
            ),
        ],
      ),
      body: ReportView(html: report.html, fileName: fileName),
    );
  }
}
