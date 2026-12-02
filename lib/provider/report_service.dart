import 'package:supabase_flutter/supabase_flutter.dart';

/// Período de un informe: un mes o un rango de meses seguidos.
class ReportPeriod {
  ReportPeriod(DateTime from, DateTime to)
    : from = DateTime(from.year, from.month),
      to = DateTime(to.year, to.month);

  ReportPeriod.month(DateTime month) : this(month, month);

  /// El mes en curso.
  factory ReportPeriod.current([DateTime? now]) =>
      ReportPeriod.month(now ?? DateTime.now());

  /// Lee la clave del servidor: "2026-11" o "2026-09_2026-11".
  factory ReportPeriod.parse(String key) {
    DateTime month(String s) {
      final [y, m] = s.split('-').map(int.parse).toList();
      return DateTime(y, m);
    }

    final parts = key.split('_');
    return ReportPeriod(month(parts.first), month(parts.last));
  }

  /// Primer y último mes del período.
  final DateTime from;
  final DateTime to;

  /// Máximo de meses de un informe; igual que MAX_PERIOD_MONTHS en la
  /// función.
  static const maxMonths = 12;

  int get months => (to.year - from.year) * 12 + to.month - from.month + 1;

  /// Clave con la que el servidor guarda el informe.
  String get key =>
      months == 1 ? monthKey(from) : '${monthKey(from)}_${monthKey(to)}';

  /// Si el período llega hasta el mes en curso, que aún no termina.
  bool includesCurrentMonth([DateTime? now]) {
    final current = ReportPeriod.current(now).to;
    return !to.isBefore(current);
  }

  static String monthKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  @override
  bool operator ==(Object other) => other is ReportPeriod && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// Informe ya generado de un período.
class MonthlyReport {
  const MonthlyReport(this.period, this.html, {this.generations = 1});

  final ReportPeriod period;
  final String html;

  /// Veces que se generó el informe de este mes, contando la primera.
  final int generations;

  /// Regeneraciones que quedan este mes.
  int get regenerationsLeft =>
      (ReportService.maxGenerations - generations).clamp(0, 99);
}

/// Informe con IA de un mes o de varios. Lo genera la función
/// `monthly-report` de Supabase, que guarda la clave de OpenRouter y permite
/// uno por período, que se puede regenerar hasta completar
/// [maxGenerations].
class ReportService {
  const ReportService(this.client);

  /// Igual que MAX_GENERATIONS en la función; el servidor tiene la última
  /// palabra.
  static const maxGenerations = 3;

  final SupabaseClient client;

  bool get signedIn => client.auth.currentUser != null;

  /// Informes ya generados, del más reciente al más antiguo (por su último
  /// mes).
  Future<List<MonthlyReport>> list() async {
    final rows = await client
        .from('ai_reports')
        .select('month, html, generations')
        // Mientras se regenera, el informe anterior sigue disponible.
        .not('html', 'is', null);
    return [
      for (final row in rows)
        MonthlyReport(
          ReportPeriod.parse(row['month'] as String),
          row['html'] as String,
          generations: (row['generations'] as int?) ?? 1,
        ),
    ]..sort((a, b) {
      final byEnd = b.period.to.compareTo(a.period.to);
      return byEnd != 0 ? byEnd : a.period.months.compareTo(b.period.months);
    });
  }

  /// Genera el informe de [period] con [stats] (calculadas para ese
  /// período), o devuelve el que ya existe. Con [regenerate] lo reemplaza
  /// por uno nuevo con las cifras actuales. Lanza [ReportException] con un
  /// mensaje para el usuario.
  Future<MonthlyReport> generate(
    ReportPeriod period,
    Map<String, Object?> stats, {
    bool regenerate = false,
  }) async {
    try {
      final response = await client.functions.invoke(
        'monthly-report',
        body: {
          'stats': stats,
          'regenerate': regenerate,
          'period': {
            'from': ReportPeriod.monthKey(period.from),
            'to': ReportPeriod.monthKey(period.to),
          },
        },
      );
      final data = response.data as Map<String, dynamic>;
      return MonthlyReport(
        ReportPeriod.parse(data['month'] as String),
        data['html'] as String,
        generations: (data['generations'] as int?) ?? 1,
      );
    } on FunctionException catch (e) {
      final details = e.details;
      throw ReportException(
        details is Map && details['error'] is String
            ? details['error'] as String
            : 'No se pudo generar el informe. Intenta más tarde.',
      );
    } on Exception {
      throw const ReportException('No hay conexión. Intenta más tarde.');
    }
  }
}

class ReportException implements Exception {
  const ReportException(this.message);

  final String message;

  @override
  String toString() => message;
}
