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
import 'package:fino_app/provider/fip_chat.dart';
import 'package:fino_app/provider/sync_outbox.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/provider/sync_service.dart';
import 'package:fino_app/widgets/fip_chat.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Fip sin red: responde lo que se le indique y anota lo que recibe.
class FakeFip implements FipBackend {
  final received = <(List<FipMessage>, Map<String, Object?>)>[];
  FipException? failNext;

  @override
  bool get signedIn => true;

  @override
  Future<FipReply> send(
    List<FipMessage> history,
    Map<String, Object?> context,
  ) async {
    received.add((history, context));
    if (failNext case final error?) {
      failNext = null;
      throw error;
    }
    return FipReply('Vas **bien**:\n- Gastaste poco', remaining: 29);
  }
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es');
    await initializeDateFormatting('es_CO');
    registerAdapters();
  });

  setUp(() async {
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
    FipBackend? fip,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppProviders(fip: fip, child: const FinoApp()));
    await settle(tester);
  }

  final launcher = find.byKey(const ValueKey('fip-launcher'));

  testWidgets('sin conexión con el servidor no aparece Fip', (tester) async {
    await pumpApp(tester);
    expect(launcher, findsNothing);
  });

  testWidgets('chatea con Fip desde el botón de abajo a la derecha', (
    tester,
  ) async {
    final fip = FakeFip();
    await pumpApp(tester, fip: fip);

    final screen = tester.getSize(find.byType(Scaffold).first);
    final button = tester.getCenter(launcher);
    expect(button.dx, greaterThan(screen.width / 2));
    expect(button.dy, greaterThan(screen.height / 2));

    await tester.tap(launcher);
    await settle(tester);
    expect(find.text('Hola, soy Fip'), findsOneWidget);

    await tester.tap(find.text(fipSuggestions.first));
    await settle(tester);

    expect(fip.received, hasLength(1));
    final (history, context) = fip.received.single;
    expect(history.single.text, fipSuggestions.first);
    expect(
      context.keys,
      containsAll(['mes_en_curso', 'ultimos_3_meses', 'ultimos_12_meses']),
    );
    expect(find.textContaining('Gastaste poco'), findsOneWidget);
    expect(find.textContaining('Te quedan 29 mensajes hoy.'), findsOneWidget);

    // Envía con el campo de texto; la conversación previa va incluida.
    await tester.enterText(find.byKey(const ValueKey('fip-input')), 'Gracias');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('fip-send')));
    await settle(tester);
    expect(fip.received.last.$1.map((m) => m.text), [
      fipSuggestions.first,
      'Vas **bien**:\n- Gastaste poco',
      'Gracias',
    ]);
  });

  testWidgets('muestra el error y permite reintentar', (tester) async {
    final fip = FakeFip()..failNext = const FipException('Sin cupo hoy.');
    await pumpApp(tester, fip: fip);

    await tester.tap(launcher);
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('fip-input')), 'Hola');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('fip-send')));
    await settle(tester);
    expect(find.text('Sin cupo hoy.'), findsOneWidget);

    await tester.tap(find.text('Reintentar'));
    await settle(tester);
    expect(find.text('Sin cupo hoy.'), findsNothing);
    expect(find.textContaining('Gastaste poco'), findsOneWidget);
    expect(fip.received, hasLength(2));
  });

  testWidgets('en pantallas anchas se abre como panel flotante', (
    tester,
  ) async {
    await pumpApp(tester, fip: FakeFip(), size: const Size(1280, 800));
    await tester.tap(launcher);
    await settle(tester);
    final panel = tester.getRect(find.byType(FipChatPanel));
    expect(panel.width, 420);
    expect(panel.right, greaterThan(1200));
  });

  testWidgets('FipText muestra negrita y viñetas sin los asteriscos', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FipText('Vas **bien**\n- uno\n- dos', style: TextStyle()),
      ),
    );
    expect(find.textContaining('**'), findsNothing);
    expect(find.text('•'), findsNWidgets(2));
    expect(find.text('Vas bien', findRichText: true), findsOneWidget);
  });
}
