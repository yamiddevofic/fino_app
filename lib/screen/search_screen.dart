import 'dart:async';

import 'package:fino_app/models/buys_model.dart';
import 'package:fino_app/models/debts_model.dart';
import 'package:fino_app/models/expenses_model.dart';
import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/incomes_model.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/provider/record_search.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:fino_app/widgets/record_form_sheet.dart';
import 'package:fino_app/widgets/record_tile.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Ejemplos que se ofrecen antes de escribir.
const searchExamples = [
  'Netflix',
  'Comida este mes',
  'Gastos de más de 100 mil',
  'Ingresos de noviembre',
  'Deudas pendientes',
  'Compras sin precio',
];

/// Resultados que se dibujan; el resto se resume para no cargar la lista.
const _maxShown = 100;

/// Abre el buscador.
void openSearch(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const SearchScreen()));

/// Morado del degradado de la marca, el mismo de Fip.
const _violet = Color(0xFF7C3AED);

/// Alto de la barra y del campo de búsqueda: el mismo en Resumen y en el
/// buscador para que abrirlo se sienta continuo.
const _barHeight = 56.0;

/// Lupa dentro de un círculo con el degradado de la marca.
class _SearchOrb extends StatelessWidget {
  const _SearchOrb();

  @override
  Widget build(BuildContext context) {
    final brand = AppTokens.of(context).brand;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [brand, _violet],
        ),
        boxShadow: [
          BoxShadow(
            color: brand.withValues(alpha: 0.3),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: const Icon(Icons.search_rounded, color: Colors.white, size: 22),
    );
  }
}

/// Borde y sombra de la barra y del campo: píldora con un brillo de la
/// marca.
BoxDecoration _pillDecoration(AppTokens tokens, {bool focused = false}) =>
    BoxDecoration(
      color: tokens.surface,
      borderRadius: BorderRadius.circular(_barHeight / 2),
      border: Border.all(
        color: tokens.brand.withValues(alpha: focused ? 0.7 : 0.3),
        width: focused ? 1.5 : 1,
      ),
      boxShadow: [
        BoxShadow(
          color: tokens.brand.withValues(alpha: 0.12),
          blurRadius: 20,
          offset: const Offset(0, 4),
        ),
      ],
    );

/// Barra de búsqueda de Resumen: se ve como un buscador y muestra, uno a
/// uno, ejemplos de lo que se puede escribir. Al tocarla abre el buscador.
class SearchBarButton extends StatefulWidget {
  const SearchBarButton({super.key});

  @override
  State<SearchBarButton> createState() => _SearchBarButtonState();
}

class _SearchBarButtonState extends State<SearchBarButton> {
  /// Ejemplos de la barra, sin "Netflix" solo, que no explica nada.
  static const _examples = [
    'comida este mes',
    'más de 50 mil',
    'netflix de noviembre',
    'deudas pendientes',
    'gastos del mes pasado',
  ];

  Timer? _timer;
  var _example = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 3200), (_) {
      // Quieta mientras otra pestaña la tapa o si se pidió menos movimiento.
      if (!mounted ||
          !TickerMode.valuesOf(context).enabled ||
          MediaQuery.disableAnimationsOf(context)) {
        return;
      }
      setState(() => _example = (_example + 1) % _examples.length);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: 'Buscar en tus movimientos',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: _pillDecoration(tokens),
        child: Material(
          type: MaterialType.transparency,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openSearch(context),
            child: SizedBox(
              height: _barHeight,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, right: 18),
                child: Row(
                  children: [
                    const _SearchOrb(),
                    const SizedBox(width: 12),
                    Text(
                      'Buscar',
                      style: textTheme.bodyLarge?.copyWith(
                        color: tokens.text,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ClipRect(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 380),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [...previous, ?current],
                          ),
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween(
                                    begin: const Offset(0, 0.6),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: Text(
                            '«${_examples[_example]}»',
                            key: ValueKey(_example),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium?.copyWith(
                              color: tokens.textMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 18,
                      color: tokens.brand,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Busca en las cuatro secciones con frases en lenguaje natural.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _search(String text) {
    _controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    setState(() {});
  }

  Future<void> _edit(SearchHit hit) => switch (hit.kind) {
    RecordKind.income => _editAs<Income>(hit),
    RecordKind.expense => _editAs<Expense>(hit),
    RecordKind.debt => _editAs<Debt>(hit),
    RecordKind.buy => _editAs<Buy>(hit),
  };

  Future<void> _editAs<T extends FinanceRecord>(SearchHit hit) async {
    final provider = context.read<RecordProvider<T>>();
    final original = hit.record as T;
    final updated = await showRecordForm<T>(
      context,
      kind: hit.kind,
      builder: provider.builder,
      initial: original,
    );
    if (updated != null) await provider.update(original, updated);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final records = <RecordKind, List<FinanceRecord>>{
      RecordKind.income: context.watch<RecordProvider<Income>>().records,
      RecordKind.expense: context.watch<RecordProvider<Expense>>().records,
      RecordKind.debt: context.watch<RecordProvider<Debt>>().records,
      RecordKind.buy: context.watch<RecordProvider<Buy>>().records,
    };
    final query = parseRecordQuery(_controller.text, now: DateTime.now());
    final hits = query.isEmpty
        ? const <SearchHit>[]
        : searchRecords(records, query);
    final bottom = MediaQuery.paddingOf(context).bottom;

    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(_barHeight / 2),
      borderSide: BorderSide.none,
    );
    final field = DecoratedBox(
      decoration: _pillDecoration(tokens, focused: true),
      child: TextField(
        key: const ValueKey('search-field'),
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        onChanged: (_) => setState(() {}),
        style: textTheme.bodyLarge,
        decoration: InputDecoration(
          hintText: 'Escribe lo que buscas…',
          filled: false,
          border: pill,
          enabledBorder: pill,
          focusedBorder: pill,
          contentPadding: const EdgeInsets.symmetric(vertical: 18),
          prefixIcon: const Padding(
            padding: EdgeInsets.only(left: 8, right: 12),
            child: _SearchOrb(),
          ),
          prefixIconConstraints: const BoxConstraints(minHeight: _barHeight),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Borrar',
                  icon: Icon(Icons.close_rounded, color: tokens.textMuted),
                  onPressed: () => _search(''),
                ),
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Buscar')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, bottom + 32),
        children: [
          ContentWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field,
                const SizedBox(height: 20),
                if (query.isEmpty)
                  _Examples(onPick: _search)
                else ...[
                  if (query.labels.isNotEmpty) ...[
                    _Understood(labels: query.labels),
                    const SizedBox(height: 12),
                  ],
                  if (hits.isEmpty)
                    SectionCard(
                      child: EmptyState(
                        color: tokens.brand,
                        title: 'No encontramos nada',
                        message:
                            'Prueba con otra palabra o quita algún filtro. '
                            'Puedes escribir sin tildes o con errores.',
                      ),
                    )
                  else ...[
                    FadeSlideIn(child: _Totals(hits: hits)),
                    const SizedBox(height: 16),
                    SectionCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final (i, hit)
                              in hits.take(_maxShown).indexed) ...[
                            if (i > 0) const Divider(indent: 70, height: 1),
                            RecordTile(
                              key: ObjectKey(hit.record),
                              record: hit.record,
                              kind: hit.kind,
                              onTap: () => _edit(hit),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (hits.length > _maxShown)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          'Mostramos $_maxShown de ${hits.length}. Agrega '
                          'una palabra, un mes o un monto para afinar.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodySmall?.copyWith(
                            color: tokens.textMuted,
                          ),
                        ),
                      ),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ejemplos para empezar, y qué entiende el buscador.
class _Examples extends StatelessWidget {
  const _Examples({required this.onPick});

  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Prueba con'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final example in searchExamples)
              ActionChip(
                avatar: Icon(
                  Icons.north_west_rounded,
                  size: 16,
                  color: tokens.brand,
                ),
                label: Text(example),
                labelStyle: TextStyle(
                  color: tokens.text,
                  fontWeight: FontWeight.w500,
                ),
                backgroundColor: tokens.brand.withValues(alpha: 0.08),
                side: BorderSide(color: tokens.brand.withValues(alpha: 0.22)),
                shape: const StadiumBorder(),
                onPressed: () => onPick(example),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          'Escribe como hablas: entendemos nombres, categorías, secciones, '
          'meses ("octubre", "mes pasado"), montos ("más de 50 mil") y '
          'estados ("pendientes", "sin fecha"), aunque escribas sin tildes o '
          'con errores.',
          style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
        ),
      ],
    );
  }
}

/// Filtros que se entendieron de la frase.
class _Understood extends StatelessWidget {
  const _Understood({required this.labels});

  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Icon(Icons.auto_awesome_rounded, size: 16, color: tokens.brand),
        for (final label in labels)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: tokens.brand.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: tokens.brand,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

/// Cuántos resultados hay y cuánto suman en cada sección.
class _Totals extends StatelessWidget {
  const _Totals({required this.hits});

  final List<SearchHit> hits;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final totals = <RecordKind, double>{};
    for (final hit in hits) {
      totals[hit.kind] = (totals[hit.kind] ?? 0) + hit.record.amount;
    }
    final kinds = [
      for (final kind in RecordKind.values)
        if (totals.containsKey(kind)) kind,
    ];
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hits.length == 1 ? '1 resultado' : '${hits.length} resultados',
            style: textTheme.labelMedium?.copyWith(color: tokens.textMuted),
          ),
          const SizedBox(height: 8),
          for (final kind in kinds)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  Icon(kind.icon, size: 18, color: kind.accent(context)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(kind.title, style: textTheme.bodyMedium),
                  ),
                  Text(
                    formatCop(totals[kind]!),
                    style: textTheme.titleMedium?.copyWith(
                      color: kind.accent(context),
                      fontWeight: FontWeight.w700,
                      fontFeatures: tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
