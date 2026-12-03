import 'dart:io';

import 'package:fino_app/main.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/category_actions.dart';
import 'package:fino_app/provider/category_advisor.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/expenses_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

Expense expense(String name, [String? category]) =>
    Expense(name: name, amount: 1000, category: category, id: newRecordId());

void main() {
  group('adviseCategories', () {
    test('junta categorías del mismo concepto con un nombre común', () {
      final s = adviseCategories(
        kind: RecordKind.expense,
        custom: ['Chatarra', 'Dulces', 'Colasiones', 'Iglesia', 'Limosna'],
        records: [
          expense('Papas', 'Chatarra'),
          expense('Papas', 'Chatarra'),
          expense('Pipas', 'Dulces'),
          expense('Cocosete', 'Colasiones'),
          expense('Misa', 'Iglesia'),
          expense('Ofrenda', 'Limosna'),
          expense('Almuerzo', 'Comida'),
        ],
      ).whereType<MergeCategories>().toList();

      final antojos = s.singleWhere((m) => m.into == 'Antojos');
      expect(antojos.from, ['Chatarra', 'Dulces', 'Colasiones']);
      expect(antojos.records, 4);
      expect(s.singleWhere((m) => m.into == 'Fe').from.toSet(), {
        'Iglesia',
        'Limosna',
      });
      // La predefinida Comida no se mezcla con los antojos.
      expect(s.expand((m) => [...m.from, m.into]), isNot(contains('Comida')));
    });

    test('saca los pagos por uso de Suscripciones a una categoría propia', () {
      final s = adviseCategories(
        kind: RecordKind.expense,
        custom: ['Suscripciones'],
        records: [
          expense('Creditos en OpenRouter', 'Suscripciones'),
          expense('Open Router tokens', 'Suscripciones'),
          // Del mismo servicio aunque el nombre no lo diga.
          expense('Open Router AI', 'Suscripciones'),
          expense('Recarga celular', 'Suscripciones'),
          // Estas sí son suscripciones.
          expense('Claude', 'Suscripciones'),
          expense('Plan celular', 'Suscripciones'),
          // Fuera de la categoría no se toca.
          expense('Saldo tarjeta', 'Deudas'),
        ],
      ).whereType<AssignCategory>().toList();

      expect(
        {for (final a in s) a.recordName: a.category},
        {
          'Creditos en OpenRouter': 'Consumo IA',
          'Open Router tokens': 'Consumo IA',
          'Open Router AI': 'Consumo IA',
          'Recarga celular': 'Pago por uso',
        },
      );
      expect(s.first.current, 'Suscripciones');
    });

    test('usa la categoría de consumo que ya existe', () {
      final s = adviseCategories(
        kind: RecordKind.expense,
        custom: ['Suscripciones', 'consumo ia'],
        records: [
          expense('OpenRouter tokens', 'Suscripciones'),
          expense('Anthropic API', 'consumo ia'),
        ],
      ).whereType<AssignCategory>().single;
      expect(s.category, 'consumo ia');
    });

    test('prefiere una predefinida como destino', () {
      final merge = adviseCategories(
        kind: RecordKind.expense,
        custom: ['Limpieza'],
        records: [
          expense('Jabón', 'Limpieza'),
          expense('Arriendo', 'Vivienda'),
        ],
      ).whereType<MergeCategories>().single;
      expect(merge.from, ['Limpieza']);
      expect(merge.into, 'Vivienda');
    });

    test('detecta nombres casi iguales que el léxico no conoce', () {
      final merge = adviseCategories(
        kind: RecordKind.expense,
        custom: ['Mascota', 'Mascotas'],
        records: [
          expense('Concentrado', 'Mascotas'),
          expense('Vacuna gato', 'Mascotas'),
          expense('Collar', 'Mascota'),
        ],
      ).whereType<MergeCategories>().single;
      expect(merge.into, 'Mascotas');
      expect(merge.from, ['Mascota']);
    });

    test('asigna con el historial y el léxico, y se abstiene si duda', () {
      final records = [
        expense('Weed', 'Vicio'),
        expense('Weed', 'Vicio'),
        expense('weed'),
        expense('Netflix'),
        expense('Veladora', 'Fe'),
        expense('Veladora', 'Otro'),
        expense('Encomienda', 'Otro'),
        expense('Cosa rara'),
      ];
      final assigns = {
        for (final a in adviseCategories(
          kind: RecordKind.expense,
          custom: ['Vicio', 'Fe', 'Suscripciones'],
          records: records,
        ).whereType<AssignCategory>())
          a.recordName: a,
      };
      expect(assigns['weed']!.category, 'Vicio');
      expect(assigns['weed']!.confidence, 1);
      expect(assigns['Netflix']!.category, 'Suscripciones');
      expect(assigns['Veladora']!.current, 'Otro');
      expect(assigns['Veladora']!.category, 'Fe');
      expect(assigns, isNot(contains('Encomienda')));
      expect(assigns, isNot(contains('Cosa rara')));
    });

    test('las asignaciones usan el nombre que queda tras fusionar', () {
      final s = adviseCategories(
        kind: RecordKind.expense,
        custom: ['Religioso', 'Iglesia'],
        records: [
          expense('Misa', 'Iglesia'),
          expense('Santo', 'Religioso'),
          expense('Ofrenda'),
        ],
      );
      expect(s.whereType<AssignCategory>().single.category, 'Fe');
    });

    test('propone quitar categorías propias sin uso', () {
      final s = adviseCategories(
        kind: RecordKind.debt,
        custom: ['Fianzas', 'Vieja'],
        records: [
          Debt(
            name: 'Tienda',
            amount: 1,
            category: 'Fianzas',
            id: newRecordId(),
          ),
        ],
      );
      expect(s.whereType<RemoveUnused>().map((r) => r.name), ['Vieja']);
    });

    test('sugiere la categoría de un registro nuevo', () {
      final history = [
        expense('Spotify', 'Suscripciones'),
        expense('Taxi', 'Transporte'),
      ];
      expect(
        suggestCategory(
          kind: RecordKind.expense,
          name: 'spotify',
          categories: ['Transporte', 'Suscripciones', 'Otro'],
          records: history,
        )?.category,
        'Suscripciones',
      );
      expect(
        suggestCategory(
          kind: RecordKind.expense,
          name: 'xyz',
          categories: ['Transporte', 'Otro'],
          records: history,
        ),
        isNull,
      );
    });
  });

  group('applySuggestions', () {
    late Directory tempDir;

    setUpAll(() async {
      tempDir = await Directory.systemTemp.createTemp('fino_advisor_');
      Hive.init(tempDir.path);
      registerAdapters();
    });

    setUp(openBoxes);

    tearDown(() => Hive.deleteFromDisk());

    tearDownAll(() async {
      await Hive.close();
      await tempDir.delete(recursive: true);
    });

    test('aplica fusiones, asignaciones y quita las sin uso', () async {
      final categories = CategoryProvider();
      final expenses = ExpenseProvider();
      for (final c in ['Iglesia', 'Religioso', 'Vicio', 'Vieja']) {
        await categories.add(RecordKind.expense, c);
      }
      await expenses.addAll([
        expense('Misa', 'Iglesia'),
        expense('Santo', 'Religioso'),
        expense('Weed', 'Vicio'),
        expense('Weed'),
      ]);

      final suggestions = adviseCategories(
        kind: RecordKind.expense,
        custom: categories.custom(RecordKind.expense),
        records: expenses.records,
      );
      await applySuggestions(
        categories: categories,
        records: expenses,
        kind: RecordKind.expense,
        suggestions: suggestions,
      );

      expect(categories.custom(RecordKind.expense), ['Fe', 'Vicio']);
      expect(expenses.categoryCounts, {'Fe': 2, 'Vicio': 2});

      // Una segunda pasada ya no encuentra nada.
      expect(
        adviseCategories(
          kind: RecordKind.expense,
          custom: categories.custom(RecordKind.expense),
          records: expenses.records,
        ),
        isEmpty,
      );
    });
  });
}
