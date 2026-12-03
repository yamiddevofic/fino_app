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

/// Barra que parece un campo de búsqueda y abre el buscador al tocarla.
class SearchBarButton extends StatelessWidget {
  const SearchBarButton({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Semantics(
      button: true,
      label: 'Buscar',
      child: Material(
        color: tokens.surface.withValues(alpha: 0.8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: tokens.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openSearch(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.search_rounded, color: tokens.textMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Busca: netflix, comida este mes, más de 50 mil…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(color: tokens.textMuted),
                  ),
                ),
              ],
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

    final field = TextField(
      key: const ValueKey('search-field'),
      controller: _controller,
      autofocus: true,
      textInputAction: TextInputAction.search,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: 'Netflix, comida en octubre, más de 50 mil…',
        prefixIcon: Icon(Icons.search_rounded, color: tokens.textMuted),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Borrar',
                icon: Icon(Icons.close_rounded, color: tokens.textMuted),
                onPressed: () => _search(''),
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
                const SizedBox(height: 16),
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
                label: Text(example),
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
