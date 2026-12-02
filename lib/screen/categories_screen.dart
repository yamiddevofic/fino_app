import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/category_actions.dart';
import 'package:fino_app/provider/category_advisor.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Categorías de una sección con cuántos registros usan cada una. Las
/// propias se pueden renombrar, fusionar con otra o eliminar; los registros
/// se mueven con ellas.
class CategoriesScreen<T extends FinanceRecord> extends StatelessWidget {
  const CategoriesScreen({super.key, required this.kind});

  final RecordKind kind;

  @override
  Widget build(BuildContext context) {
    final categories = context.watch<CategoryProvider>();
    final records = context.watch<RecordProvider<T>>();
    final counts = records.categoryCounts;
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    final custom = categories.custom(kind);
    final listed = categories.all(kind).toSet();
    // Categorías que siguen en registros pero ya no están en la lista.
    final orphans = [
      for (final name in counts.keys)
        if (name != null && !listed.contains(name)) name,
    ]..sort();
    final predefined = kind.categories;

    Widget tile(String name, {bool editable = true, bool orphan = false}) {
      final count = counts[name] ?? 0;
      return ListTile(
        leading: Icon(kind.iconFor(name), color: kind.accent(context)),
        title: Text(name),
        subtitle: Text(
          [
            count == 0
                ? 'Sin registros'
                : count == 1
                ? '1 registro'
                : '$count registros',
            if (orphan) 'ya no está en la lista',
          ].join(' · '),
          style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
        ),
        trailing: editable
            ? PopupMenuButton<_Action>(
                tooltip: 'Opciones de $name',
                onSelected: (action) =>
                    _run(context, action, name, orphan: orphan),
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: _Action.rename,
                    child: Text('Renombrar'),
                  ),
                  const PopupMenuItem(
                    value: _Action.merge,
                    child: Text('Fusionar con…'),
                  ),
                  if (!orphan)
                    const PopupMenuItem(
                      value: _Action.delete,
                      child: Text('Eliminar'),
                    ),
                ],
              )
            : null,
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text('Categorías de ${kind.title}')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          ContentWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: FilledButton.tonalIcon(
                    onPressed: () => _organize(context),
                    icon: const Icon(Icons.auto_fix_high_rounded),
                    label: const Text('Organizar automáticamente'),
                  ),
                ),
                _Header('Tus categorías'),
                if (custom.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      'Aún no creas categorías. Usa «Nueva» al registrar un '
                      '${kind.singular}.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
                for (final name in custom) tile(name),
                if (orphans.isNotEmpty) ...[
                  _Header('Para revisar'),
                  for (final name in orphans) tile(name, orphan: true),
                ],
                _Header('Predefinidas'),
                for (final name in predefined) tile(name, editable: false),
                if (counts[null] case final uncategorized?)
                  ListTile(
                    leading: Icon(kind.icon, color: tokens.textMuted),
                    title: const Text('Sin categoría'),
                    subtitle: Text(
                      uncategorized == 1
                          ? '1 registro'
                          : '$uncategorized registros',
                      style: textTheme.bodySmall?.copyWith(
                        color: tokens.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Pide propuestas al modelo de decisión, deja que el usuario elija cuáles
  /// aplicar y las aplica.
  Future<void> _organize(BuildContext context) async {
    final categories = context.read<CategoryProvider>();
    final records = context.read<RecordProvider<T>>();
    final messenger = ScaffoldMessenger.of(context);
    final suggestions = adviseCategories(
      kind: kind,
      custom: categories.custom(kind),
      records: records.records,
    );
    if (suggestions.isEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Tus categorías ya están en orden')),
        );
      return;
    }
    final accepted = await Navigator.of(context).push<List<CategorySuggestion>>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) =>
            _SuggestionsScreen(kind: kind, suggestions: suggestions),
      ),
    );
    if (accepted == null || accepted.isEmpty) return;
    await applySuggestions(
      categories: categories,
      records: records,
      kind: kind,
      suggestions: accepted,
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            accepted.length == 1
                ? 'Se aplicó 1 cambio'
                : 'Se aplicaron ${accepted.length} cambios',
          ),
        ),
      );
  }

  Future<void> _run(
    BuildContext context,
    _Action action,
    String name, {
    required bool orphan,
  }) async {
    final categories = context.read<CategoryProvider>();
    final records = context.read<RecordProvider<T>>();
    final messenger = ScaffoldMessenger.of(context);

    final String? target;
    switch (action) {
      case _Action.rename:
        target = await showDialog<String>(
          context: context,
          builder: (_) => _RenameDialog(
            name: name,
            existing: (value) {
              final match = categories.find(kind, value);
              return match == name ? null : match;
            },
          ),
        );
      case _Action.merge:
        target = await showDialog<String>(
          context: context,
          builder: (_) => _MergeDialog(
            name: name,
            options: [
              for (final c in categories.all(kind))
                if (c != name) c,
            ],
          ),
        );
      case _Action.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('¿Eliminar «$name»?'),
            content: const Text('Sus registros pasarán a «Otro».'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Eliminar'),
              ),
            ],
          ),
        );
        target = confirmed == true ? 'Otro' : null;
    }
    if (target == null) return;

    final moved = await moveCategory(
      categories: categories,
      records: records,
      kind: kind,
      from: name,
      to: target,
    );
    final result = categories.find(kind, target) ?? target;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            moved == 0
                ? 'Listo: «$result»'
                : '${moved == 1 ? '1 registro pasó' : '$moved registros pasaron'}'
                      ' a «$result»',
          ),
        ),
      );
  }
}

enum _Action { rename, merge, delete }

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.labelMedium),
  );
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.name, required this.existing});

  final String name;

  /// Otra categoría con un nombre equivalente, si la hay.
  final String? Function(String) existing;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.name);
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing(_controller.text);
    return AlertDialog(
      title: Text('Renombrar «${widget.name}»'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          maxLength: maxCategoryLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Nombre',
            helperText: existing == null
                ? null
                : 'Ya existe «$existing»: se fusionarán',
          ),
          validator: (value) =>
              (value ?? '').trim().isEmpty ? 'Escribe un nombre' : null,
          onChanged: (_) => setState(() {}),
          onFieldSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(existing == null ? 'Guardar' : 'Fusionar'),
        ),
      ],
    );
  }
}

class _MergeDialog extends StatefulWidget {
  const _MergeDialog({required this.name, required this.options});

  final String name;
  final List<String> options;

  @override
  State<_MergeDialog> createState() => _MergeDialogState();
}

class _MergeDialogState extends State<_MergeDialog> {
  String? _target;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Fusionar «${widget.name}» con…'),
      contentPadding: const EdgeInsets.only(top: 12),
      content: SizedBox(
        width: double.maxFinite,
        child: RadioGroup<String>(
          groupValue: _target,
          onChanged: (value) => setState(() => _target = value),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final option in widget.options)
                RadioListTile<String>(value: option, title: Text(option)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _target == null
              ? null
              : () => Navigator.pop(context, _target),
          child: const Text('Fusionar'),
        ),
      ],
    );
  }
}

/// Propuestas del modelo de decisión, todas marcadas para aplicar; el
/// usuario desmarca las que no quiera.
class _SuggestionsScreen extends StatefulWidget {
  const _SuggestionsScreen({required this.kind, required this.suggestions});

  final RecordKind kind;
  final List<CategorySuggestion> suggestions;

  @override
  State<_SuggestionsScreen> createState() => _SuggestionsScreenState();
}

class _SuggestionsScreenState extends State<_SuggestionsScreen> {
  late final _selected = {...widget.suggestions};

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final merges = widget.suggestions.whereType<MergeCategories>().toList();
    final assigns = widget.suggestions.whereType<AssignCategory>().toList();
    final unused = widget.suggestions.whereType<RemoveUnused>().toList();

    Widget option(CategorySuggestion s, String title, String subtitle) =>
        CheckboxListTile(
          value: _selected.contains(s),
          onChanged: (value) => setState(
            () => value == true ? _selected.add(s) : _selected.remove(s),
          ),
          title: Text(title),
          subtitle: Text(
            subtitle,
            style: textTheme.bodySmall?.copyWith(color: tokens.textMuted),
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Propuestas')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          ContentWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    'Revisa lo que encontró Fino en tus ${widget.kind.title.toLowerCase()}. '
                    'Desmarca lo que no quieras cambiar.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ),
                if (merges.isNotEmpty) ...[
                  const _Header('Juntar categorías'),
                  for (final m in merges)
                    option(
                      m,
                      '${m.from.join(', ')} → ${m.into}',
                      '${m.reason} · ${m.records == 1 ? '1 registro' : '${m.records} registros'}',
                    ),
                ],
                if (assigns.isNotEmpty) ...[
                  const _Header('Poner categoría'),
                  for (final a in assigns)
                    option(
                      a,
                      '${a.recordName} → ${a.category}',
                      '${a.reason} · ${(a.confidence * 100).round()}% seguro'
                          '${a.current == null ? '' : ' · hoy en ${a.current}'}',
                    ),
                ],
                if (unused.isNotEmpty) ...[
                  const _Header('Quitar'),
                  for (final u in unused) option(u, u.name, u.reason),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _selected.isEmpty
                ? null
                : () => Navigator.pop(context, [
                    for (final s in widget.suggestions)
                      if (_selected.contains(s)) s,
                  ]),
            child: Text('Aplicar (${_selected.length})'),
          ),
        ),
      ),
    );
  }
}
