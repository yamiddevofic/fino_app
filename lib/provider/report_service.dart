import 'package:supabase_flutter/supabase_flutter.dart';

/// Informe mensual ya generado.
class MonthlyReport {
  const MonthlyReport(this.month, this.html, {this.generations = 1});

  /// Mes del informe, "AAAA-MM".
  final String month;
  final String html;

  /// Veces que se generó el informe de este mes, contando la primera.
  final int generations;

  /// Regeneraciones que quedan este mes.
  int get regenerationsLeft =>
      (ReportService.maxGenerations - generations).clamp(0, 99);
}

/// Informe mensual con IA. Lo genera la función `monthly-report` de
/// Supabase, que guarda la clave de OpenRouter y permite uno por mes, que
/// se puede regenerar hasta completar [maxGenerations].
class ReportService {
  const ReportService(this.client);

  /// Igual que MAX_GENERATIONS en la función; el servidor tiene la última
  /// palabra.
  static const maxGenerations = 3;

  final SupabaseClient client;

  bool get signedIn => client.auth.currentUser != null;

  /// Mes actual, "AAAA-MM".
  static String currentMonth([DateTime? now]) {
    final d = now ?? DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}';
  }

  /// Informes ya generados, del más reciente al más antiguo.
  Future<List<MonthlyReport>> list() async {
    final rows = await client
        .from('ai_reports')
        .select('month, html, generations')
        // Mientras se regenera, el informe anterior sigue disponible.
        .not('html', 'is', null)
        .order('month', ascending: false);
    return [
      for (final row in rows)
        MonthlyReport(
          row['month'] as String,
          row['html'] as String,
          generations: (row['generations'] as int?) ?? 1,
        ),
    ];
  }

  /// Genera el informe del mes con [stats], o devuelve el que ya existe.
  /// Con [regenerate] lo reemplaza por uno nuevo con las cifras actuales.
  /// Lanza [ReportException] con un mensaje para el usuario.
  Future<MonthlyReport> generate(
    Map<String, Object?> stats, {
    bool regenerate = false,
  }) async {
    try {
      final response = await client.functions.invoke(
        'monthly-report',
        body: {'stats': stats, 'regenerate': regenerate},
      );
      final data = response.data as Map<String, dynamic>;
      return MonthlyReport(
        data['month'] as String,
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
