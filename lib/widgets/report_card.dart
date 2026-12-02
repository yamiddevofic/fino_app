import 'package:fino_app/provider/report_service.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/report_view.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Nombre del mes de un informe: "noviembre de 2026".
String reportMonthName(String month) {
  final [year, m] = month.split('-').map(int.parse).toList();
  return DateFormat.yMMMM('es').format(DateTime(year, m));
}

/// Tarjeta del informe mensual con IA: generarlo (una vez al mes, con
/// algunas regeneraciones) y abrir los ya generados.
class ReportCard extends StatefulWidget {
  const ReportCard({super.key, required this.stats});

  /// Resumen del mes que se envía a la IA, calculado al pedirlo.
  final Map<String, Object?> Function() stats;

  @override
  State<ReportCard> createState() => _ReportCardState();
}

class _ReportCardState extends State<ReportCard> {
  List<MonthlyReport>? _reports;
  String? _error;
  bool _busy = false;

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

  /// Genera el informe del mes; si [current] existe, lo regenera.
  Future<void> _generate([MonthlyReport? current]) async {
    final service = _service;
    if (service == null) return;
    final regenerate = current != null;
    final left = current?.regenerationsLeft ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          regenerate
              ? '¿Regenerar el informe del mes?'
              : '¿Generar el informe del mes?',
        ),
        content: Text(
          regenerate
              ? 'Se hará un informe nuevo con tus cifras de hoy y reemplazará '
                    'al actual. ${left == 1 ? 'Es la última vez que puedes regenerarlo' : 'Puedes regenerarlo $left veces más'} '
                    'este mes.'
              : 'Es uno por mes, y luego puedes regenerarlo '
                    '${ReportService.maxGenerations - 1} veces. Saldrá mejor '
                    'cerca de fin de mes, cuando tengas todos tus registros.'
                    '\n\nA la IA se envía solo el resumen de tus '
                    'estadísticas, no tus registros.',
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
        widget.stats(),
        regenerate: regenerate,
      );
      if (!mounted) return;
      setState(() {
        _reports = [
          report,
          ...?_reports?.where((r) => r.month != report.month),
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
    final month = ReportService.currentMonth();
    final reports = _reports ?? const <MonthlyReport>[];
    final current = reports.where((r) => r.month == month).firstOrNull;
    final past = reports.where((r) => r.month != month).toList();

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
                      Text(
                        'Informe del mes con IA',
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        !service.signedIn
                            ? 'Inicia sesión con tu cuenta para usarlo.'
                            : current != null
                            ? 'Tu informe de ${reportMonthName(month)} está listo.'
                            : 'Consejos personalizados con tus cifras del '
                                  'mes y cuánto podrías ahorrar. Uno por mes.',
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
                    0 => 'Ya usaste las regeneraciones de este mes.',
                    1 => 'Puedes regenerarlo 1 vez más este mes.',
                    final n => 'Puedes regenerarlo $n veces más este mes.',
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
              for (final r in past)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history_rounded),
                  title: Text('Informe de ${reportMonthName(r.month)}'),
                  onTap: () => _open(r),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Informe a pantalla completa, con exportación a PDF.
class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key, required this.report});

  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    final fileName = 'fino-informe-${report.month}';
    return Scaffold(
      appBar: AppBar(
        title: Text('Informe de ${reportMonthName(report.month)}'),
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
