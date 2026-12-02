import 'dart:io';

import 'package:fino_app/main.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/category_actions.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/expenses_provider.dart';
import 'package:fino_app/provider/sync_outbox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory tempDir;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('fino_categories_');
    Hive.init(tempDir.path);
    registerAdapters();
  });

  setUp(openBoxes);

  tearDown(() => Hive.deleteFromDisk());

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  test('compara nombres sin tildes ni mayúsculas', () {
    final categories = CategoryProvider();
    expect(categoryKey('  Donación '), categoryKey('donacion'));
    expect(categories.validate(RecordKind.expense, 'comida'), isNotNull);
    expect(categories.find(RecordKind.debt, 'prestamo'), 'Préstamo');
  });

  test('renombrar mueve los registros y conserva la posición', () async {
    final categories = CategoryProvider();
    final expenses = ExpenseProvider();
    await categories.add(RecordKind.expense, 'Chatarra');
    await categories.add(RecordKind.expense, 'Vicio');
    await expenses.add(Expense(name: 'Papas', amount: 1, category: 'Chatarra'));

    final moved = await moveCategory(
      categories: categories,
      records: expenses,
      kind: RecordKind.expense,
      from: 'Chatarra',
      to: 'Antojos',
    );
    expect(moved, 1);
    expect(categories.custom(RecordKind.expense), ['Antojos', 'Vicio']);
    expect(expenses.records.single.category, 'Antojos');

    // El registro y las dos categorías quedan pendientes de subir.
    final outbox = SyncOutbox();
    expect(outbox.records[expenses.records.single.id], PendingChange.upsert);
    expect(
      outbox.categories,
      containsAll([
        (RecordKind.expense, 'Chatarra', PendingChange.delete),
        (RecordKind.expense, 'Antojos', PendingChange.upsert),
      ]),
    );
  });

  test('fusionar con una existente la quita de la lista', () async {
    final categories = CategoryProvider();
    final expenses = ExpenseProvider();
    await categories.add(RecordKind.expense, 'Dulces');
    await expenses.add(Expense(name: 'Pipas', amount: 1, category: 'Dulces'));
    await expenses.add(Expense(name: 'Pan', amount: 1, category: 'Comida'));

    // "comida" en minúscula se reconoce como la predefinida "Comida".
    await moveCategory(
      categories: categories,
      records: expenses,
      kind: RecordKind.expense,
      from: 'Dulces',
      to: 'comida',
    );
    expect(categories.custom(RecordKind.expense), isEmpty);
    expect(expenses.records.map((r) => r.category).toSet(), {'Comida'});
  });

  test('cambiar solo mayúsculas renombra en vez de fusionar', () async {
    final categories = CategoryProvider();
    final expenses = ExpenseProvider();
    await categories.add(RecordKind.expense, 'vicio');
    await expenses.add(Expense(name: 'X', amount: 1, category: 'vicio'));

    await moveCategory(
      categories: categories,
      records: expenses,
      kind: RecordKind.expense,
      from: 'vicio',
      to: 'Vicio',
    );
    expect(categories.custom(RecordKind.expense), ['Vicio']);
    expect(expenses.records.single.category, 'Vicio');
  });

  test('una categoría que ya no está en la lista se puede recuperar', () async {
    final categories = CategoryProvider();
    final expenses = ExpenseProvider();
    await expenses.add(Expense(name: 'Misa', amount: 1, category: 'Iglesia'));

    await moveCategory(
      categories: categories,
      records: expenses,
      kind: RecordKind.expense,
      from: 'Iglesia',
      to: 'Fe',
    );
    expect(categories.custom(RecordKind.expense), ['Fe']);
    expect(expenses.categoryCounts, {'Fe': 1});
  });
}
