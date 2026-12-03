import 'package:fino_app/models/buys_model.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/incomes_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/record_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es'));

  final now = DateTime(2026, 12, 2);
  RecordQuery parse(String text) => parseRecordQuery(text, now: now);

  final records = <RecordKind, List<FinanceRecord>>{
    RecordKind.income: [
      Income(
        name: 'Nómina',
        amount: 4200000,
        date: DateTime(2026, 11, 1),
        category: 'Salario',
      ),
    ],
    RecordKind.expense: [
      Expense(
        name: 'Netflix',
        amount: 32900,
        date: DateTime(2026, 11, 5),
        category: 'Suscripciones',
      ),
      Expense(
        name: 'Mercado',
        amount: 310000,
        date: DateTime(2026, 11, 20),
        category: 'Comida',
      ),
      Expense(
        name: 'Almuerzo',
        amount: 25000,
        date: DateTime(2026, 12, 1),
        category: 'Comida',
        note: 'con el equipo',
      ),
      Expense(
        name: 'Open Router tokens',
        amount: 36960,
        date: DateTime(2026, 10, 10),
        category: 'Suscripciones',
      ),
    ],
    RecordKind.debt: [
      Debt(name: 'Tarjeta', amount: 800000, category: 'Tarjeta'),
      Debt(
        name: 'Préstamo Ana',
        amount: 200000,
        date: DateTime(2026, 9, 1),
        done: true,
      ),
    ],
    RecordKind.buy: [Buy(name: 'Audífonos', amount: 0, pricePending: true)],
  };
  List<String> names(String text) => [
    for (final hit in searchRecords(records, parse(text))) hit.record.name,
  ];

  group('interpreta la frase', () {
    test('secciones, meses y montos', () {
      final q = parse('Gastos de comida en noviembre de más de 50 mil');
      expect(q.kinds, {RecordKind.expense});
      expect(q.from, DateTime(2026, 11, 1));
      expect(q.to, DateTime(2026, 11, 30));
      expect(q.min, 50000);
      expect(q.terms, ['comida']);
      expect(q.labels, ['Gastos', 'Noviembre 2026', r'Más de $ 50.000']);
    });

    test('un mes sin año es el último que pasó', () {
      expect(parse('ingresos de marzo').from, DateTime(2026, 3, 1));
      final early = parseRecordQuery('diciembre', now: DateTime(2026, 2, 1));
      expect(early.from, DateTime(2025, 12, 1));
      final later = parse('enero 2025');
      expect(later.from, DateTime(2025, 1, 1));
      expect(later.to, DateTime(2025, 1, 31));
    });

    test('fechas relativas', () {
      expect(parse('hoy').from, DateTime(2026, 12, 2));
      expect(parse('ayer').to, DateTime(2026, 12, 1));
      final last = parse('mes pasado');
      expect(last.from, DateTime(2026, 11, 1));
      expect(last.to, DateTime(2026, 11, 30));
      expect(parse('últimos 10 días').from, DateTime(2026, 11, 23));
      expect(parse('esta semana').from, DateTime(2026, 11, 30));
    });

    test('formas de escribir los montos', () {
      expect(parse(r'menos de $20.000').max, 20000);
      expect(parse('mas de 1,5 millones').min, 1500000);
      expect(parse('> 2 palos').min, 2000000);
      final between = parse('entre 10k y 50k');
      expect((between.min, between.max), (10000, 50000));
      final near = parse('45.000');
      expect(near.min, closeTo(42750, 1));
      expect(near.max, closeTo(47250, 1));
      // Un número dentro de una palabra no es un monto.
      expect(parse('gemini x3').min, isNull);
    });

    test('estados', () {
      expect(parse('deudas pendientes').done, isFalse);
      expect(parse('deudas pagadas').done, isTrue);
      expect(parse('compras sin precio').noPrice, isTrue);
      expect(parse('sin fecha').undated, isTrue);
    });
  });

  group('busca', () {
    test('sin tildes, con errores y por categoría o nota', () {
      expect(names('nomina'), ['Nómina']);
      expect(names('netflx'), ['Netflix']);
      expect(names('openrouter'), ['Open Router tokens']);
      expect(names('comida'), ['Almuerzo', 'Mercado']);
      expect(names('equipo'), ['Almuerzo']);
      expect(names('xyz'), isEmpty);
    });

    test('combina palabras y filtros', () {
      expect(names('comida mas de 100 mil'), ['Mercado']);
      expect(names('suscripciones noviembre'), ['Netflix']);
      expect(names('cuánto gasté en netflix'), ['Netflix']);
      expect(names('deudas pendientes'), ['Tarjeta']);
      expect(names('pagadas'), ['Préstamo Ana']);
      expect(names('compras sin precio'), ['Audífonos']);
      expect(names('ingresos este mes'), isEmpty);
    });

    test('el nombre exacto va antes que la categoría', () {
      final more = {
        ...records,
        RecordKind.expense: [
          ...records[RecordKind.expense]!,
          Expense(name: 'Comida', amount: 9000, date: DateTime(2026, 10, 1)),
        ],
      };
      final hits = searchRecords(more, parse('comida'));
      expect(hits.first.record.name, 'Comida');
    });
  });
}
