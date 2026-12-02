import 'package:fino_app/provider/report_service.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/widgets/report_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Servicio sin red: guarda los informes en memoria y anota las peticiones.
class FakeReportService implements ReportService {
  FakeReportService(this.reports);

  List<MonthlyReport> reports;
  final requests = <(String, bool)>[];

  @override
  SupabaseClient get client => throw UnimplementedError();

  @override
  bool get signedIn => true;

  @override
  Future<List<MonthlyReport>> list() async => reports;

  @override
  Future<MonthlyReport> generate(
    ReportPeriod period,
    Map<String, Object?> stats, {
    bool regenerate = false,
  }) async {
    requests.add((period.key, regenerate));
    final previous = reports.where((r) => r.period == period).firstOrNull;
    return MonthlyReport(
      period,
      '<p>nuevo</p>',
      generations: (previous?.generations ?? 0) + 1,
    );
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  final current = ReportPeriod.current();

  Future<void> pumpCard(WidgetTester tester, FakeReportService service) async {
    await tester.pumpWidget(
      Provider<ReportService?>.value(
        value: service,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReportCard(stats: (_) => {'income': 100}),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('la clave del período distingue un mes de un rango', () {
    final nov = DateTime(2026, 11);
    expect(ReportPeriod.month(nov).key, '2026-11');
    final range = ReportPeriod(DateTime(2026, 9), nov);
    expect(range.key, '2026-09_2026-11');
    expect(range.months, 3);
    expect(ReportPeriod.parse('2026-09_2026-11'), range);
    expect(ReportPeriod(DateTime(2025, 11), DateTime(2026, 1)).months, 3);
  });

  test('nombra el período en palabras', () {
    expect(
      reportPeriodName(ReportPeriod.month(DateTime(2026, 11))),
      'noviembre de 2026',
    );
    expect(
      reportPeriodName(ReportPeriod(DateTime(2026, 9), DateTime(2026, 11))),
      'septiembre a noviembre de 2026',
    );
    expect(
      reportPeriodName(ReportPeriod(DateTime(2025, 11), DateTime(2026, 1))),
      'noviembre de 2025 a enero de 2026',
    );
  });

  testWidgets('regenera el informe del período tras confirmar', (tester) async {
    final service = FakeReportService([MonthlyReport(current, '<p>viejo</p>')]);
    await pumpCard(tester, service);

    expect(find.text('Ver informe'), findsOneWidget);
    expect(find.text('Puedes regenerarlo 2 veces más.'), findsOneWidget);

    await tester.tap(find.text('Regenerar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Regenerar el informe?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Regenerar'));
    await tester.pump();

    expect(service.requests, [(current.key, true)]);
  });

  testWidgets('sin cupo no deja regenerar', (tester) async {
    final service = FakeReportService([
      MonthlyReport(
        current,
        '<p>viejo</p>',
        generations: ReportService.maxGenerations,
      ),
    ]);
    await pumpCard(tester, service);

    expect(
      find.text('Ya usaste las regeneraciones de este informe.'),
      findsOneWidget,
    );
    final button = tester.widget<OutlinedButton>(
      find.ancestor(
        of: find.text('Regenerar'),
        matching: find.byWidgetPredicate((w) => w is OutlinedButton),
      ),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('genera el informe de los últimos 3 meses', (tester) async {
    final service = FakeReportService([MonthlyReport(current, '<p>mes</p>')]);
    await pumpCard(tester, service);

    // El informe del mes ya existe; el de 3 meses todavía no.
    await tester.tap(find.byKey(const ValueKey('report-period')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Últimos 3 meses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elegir'));
    await tester.pumpAndSettle();

    final quarter = ReportPeriod(
      DateTime(current.from.year, current.from.month - 2),
      current.to,
    );
    expect(find.text('Generar informe'), findsOneWidget);
    expect(
      find.text('Informe de ${reportPeriodName(current)}'),
      findsOneWidget,
    );

    await tester.tap(find.text('Generar informe'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Generar'));
    await tester.pump();

    expect(service.requests, [(quarter.key, false)]);
  });

  testWidgets('no deja elegir un rango al revés', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: PeriodDialog(
            initial: ReportPeriod(DateTime(2026, 11), DateTime(2026, 9)),
            now: DateTime(2026, 12, 2),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('"Desde" no puede ser después de "Hasta".'),
      findsOneWidget,
    );
    final choose = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Elegir'),
    );
    expect(choose.onPressed, isNull);
  });
}
