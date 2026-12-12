import 'dart:convert';
import 'dart:typed_data';

import 'package:fino_app/main.dart';
import 'package:fino_app/models/buys_model.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/incomes_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/models/settings_model.dart';
import 'package:fino_app/provider/app_lock.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/sync_outbox.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/provider/sync_service.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/widgets/backup_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

/// Avanza el reloj lo suficiente para que terminen las animaciones finitas.
/// No usa pumpAndSettle porque el fondo se anima en bucle.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Archivos simulados: guarda lo exportado y entrega [toPick] al importar.
class FakeBackupFiles extends BackupFiles {
  FakeBackupFiles({this.toPick});

  Uint8List? toPick;
  String? savedName;
  String? savedText;

  @override
  Future<bool> save(String fileName, Uint8List bytes) async {
    savedName = fileName;
    savedText = utf8.decode(bytes);
    return true;
  }

  @override
  Future<Uint8List?> pick() async => toPick;
}

Finder navItem(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

/// Va a la pestaña Planificación y abre el módulo con la clave [key].
Future<void> openPlanning(WidgetTester tester, String key) async {
  await tester.tap(navItem('Plan'));
  await settle(tester);
  final row = find.byKey(ValueKey(key));
  // Al centro, para que la barra de navegación no la tape.
  await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
  await settle(tester);
  await tester.tap(row);
  await settle(tester);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CO');
    registerAdapters();
  });

  setUp(() async {
    // Cajas en memoria: no tocan el disco, así que funcionan con el reloj
    // simulado de testWidgets.
    await Hive.openBox<Income>(RecordKind.income.boxName, bytes: Uint8List(0));
    await Hive.openBox<Expense>(
      RecordKind.expense.boxName,
      bytes: Uint8List(0),
    );
    await Hive.openBox<Buy>(RecordKind.buy.boxName, bytes: Uint8List(0));
    await Hive.openBox<Debt>(RecordKind.debt.boxName, bytes: Uint8List(0));
    await Hive.openBox<Settings>(settingsBoxName, bytes: Uint8List(0));
    await Hive.openBox<List<dynamic>>(categoriesBoxName, bytes: Uint8List(0));
    await Hive.openBox<String>(syncOutboxBoxName, bytes: Uint8List(0));
    await Hive.openBox<String>(syncStateBoxName, bytes: Uint8List(0));
    await Hive.openBox<String>(securityBoxName, bytes: Uint8List(0));
    await Hive.openBox<String>(subscriptionsBoxName, bytes: Uint8List(0));
    await Hive.openBox<String>(budgetsBoxName, bytes: Uint8List(0));
  });

  tearDown(() => Hive.close());

  Future<void> pumpApp(
    WidgetTester tester, {
    // Tamaño de un teléfono típico.
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const AppProviders(child: FinoApp()));
    await settle(tester);
  }

  testWidgets('muestra el resumen y la navegación inferior', (tester) async {
    await pumpApp(tester);

    expect(find.text('Resumen'), findsOneWidget);
    expect(find.text('Balance general'), findsOneWidget);
    for (final label in [
      'Inicio',
      'Ingresos',
      'Gastos',
      'Deudas',
      'Compras',
      'Plan',
    ]) {
      expect(navItem(label), findsOneWidget);
    }
    expect(find.text('Sin movimientos todavía'), findsOneWidget);
  });

  testWidgets('agregar un ingreso actualiza la lista y el balance', (
    tester,
  ) async {
    await pumpApp(tester);

    await tester.tap(navItem('Ingresos'));
    await settle(tester);
    expect(find.text('Aún no hay ingresos'), findsOneWidget);

    await tester.tap(find.text('Agregar ingreso'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).at(0), '1.500.000');
    await tester.enterText(find.byType(TextFormField).at(1), 'Nómina');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Salario'));
    await tester.tap(find.widgetWithText(FilledButton, 'Agregar'));
    await settle(tester);

    expect(find.text(r'+$ 1.500.000'), findsOneWidget);
    expect(find.text('1 registro'), findsOneWidget);

    await tester.tap(navItem('Inicio'));
    await settle(tester);
    expect(find.text('Nómina'), findsOneWidget);
    expect(find.text(r'$ 1.500.000'), findsWidgets);
  });

  testWidgets('conserva el filtro al cambiar de pestaña', (tester) async {
    final incomes = Hive.box<Income>(RecordKind.income.boxName);
    await incomes.add(Income(name: 'Ingreso antiguo', amount: 50000));
    await incomes.add(
      Income(
        name: 'Ingreso con fecha',
        amount: 100000,
        date: DateTime(2026, 9),
      ),
    );
    await pumpApp(tester);

    await tester.tap(navItem('Ingresos'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Sin fecha'));
    await settle(tester);
    expect(find.text('Ingreso antiguo'), findsOneWidget);
    expect(find.text('Ingreso con fecha'), findsNothing);

    await tester.tap(navItem('Inicio'));
    await settle(tester);
    await tester.tap(navItem('Ingresos'));
    await settle(tester);

    expect(find.text('Ingreso antiguo'), findsOneWidget);
    expect(find.text('Ingreso con fecha'), findsNothing);
  });

  testWidgets('desliza hacia cualquier lado para eliminar y deshacer', (
    tester,
  ) async {
    final incomes = Hive.box<Income>(RecordKind.income.boxName);
    await incomes.add(Income(name: 'Ingreso de prueba', amount: 50000));
    await pumpApp(tester);
    await tester.tap(navItem('Ingresos'));
    await settle(tester);

    // Un arrastre corto no elimina: la fila vuelve a su sitio.
    await tester.drag(find.text('Ingreso de prueba'), const Offset(-60, 0));
    await settle(tester);
    expect(incomes.length, 1);

    await tester.drag(find.text('Ingreso de prueba'), const Offset(-300, 0));
    await settle(tester);
    expect(incomes.isEmpty, isTrue);
    expect(find.text('Ingreso de prueba'), findsNothing);

    await tester.tap(find.text('Deshacer'));
    await settle(tester);
    expect(incomes.values.single.name, 'Ingreso de prueba');

    // También hacia la derecha, como en Gmail.
    await tester.drag(find.text('Ingreso de prueba'), const Offset(300, 0));
    await settle(tester);
    expect(incomes.isEmpty, isTrue);
  });

  testWidgets('el formulario rechaza datos inválidos', (tester) async {
    await pumpApp(tester);
    await tester.tap(navItem('Gastos'));
    await settle(tester);

    await tester.tap(find.text('Agregar gasto'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).at(0), 'abc');
    await tester.tap(find.widgetWithText(FilledButton, 'Agregar'));
    await settle(tester);

    expect(find.text('Ingresa un monto mayor que cero'), findsOneWidget);
    expect(find.text('Ingresa una descripción'), findsOneWidget);
  });

  testWidgets('pagar una deuda la pasa a gastos y actualiza el balance', (
    tester,
  ) async {
    await Hive.box<Income>(
      RecordKind.income.boxName,
    ).add(Income(name: 'Nómina', amount: 1000000, date: DateTime(2026, 9, 1)));
    await Hive.box<Debt>(
      RecordKind.debt.boxName,
    ).add(Debt(name: 'Tarjeta', amount: 300000, date: DateTime(2026, 9, 1)));
    await pumpApp(tester);

    // Pendiente: no afecta el balance, sí el proyectado.
    expect(find.text(r'$ 1.000.000'), findsWidgets);
    expect(find.text(r'Proyectado: $ 700.000'), findsOneWidget);

    await tester.tap(navItem('Deudas'));
    await settle(tester);
    expect(find.text('1 registro · 1 pendiente'), findsOneWidget);

    await tester.tap(find.byTooltip('Marcar como pagada'));
    await settle(tester);
    expect(find.text('1 registro · todas pagadas'), findsOneWidget);
    expect(find.text(r'Se registró un gasto de $ 300.000'), findsOneWidget);
    final expense = Hive.box<Expense>(RecordKind.expense.boxName).values.single;
    expect(expense.category, 'Deudas');

    await tester.tap(navItem('Inicio'));
    await settle(tester);
    expect(find.text('Todas pagadas'), findsOneWidget);
    expect(find.text(r'$ 700.000'), findsOneWidget);
    expect(find.textContaining('Proyectado'), findsNothing);
  });

  testWidgets('marcar una compra sin precio pide el precio', (tester) async {
    await Hive.box<Buy>(RecordKind.buy.boxName).add(
      Buy(
        name: 'Nevera',
        amount: 0,
        date: DateTime(2026, 9, 1),
        pricePending: true,
      ),
    );
    await pumpApp(tester);
    await tester.tap(navItem('Compras'));
    await settle(tester);

    await tester.tap(find.byTooltip('Marcar como comprada'));
    await settle(tester);
    expect(find.text('¿Cuánto costó Nevera?'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).last, '2.500.000');
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await settle(tester);

    final buy = Hive.box<Buy>(RecordKind.buy.boxName).values.single;
    expect(buy.done, isTrue);
    expect(buy.amount, 2500000);
    expect(
      Hive.box<Expense>(RecordKind.expense.boxName).values.single.amount,
      2500000,
    );
  });

  testWidgets('una compra sin precio cabe en un teléfono estrecho', (
    tester,
  ) async {
    // Regresión: "Precio por definir" desbordaba la fila del registro.
    await Hive.box<Buy>(RecordKind.buy.boxName).add(
      Buy(
        name: 'Nevera',
        amount: 0,
        category: 'Hogar',
        date: DateTime(2026, 9, 1),
        pricePending: true,
      ),
    );
    await pumpApp(tester, size: const Size(360, 740));
    await tester.tap(navItem('Compras'));
    await settle(tester);

    expect(find.text('Nevera'), findsOneWidget);
    expect(find.text('Sin precio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('se puede crear una categoría desde el formulario', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(navItem('Gastos'));
    await settle(tester);
    await tester.tap(find.text('Agregar gasto'));
    await settle(tester);

    await tester.tap(find.widgetWithText(ActionChip, 'Nueva'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).last, 'Mascotas');
    await tester.tap(find.widgetWithText(FilledButton, 'Crear'));
    await settle(tester);

    expect(find.widgetWithText(ChoiceChip, 'Mascotas'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Mascotas'),
    );
    expect(chip.selected, isTrue);
    expect(Hive.box<List<dynamic>>(categoriesBoxName).get('expense'), [
      'Mascotas',
    ]);
  });

  testWidgets('una compra se puede guardar con precio por definir', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(navItem('Compras'));
    await settle(tester);

    await tester.tap(find.text('Agregar compra'));
    await settle(tester);
    await tester.tap(find.text('Precio por definir'));
    await tester.pump();
    await tester.enterText(find.byType(TextFormField).at(1), 'Nevera');
    await tester.tap(find.widgetWithText(FilledButton, 'Agregar'));
    await settle(tester);

    final buy = Hive.box<Buy>(RecordKind.buy.boxName).values.single;
    expect(buy.pricePending, isTrue);
    expect(buy.amount, 0);
    expect(find.text('Sin precio'), findsOneWidget);
    expect(find.text('1 registro · 1 por comprar'), findsOneWidget);
  });

  testWidgets('empieza en modo oscuro y recuerda el tema elegido', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(Hive.box<Settings>(settingsBoxName).isEmpty, isTrue);
    expect(
      Theme.of(tester.element(find.text('Resumen'))).brightness,
      Brightness.dark,
    );

    await tester.tap(find.byTooltip('Modo claro'));
    await settle(tester);

    expect(
      Hive.box<Settings>(settingsBoxName).values.single.isDarkMode,
      isFalse,
    );
    expect(find.byTooltip('Modo oscuro'), findsOneWidget);
  });

  testWidgets('la barra superior ofrece exportar e importar', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Respaldo de datos'));
    await settle(tester);
    expect(find.text('Exportar datos'), findsOneWidget);
    expect(find.text('Importar datos'), findsOneWidget);
  });

  testWidgets('exporta un respaldo y lo vuelve a importar', (tester) async {
    final files = FakeBackupFiles();
    await tester.pumpWidget(
      AppProviders(
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            appBar: AppBar(actions: [BackupMenuButton(files: files)]),
          ),
        ),
      ),
    );
    final incomes = Hive.box<Income>(RecordKind.income.boxName);
    await incomes.add(Income(name: 'Nómina', amount: 1000));
    await Hive.box<List<dynamic>>(
      categoriesBoxName,
    ).put('expense', ['Mascotas']);

    Future<void> choose(String option) async {
      await tester.tap(find.byTooltip('Respaldo de datos'));
      await settle(tester);
      await tester.tap(find.text(option));
      await settle(tester);
    }

    await choose('Exportar datos');
    expect(
      files.savedName,
      matches(RegExp(r'^fino-respaldo-\d{4}-\d{2}-\d{2}\.json$')),
    );
    expect(find.text('Respaldo guardado con 1 registro'), findsOneWidget);

    // Cambia los datos y restaura el respaldo.
    await incomes.clear();
    await incomes.add(Income(name: 'Otro', amount: 5));
    await incomes.add(Income(name: 'Otro más', amount: 5));
    files.toPick = utf8.encode(files.savedText!);

    await choose('Importar datos');
    expect(
      find.textContaining('1 registro y 1 categoría propia'),
      findsOneWidget,
    );
    expect(find.textContaining('conserva tus 2 registros'), findsOneWidget);
    await tester.tap(find.text('Reemplazar'));
    await settle(tester);

    expect(incomes.values.single.name, 'Nómina');
    expect(Hive.box<List<dynamic>>(categoriesBoxName).get('expense'), [
      'Mascotas',
    ]);
    expect(find.text('Se importaron 1 registro'), findsOneWidget);
  });

  testWidgets('combinar agrega el respaldo sin borrar lo actual', (
    tester,
  ) async {
    final incomes = Hive.box<Income>(RecordKind.income.boxName);
    await incomes.add(Income(name: 'Nómina', amount: 1000));
    final files = FakeBackupFiles();
    await tester.pumpWidget(
      AppProviders(
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            appBar: AppBar(actions: [BackupMenuButton(files: files)]),
          ),
        ),
      ),
    );

    Future<void> choose(String option) async {
      await tester.tap(find.byTooltip('Respaldo de datos'));
      await settle(tester);
      await tester.tap(find.text(option));
      await settle(tester);
    }

    await choose('Exportar datos');
    await incomes.add(Income(name: 'Bono', amount: 200));
    files.toPick = utf8.encode(files.savedText!);

    await choose('Importar datos');
    await tester.tap(find.text('Combinar'));
    await settle(tester);

    // La nómina del respaldo ya existía y no se duplica; el bono se conserva.
    expect(incomes.values.map((r) => r.name), ['Nómina', 'Bono']);
    expect(find.text('Todo el respaldo ya estaba en la app'), findsOneWidget);
  });

  testWidgets('avisa si el archivo elegido no es un respaldo', (tester) async {
    final files = FakeBackupFiles(toPick: utf8.encode('hola'));
    await tester.pumpWidget(
      AppProviders(
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            appBar: AppBar(actions: [BackupMenuButton(files: files)]),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Respaldo de datos'));
    await settle(tester);
    await tester.tap(find.text('Importar datos'));
    await settle(tester);

    expect(find.text('El archivo no es un respaldo válido.'), findsOneWidget);
    expect(find.text('Importar respaldo'), findsNothing);
  });

  testWidgets('sin cuenta pide crear un PIN y luego lo exige', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const AppProviders(child: FinoApp(requireAuth: true)),
    );
    await settle(tester);

    expect(find.text('Tu cuenta de Fino'), findsOneWidget);
    await tester.tap(find.text('Usar sin cuenta por ahora'));
    await settle(tester);

    expect(find.text('Crea tu PIN'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('pin')), '1357');
    await tester.pump();
    expect(find.text('Repite tu PIN'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('pin')), '1357');
    await settle(tester);
    expect(find.text('Resumen'), findsOneWidget);

    // Lo que esté abierto encima (aquí el buscador; igual el chat con Fip)
    // también queda tapado por el PIN y vuelve al desbloquear.
    await tester.tap(find.byKey(const ValueKey('home-search')));
    await settle(tester);
    expect(find.byKey(const ValueKey('search-field')), findsOneWidget);

    final lock = Provider.of<AppLock>(
      tester.element(find.byKey(const ValueKey('search-field'))),
      listen: false,
    )..lock();
    await settle(tester);
    expect(find.text('Ingresa tu PIN'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-field')), findsNothing);
    expect(find.text('Resumen'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('pin')), '0000');
    await tester.pump();
    expect(find.text('PIN incorrecto'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('pin')), '1357');
    await settle(tester);
    expect(lock.isLocked, isFalse);
    expect(find.text('Ingresa tu PIN'), findsNothing);
    expect(find.byKey(const ValueKey('search-field')), findsOneWidget);
  });

  testWidgets('el formulario sugiere la categoría según la descripción', (
    tester,
  ) async {
    await Hive.box<List<dynamic>>(
      categoriesBoxName,
    ).put('expense', ['Suscripciones']);
    await pumpApp(tester);
    await tester.tap(navItem('Gastos'));
    await settle(tester);
    await tester.tap(find.text('Agregar gasto'));
    await settle(tester);

    expect(find.byKey(const ValueKey('category-suggestion')), findsNothing);
    await tester.enterText(find.byType(TextFormField).at(0), '18.500');
    await tester.enterText(find.byType(TextFormField).at(1), 'Netflix');
    await tester.pump();
    expect(find.text('Sugerida: Suscripciones'), findsOneWidget);

    await tester.tap(find.text('Sugerida: Suscripciones'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Agregar'));
    await settle(tester);
    expect(
      Hive.box<Expense>(RecordKind.expense.boxName).values.single.category,
      'Suscripciones',
    );
  });

  testWidgets('las estadísticas resumen el mes y dan alertas', (tester) async {
    final now = DateTime.now();
    await Hive.box<Income>(RecordKind.income.boxName).add(
      Income(
        name: 'Pago',
        amount: 100000,
        date: DateTime(now.year, now.month, 1),
      ),
    );
    await Hive.box<Expense>(RecordKind.expense.boxName).add(
      Expense(
        name: 'Arriendo',
        amount: 150000,
        date: DateTime(now.year, now.month, 1),
        category: 'Vivienda',
      ),
    );
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Estadísticas'));
    await settle(tester);

    expect(find.text('PARA TOMAR DECISIONES'), findsOneWidget);
    expect(
      find.textContaining('Gastaste \$ 50.000 más de lo que ganaste'),
      findsOneWidget,
    );
    expect(find.text('EN QUÉ SE VA TU DINERO'), findsOneWidget);
    expect(find.text('Vivienda · 100 %'), findsOneWidget);

    await tester.tap(find.text('Año'));
    await settle(tester);
    expect(find.text('PARA TOMAR DECISIONES'), findsOneWidget);
  });

  testWidgets('las estadísticas caben con montos grandes y letra grande', (
    tester,
  ) async {
    // Regresión: con cifras de siete dígitos los montos del resumen se
    // pegaban y "3 meses" se partía en dos líneas.
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final now = DateTime.now();
    await Hive.box<Income>(
      RecordKind.income.boxName,
    ).add(Income(name: 'Pago', amount: 1485400, date: now));
    await Hive.box<Expense>(RecordKind.expense.boxName).addAll([
      Expense(name: 'Mercado', amount: 1650200, date: now, category: 'Comida'),
      Expense(
        name: 'Tinto',
        amount: 18000,
        date: DateTime(now.year, now.month - 1, 10),
        category: 'Comida',
      ),
    ]);
    await pumpApp(tester, size: const Size(360, 740));
    await tester.tap(find.byTooltip('Estadísticas'));
    await settle(tester);

    expect(find.text('\$ 1.485.400'), findsWidgets);
    expect(find.text('\$ 1.650.200'), findsWidgets);
    // 1.650.200 frente a 18.000: se lee como veces, no como "+9068 %".
    expect(find.text('×91,7'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('3 meses'));
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('en pantallas anchas navega con un riel lateral', (tester) async {
    final expenses = Hive.box<Expense>(RecordKind.expense.boxName);
    await expenses.add(
      Expense(name: 'Mercado', amount: 80000, category: 'Comida'),
    );
    await expenses.add(
      Expense(name: 'Bus', amount: 20000, category: 'Transporte'),
    );
    await pumpApp(tester, size: const Size(1440, 900));

    expect(find.byType(NavigationBar), findsNothing);
    final rail = find.byType(NavigationRail);
    expect(rail, findsOneWidget);
    expect(tester.widget<NavigationRail>(rail).extended, isTrue);
    // Inicio reparte sus secciones en dos columnas.
    expect(
      tester.getTopLeft(find.text('ÚLTIMOS 6 MESES')).dx,
      greaterThan(tester.getTopLeft(find.text('DESGLOSE')).dx + 300),
    );

    await tester.tap(find.descendant(of: rail, matching: find.text('Gastos')));
    await settle(tester);
    expect(find.text('POR CATEGORÍA'), findsOneWidget);
    expect(find.text('Mercado'), findsOneWidget);
    expect(find.text('Bus'), findsOneWidget);

    // El filtro sigue activo al volver a una ventana estrecha.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Sin fecha'));
    await settle(tester);
    tester.view.physicalSize = const Size(390, 844) * 3;
    await settle(tester);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Sin fecha'))
          .selected,
      isTrue,
    );
  });

  testWidgets('en pantallas anchas las estadísticas usan dos columnas', (
    tester,
  ) async {
    final now = DateTime.now();
    await Hive.box<Income>(RecordKind.income.boxName).add(
      Income(
        name: 'Pago',
        amount: 100000,
        date: DateTime(now.year, now.month, 1),
      ),
    );
    await Hive.box<Expense>(RecordKind.expense.boxName).add(
      Expense(
        name: 'Arriendo',
        amount: 60000,
        date: DateTime(now.year, now.month, 1),
        category: 'Vivienda',
      ),
    );
    await pumpApp(tester, size: const Size(1440, 900));
    await tester.tap(find.byTooltip('Estadísticas'));
    await settle(tester);

    final categories = tester.getTopLeft(find.text('EN QUÉ SE VA TU DINERO'));
    final ants = tester.getTopLeft(find.text('GASTOS HORMIGA'));
    expect(ants.dx, greaterThan(categories.dx + 300));
    // La segunda columna empieza a la altura del resumen.
    expect(ants.dy, lessThan(categories.dy));
  });

  testWidgets('agrega una suscripción desde Planificación y registra su pago', (
    tester,
  ) async {
    await pumpApp(tester);

    await openPlanning(tester, 'open-subscriptions');
    expect(find.text('Aún no vemos suscripciones'), findsOneWidget);

    await tester.tap(find.text('Agregar una a mano'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).at(0), '45.000');
    await tester.enterText(
      find.byKey(const ValueKey('subscription-name')),
      'Netflix',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Agregar'));
    await settle(tester);

    // Se cobra hoy: aparece en próximos cobros.
    expect(find.text('Próximos cobros'.toUpperCase()), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.textContaining(r'$ 45.000'), findsWidgets);

    await tester.ensureVisible(find.byTooltip('Registrar pago de Netflix'));
    await settle(tester);
    await tester.tap(find.byTooltip('Registrar pago de Netflix'));
    await settle(tester);
    expect(find.textContaining('en Gastos'), findsOneWidget);
    // Pagada, pasa al mes siguiente.
    expect(find.text('Próximos cobros'.toUpperCase()), findsNothing);
    expect(find.text('Netflix'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(tester);
    await tester.tap(navItem('Gastos'));
    await settle(tester);
    expect(find.text('Netflix'), findsOneWidget);
  });

  testWidgets('detecta las suscripciones en los gastos y se pueden guardar', (
    tester,
  ) async {
    final now = DateTime.now();
    final day = now.day.clamp(1, 28);
    final expenses = Hive.box<Expense>(RecordKind.expense.boxName);
    for (final back in [3, 2, 1]) {
      await expenses.add(
        Expense(
          name: 'Netflix',
          amount: 45000,
          date: DateTime(now.year, now.month - back, day),
          category: 'Entretenimiento',
        ),
      );
    }
    await pumpApp(tester);

    // Planificación muestra los cobros en el calendario.
    await tester.tap(navItem('Plan'));
    await settle(tester);
    expect(find.text('Planificación'), findsOneWidget);
    // El calendario lista los cobros del mes y deja ver los siguientes.
    expect(find.byKey(const ValueKey('calendar-month')), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    await tester.tap(find.byTooltip('Mes siguiente'));
    await settle(tester);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('1 cobro · \$ 45.000'), findsOneWidget);
    await openPlanning(tester, 'open-subscriptions');

    expect(find.textContaining('Encontramos 1 suscripción'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.byTooltip('Detectada en tus gastos'), findsOneWidget);

    // Registrar el pago la pasa al mes siguiente sin guardarla.
    await tester.ensureVisible(find.byTooltip('Registrar pago de Netflix'));
    await settle(tester);
    await tester.tap(find.byTooltip('Registrar pago de Netflix'));
    await settle(tester);
    expect(find.text('Próximos cobros'.toUpperCase()), findsNothing);
    expect(find.byTooltip('Detectada en tus gastos'), findsOneWidget);

    await tester.tap(find.text('Netflix'));
    await settle(tester);
    expect(find.text('Suscripción detectada'), findsOneWidget);
    final save = find.widgetWithText(FilledButton, 'Guardar');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await settle(tester);

    expect(find.text('Netflix'), findsOneWidget);
    expect(find.byTooltip('Detectada en tus gastos'), findsNothing);
    expect(find.textContaining('Encontramos'), findsNothing);
  });

  testWidgets('avisa al pasar el tope de una categoría', (tester) async {
    await pumpApp(tester);

    await openPlanning(tester, 'open-budgets');
    await tester.tap(find.text('Agregar tope'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).at(0), '100.000');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Comida'));
    await tester.tap(find.widgetWithText(FilledButton, 'Agregar'));
    await settle(tester);
    expect(find.text('Comida'), findsOneWidget);
    expect(find.text(r'Te quedan $ 100.000'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await settle(tester);
    // La pestaña Planificación muestra el avance del tope.
    expect(find.text(r'$ 0 de $ 100.000'), findsOneWidget);
    await tester.tap(navItem('Gastos'));
    await settle(tester);
    await tester.tap(find.text('Agregar gasto'));
    await settle(tester);
    await tester.enterText(find.byType(TextFormField).at(0), '120.000');
    await tester.enterText(find.byType(TextFormField).at(1), 'Mercado');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Comida'));
    await tester.tap(find.widgetWithText(FilledButton, 'Agregar'));
    await settle(tester);

    expect(
      find.text(r'Pasaste el tope de Comida: $ 120.000 de $ 100.000.'),
      findsOneWidget,
    );
  });

  testWidgets('el buscador entiende frases y abre el registro', (tester) async {
    final now = DateTime.now();
    final expenses = Hive.box<Expense>(RecordKind.expense.boxName);
    await expenses.add(
      Expense(
        name: 'Mercado',
        amount: 310000,
        date: DateTime(now.year, now.month, 1),
        category: 'Comida',
      ),
    );
    await expenses.add(
      Expense(
        name: 'Almuerzo',
        amount: 25000,
        date: DateTime(now.year, now.month, 1),
        category: 'Comida',
      ),
    );
    await pumpApp(tester);

    // En Resumen se abre desde su barra; la lupa de arriba es para las demás
    // pestañas.
    expect(find.byKey(const ValueKey('open-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home-search')));
    await settle(tester);
    expect(find.text('Prueba con'.toUpperCase()), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('search-field')),
      'comida este mes de mas de 100 mil',
    );
    await settle(tester);
    expect(find.text('Este mes'), findsOneWidget);
    expect(find.text(r'Más de $ 100.000'), findsOneWidget);
    expect(find.text('1 resultado'), findsOneWidget);
    expect(find.text('Mercado'), findsOneWidget);
    expect(find.text('Almuerzo'), findsNothing);

    await tester.tap(find.text('Mercado'));
    await settle(tester);
    expect(find.text('Editar gasto'), findsOneWidget);
  });
}
