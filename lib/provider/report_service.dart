import 'package:supabase_flutter/supabase_flutter.dart';

/// Informe mensual ya generado.
class MonthlyReport {
  const MonthlyReport(this.month, this.html);

  /// Mes del informe, "AAAA-MM".
  final String month;
  final String html;
}

/// Informe mensual con IA. Lo genera la función `monthly-report` de
/// Supabase, que guarda la clave de OpenRouter y permite uno por mes.
class ReportService {
  const ReportService(this.client);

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
        .select('month, html')
        .eq('status', 'ready')
        .order('month', ascending: false);
    return [
      for (final row in rows)
        MonthlyReport(row['month'] as String, row['html'] as String),
    ];
  }

  /// Genera el informe del mes con [stats], o devuelve el que ya existe.
  /// Lanza [ReportException] con un mensaje para el usuario.
  Future<MonthlyReport> generate(Map<String, Object?> stats) async {
    try {
      final response = await client.functions.invoke(
        'monthly-report',
        body: {'stats': stats},
      );
      final data = response.data as Map<String, dynamic>;
      return MonthlyReport(data['month'] as String, data['html'] as String);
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
