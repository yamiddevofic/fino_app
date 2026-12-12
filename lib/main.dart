import 'dart:ui' show ImageFilter;

import 'package:fino_app/config.dart';
import 'package:fino_app/models/buys_model.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/incomes_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/models/settings_model.dart';
import 'package:fino_app/provider/app_lock.dart';
import 'package:fino_app/provider/buy_provider.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/debts_provider.dart';
import 'package:fino_app/provider/expenses_provider.dart';
import 'package:fino_app/provider/incomes_provider.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/budgets.dart';
import 'package:fino_app/provider/fip_chat.dart';
import 'package:fino_app/provider/subscriptions.dart';
import 'package:fino_app/provider/report_service.dart';
import 'package:fino_app/provider/sync_outbox.dart';
import 'package:fino_app/provider/sync_service.dart';
import 'package:fino_app/screen/auth_screens.dart';
import 'package:fino_app/screen/buys_screen.dart';
import 'package:fino_app/screen/debt_screen.dart';
import 'package:fino_app/screen/expenses_screen.dart';
import 'package:fino_app/screen/home_screen.dart';
import 'package:fino_app/screen/incomes_screen.dart';
import 'package:fino_app/screen/planning_screen.dart';
import 'package:fino_app/screen/search_screen.dart';
import 'package:fino_app/screen/stats_screen.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/widgets/animated_background.dart';
import 'package:fino_app/widgets/backup_menu.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/fip_chat.dart';
import 'package:fino_app/widgets/sync_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('es');
  await initializeDateFormatting('es_CO');

  await Hive.initFlutter();
  registerAdapters();
  await openBoxes();
  await ensureRecordIds();

  final supabase = await Supabase.initialize(
    url: supabaseUrl,
    publishableKey: supabasePublishableKey,
  );

  runApp(
    AppProviders(
      supabase: supabase.client,
      child: const FinoApp(requireAuth: true),
    ),
  );
}

void registerAdapters() {
  Hive.registerAdapter(IncomeAdapter());
  Hive.registerAdapter(ExpenseAdapter());
  Hive.registerAdapter(BuyAdapter());
  Hive.registerAdapter(DebtAdapter());
  Hive.registerAdapter(SettingsAdapter());
}

Future<void> openBoxes() async {
  await Hive.openBox<Income>(RecordKind.income.boxName);
  await Hive.openBox<Expense>(RecordKind.expense.boxName);
  await Hive.openBox<Buy>(RecordKind.buy.boxName);
  await Hive.openBox<Debt>(RecordKind.debt.boxName);
  await Hive.openBox<Settings>(settingsBoxName);
  await Hive.openBox<List<dynamic>>(categoriesBoxName);
  await Hive.openBox<String>(syncOutboxBoxName);
  await Hive.openBox<String>(syncStateBoxName);
  await Hive.openBox<String>(securityBoxName);
  await Hive.openBox<String>(subscriptionsBoxName);
  await Hive.openBox<String>(budgetsBoxName);
}

/// Asigna un UUID a los registros guardados por versiones anteriores, para
/// poder sincronizarlos.
Future<void> ensureRecordIds() async {
  await IncomeProvider().ensureIds();
  await ExpenseProvider().ensureIds();
  await DebtProvider().ensureIds();
  await BuyProvider().ensureIds();
}

/// Registra un provider por tipo de registro. Las cajas de Hive deben estar
/// abiertas antes. Con [supabase] también sincroniza con la nube.
class AppProviders extends StatelessWidget {
  const AppProviders({super.key, required this.child, this.supabase, this.fip});

  final Widget child;
  final SupabaseClient? supabase;

  /// Quien responde por Fip; sin él se usa Supabase, si hay conexión.
  final FipBackend? fip;

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider<RecordProvider<Income>>(
        create: (_) => IncomeProvider(),
      ),
      ChangeNotifierProvider<RecordProvider<Expense>>(
        create: (_) => ExpenseProvider(),
      ),
      ChangeNotifierProvider<RecordProvider<Buy>>(create: (_) => BuyProvider()),
      ChangeNotifierProvider<RecordProvider<Debt>>(
        create: (_) => DebtProvider(),
      ),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
      ChangeNotifierProvider(create: (_) => CategoryProvider()),
      ChangeNotifierProvider(create: (_) => AppLock()),
      ChangeNotifierProvider(
        create: (context) => SubscriptionProvider(
          expenses: context.read<RecordProvider<Expense>>(),
        ),
      ),
      ChangeNotifierProvider(create: (_) => BudgetProvider()),
      if (supabase case final client?)
        Provider<ReportService?>.value(value: ReportService(client)),
      if (fip ?? (supabase == null ? null : FipService(supabase!))
          case final backend?)
        ChangeNotifierProvider<FipChat?>(create: (_) => FipChat(backend)),
      if (supabase case final client?)
        ChangeNotifierProvider(
          create: (context) => SyncService(
            client: client,
            incomes: context.read<RecordProvider<Income>>(),
            expenses: context.read<RecordProvider<Expense>>(),
            debts: context.read<RecordProvider<Debt>>(),
            buys: context.read<RecordProvider<Buy>>(),
            categories: context.read<CategoryProvider>(),
            items: [
              context.read<SubscriptionProvider>(),
              context.read<BudgetProvider>(),
            ],
          )..start(),
        ),
    ],
    child: child,
  );
}

class FinoApp extends StatelessWidget {
  const FinoApp({super.key, this.requireAuth = false});

  /// Pide iniciar sesión y el PIN antes de mostrar los datos.
  final bool requireAuth;

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final shell = HomeShell(
      onToggleTheme: (isDark) => settings.setDarkMode(!isDark),
    );
    return MaterialApp(
      title: 'Fino',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: settings.themeMode,
      locale: const Locale('es', 'CO'),
      supportedLocales: const [Locale('es', 'CO'), Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: shell,
      // El bloqueo envuelve al Navigator y no solo a la página de inicio:
      // así también tapa lo que esté abierto encima, como el chat con Fip.
      builder: requireAuth
          ? (context, navigator) => AuthGate(child: navigator!)
          : null,
    );
  }
}

class _Destination {
  const _Destination(
    this.label,
    this.icon,
    this.selectedIcon,
    this.kind, {
    String? title,
    String? shortLabel,
  }) : _title = title,
       _shortLabel = shortLabel;

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final RecordKind? kind;
  final String? _title;
  final String? _shortLabel;

  /// Título de la barra superior.
  String get title => kind?.title ?? _title ?? label;

  /// Nombre en la barra inferior, donde caben seis solo si son cortos.
  String get shortLabel => _shortLabel ?? label;
}

const _destinations = [
  _Destination(
    'Inicio',
    Icons.space_dashboard_outlined,
    Icons.space_dashboard_rounded,
    null,
    title: 'Resumen',
  ),
  _Destination(
    'Ingresos',
    Icons.south_west_rounded,
    Icons.south_west_rounded,
    RecordKind.income,
  ),
  _Destination(
    'Gastos',
    Icons.north_east_rounded,
    Icons.north_east_rounded,
    RecordKind.expense,
  ),
  _Destination(
    'Deudas',
    Icons.account_balance_outlined,
    Icons.account_balance_rounded,
    RecordKind.debt,
  ),
  _Destination(
    'Compras',
    Icons.shopping_bag_outlined,
    Icons.shopping_bag_rounded,
    RecordKind.buy,
  ),
  _Destination(
    'Planificación',
    Icons.event_note_outlined,
    Icons.event_note_rounded,
    null,
    shortLabel: 'Plan',
  ),
];

/// Estructura principal: barra superior, fondo animado, contenido de la
/// pestaña activa y navegación inferior.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.onToggleTheme});

  /// Recibe si el tema actual es oscuro.
  final ValueChanged<bool> onToggleTheme;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with SingleTickerProviderStateMixin {
  int _index = 0;

  /// Mantiene el estado de las páginas (filtros, desplazamiento) cuando la
  /// ventana cruza el punto de corte y cambia la navegación.
  final _contentKey = GlobalKey();
  late final _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  )..forward();

  void _select(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    _transition.forward(from: 0);
  }

  @override
  void dispose() {
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final destination = _destinations[_index];
    final kind = destination.kind;
    final accent = kind?.accent(context) ?? tokens.brand;

    final pages = [
      HomeScreen(
        onOpenSection: (k) =>
            _select(_destinations.indexWhere((d) => d.kind == k)),
      ),
      const IncomesScreen(),
      const ExpensesScreen(),
      const DebtsScreen(),
      const BuysScreen(),
      const PlanningScreen(),
    ];

    final content = Column(
      key: _contentKey,
      children: [
        _TopBar(
          title: destination.title,
          isDark: isDark,
          onToggleTheme: () => widget.onToggleTheme(isDark),
          // Resumen ya tiene su barra de búsqueda.
          showSearch: _index != 0,
        ),
        Expanded(
          child: AnimatedBuilder(
            animation: _transition,
            builder: (context, child) {
              final progress = Curves.easeOutCubic.transform(_transition.value);
              return Opacity(
                opacity: progress,
                child: Transform.translate(
                  offset: Offset(0, 10 * (1 - progress)),
                  child: child,
                ),
              );
            },
            child: IndexedStack(index: _index, children: pages),
          ),
        ),
      ],
    );

    // En pantallas anchas la navegación va en un riel a la izquierda y el
    // contenido ocupa el resto de la ventana.
    if (isWideLayout(context)) {
      return Scaffold(
        body: AnimatedBackground(
          accent: accent,
          child: SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SideRail(
                  selectedIndex: _index,
                  onSelected: _select,
                  accent: accent,
                  extended:
                      MediaQuery.sizeOf(context).width >=
                      extendedRailBreakpoint,
                ),
                Expanded(
                  child: _WithFip(raised: kind != null, child: content),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      extendBody: true,
      body: AnimatedBackground(
        accent: accent,
        child: SafeArea(
          bottom: false,
          child: _WithFip(raised: kind != null, child: content),
        ),
      ),
      // Barra translúcida con desenfoque: el contenido se intuye por debajo
      // sin competir con la navegación.
      bottomNavigationBar: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: tokens.border)),
            ),
            // Seis pestañas en un celular dejan unos 60 dp por etiqueta: con
            // la letra grande del sistema se amontonaban. Solo aquí se limita.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1,
              child: NavigationBar(
                selectedIndex: _index,
                onDestinationSelected: _select,
                indicatorColor: accent.withValues(alpha: 0.16),
                destinations: [
                  for (final d in _destinations)
                    NavigationDestination(
                      icon: Icon(d.icon, color: tokens.textMuted),
                      selectedIcon: Icon(d.selectedIcon, color: accent),
                      label: d.shortLabel,
                      tooltip: d.label,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pone el botón de Fip abajo a la derecha. En las secciones con botón de
/// agregar ([raised]) va encima de ese botón.
class _WithFip extends StatelessWidget {
  const _WithFip({required this.raised, required this.child});

  final bool raised;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = isWideLayout(context);
    final base = MediaQuery.paddingOf(context).bottom + (wide ? 24 : 16);
    return Stack(
      children: [
        Positioned.fill(child: child),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          right: wide ? 32 : 20,
          bottom: raised ? base + 56 + 14 : base,
          child: const FipLauncher(),
        ),
      ],
    );
  }
}

/// Navegación lateral para pantallas anchas, con el mismo aspecto
/// translúcido que la barra inferior.
class _SideRail extends StatelessWidget {
  const _SideRail({
    required this.selectedIndex,
    required this.onSelected,
    required this.accent,
    required this.extended,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Color accent;
  final bool extended;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    TextStyle label(bool selected) => TextStyle(
      fontFamily: 'Poppins',
      fontSize: 13,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      color: selected ? tokens.text : tokens.textMuted,
    );
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.surface.withValues(alpha: 0.72),
            border: Border(right: BorderSide(color: tokens.border)),
          ),
          child: NavigationRail(
            selectedIndex: selectedIndex,
            onDestinationSelected: onSelected,
            extended: extended,
            minExtendedWidth: 220,
            backgroundColor: Colors.transparent,
            indicatorColor: accent.withValues(alpha: 0.16),
            indicatorShape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            labelType: extended
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            selectedLabelTextStyle: label(true),
            unselectedLabelTextStyle: label(false),
            leading: const SizedBox(height: 8),
            destinations: [
              for (final d in _destinations)
                NavigationRailDestination(
                  icon: Icon(d.icon, color: tokens.textMuted),
                  selectedIcon: Icon(d.selectedIcon, color: accent),
                  label: Text(d.label),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.title,
    required this.isDark,
    required this.onToggleTheme,
    required this.showSearch,
  });

  final String title;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final bool showSearch;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      child: Row(
        children: [
          SvgPicture.asset('assets/svg/logo.svg', width: 36, height: 36),
          const SizedBox(width: 12),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previous, ?current],
              ),
              transitionBuilder: (child, animation) =>
                  FadeTransition(opacity: animation, child: child),
              // Un título largo ("Planificación") se achica en vez de
              // partirse en dos líneas junto a los botones.
              child: FittedBox(
                key: ValueKey(title),
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  title,
                  maxLines: 1,
                  style: Theme.of(context).appBarTheme.titleTextStyle,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: isDark ? 'Modo claro' : 'Modo oscuro',
            onPressed: onToggleTheme,
            icon: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              transitionBuilder: (child, animation) => RotationTransition(
                turns: Tween(begin: 0.75, end: 1.0).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Icon(
                isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                key: ValueKey(isDark),
                color: tokens.textMuted,
              ),
            ),
          ),
          if (showSearch)
            IconButton(
              key: const ValueKey('open-search'),
              tooltip: 'Buscar',
              icon: Icon(Icons.search_rounded, color: tokens.textMuted),
              onPressed: () => openSearch(context),
            ),
          IconButton(
            tooltip: 'Estadísticas',
            icon: Icon(Icons.insights_rounded, color: tokens.textMuted),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const StatsScreen()),
            ),
          ),
          const SyncButton(),
          const BackupMenuButton(),
        ],
      ),
    );
  }
}
