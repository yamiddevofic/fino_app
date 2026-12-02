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
  final requests = <bool>[];

  @override
  SupabaseClient get client => throw UnimplementedError();

  @override
  bool get signedIn => true;

  @override
  Future<List<MonthlyReport>> list() async => reports;

  @override
  Future<MonthlyReport> generate(
    Map<String, Object?> stats, {
    bool regenerate = false,
  }) async {
    requests.add(regenerate);
    final month = ReportService.currentMonth();
    final previous = reports.where((r) => r.month == month).firstOrNull;
    return MonthlyReport(
      month,
      '<p>nuevo</p>',
      generations: (previous?.generations ?? 0) + 1,
    );
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  Future<void> pumpCard(WidgetTester tester, FakeReportService service) async {
    await tester.pumpWidget(
      Provider<ReportService?>.value(
        value: service,
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: ReportCard(stats: () => {'income': 100})),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('regenera el informe del mes tras confirmar', (tester) async {
    final month = ReportService.currentMonth();
    final service = FakeReportService([MonthlyReport(month, '<p>viejo</p>')]);
    await pumpCard(tester, service);

    expect(find.text('Ver informe'), findsOneWidget);
    expect(
      find.text('Puedes regenerarlo 2 veces más este mes.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Regenerar'));
    await tester.pumpAndSettle();
    expect(find.text('¿Regenerar el informe del mes?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Regenerar'));
    await tester.pump();

    expect(service.requests, [true]);
  });

  testWidgets('sin cupo no deja regenerar', (tester) async {
    final month = ReportService.currentMonth();
    final service = FakeReportService([
      MonthlyReport(
        month,
        '<p>viejo</p>',
        generations: ReportService.maxGenerations,
      ),
    ]);
    await pumpCard(tester, service);

    expect(
      find.text('Ya usaste las regeneraciones de este mes.'),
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

  testWidgets('el primer informe del mes se genera sin regenerar', (
    tester,
  ) async {
    final service = FakeReportService([]);
    await pumpCard(tester, service);

    expect(find.text('Regenerar'), findsNothing);
    await tester.tap(find.text('Generar informe'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Generar'));
    await tester.pump();

    expect(service.requests, [false]);
  });
}
