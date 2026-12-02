import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/category_advisor.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/record_provider.dart';
import 'package:fino_app/screen/categories_screen.dart';
import 'package:fino_app/theme/app_theme.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

/// Abre el formulario para crear un registro, o para editar [initial].
/// Devuelve el registro nuevo, o `null` si el usuario cancela.
Future<T?> showRecordForm<T extends FinanceRecord>(
  BuildContext context, {
  required RecordKind kind,
  required RecordBuilder<T> builder,
  T? initial,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        _RecordForm<T>(kind: kind, builder: builder, initial: initial),
  );
}

class _RecordForm<T extends FinanceRecord> extends StatefulWidget {
  const _RecordForm({required this.kind, required this.builder, this.initial});

  final RecordKind kind;
  final RecordBuilder<T> builder;
  final T? initial;

  @override
  State<_RecordForm<T>> createState() => _RecordFormState<T>();
}

class _RecordFormState<T extends FinanceRecord> extends State<_RecordForm<T>> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.initial == null || widget.initial!.pricePending
        ? ''
        : formatCop(widget.initial!.amount).replaceAll(r'$', '').trim(),
  );
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _note = TextEditingController(text: widget.initial?.note);
  late String? _category = widget.initial?.category;
  late bool _pricePending = widget.initial?.pricePending ?? false;
  late DateTime _date =
      widget.initial?.date ?? DateUtils.dateOnly(DateTime.now());

  bool get _editing => widget.initial != null;

  /// Categorías disponibles, más la del registro si ya no existe (por
  /// ejemplo, una categoría propia que se borró).
  List<String> _categoryOptions(CategoryProvider categories) {
    final options = categories.all(widget.kind);
    final current = widget.initial?.category;
    return current == null || options.contains(current)
        ? options
        : [...options, current];
  }

  Future<void> _addCategory() async {
    final categories = context.read<CategoryProvider>();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NewCategoryDialog(
        validate: (value) => categories.validate(widget.kind, value),
        accent: widget.kind.accent(context),
      ),
    );
    if (name == null) return;
    await categories.add(widget.kind, name);
    setState(() => _category = name.trim());
  }

  /// Categoría que propone el modelo de decisión según la descripción,
  /// mientras el usuario no haya elegido una.
  CategoryPrediction? _suggestion(CategoryProvider categories) {
    if (_category != null) return null;
    return suggestCategory(
      kind: widget.kind,
      name: _name.text,
      categories: categories.all(widget.kind),
      records: context.read<RecordProvider<T>>().records,
    );
  }

  @override
  void initState() {
    super.initState();
    // Recalcula la sugerencia mientras se escribe la descripción.
    _name.addListener(() => setState(() {}));
  }

  Future<void> _organizeCategories() async {
    final categories = context.read<CategoryProvider>();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoriesScreen<T>(kind: widget.kind),
      ),
    );
    // La categoría elegida pudo renombrarse o fusionarse con otra.
    final selected = _category;
    if (selected != null && mounted) {
      setState(() => _category = categories.find(widget.kind, selected));
    }
  }

  Future<void> _removeCategory(String name) async {
    final categories = context.read<CategoryProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('¿Eliminar "$name"?'),
        content: const Text('Los registros que ya la usan la conservan.'),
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
    if (confirmed != true) return;
    await categories.remove(widget.kind, name);
    if (_category == name && widget.initial?.category != name) {
      setState(() => _category = null);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 5),
    );
    if (picked != null) setState(() => _date = picked);
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final note = _note.text.trim();
    Navigator.pop(
      context,
      widget.builder(
        name: _name.text.trim(),
        amount: _pricePending ? 0 : parseAmount(_amount.text)!,
        date: _date,
        category: _category,
        note: note.isEmpty ? null : note,
        done: widget.initial?.done ?? false,
        pricePending: _pricePending,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final accent = widget.kind.accent(context);
    final textTheme = Theme.of(context).textTheme;
    final categories = context.watch<CategoryProvider>();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${_editing ? 'Editar' : 'Nuevo'} ${widget.kind.singular}',
                style: textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _amount,
                enabled: !_pricePending,
                autofocus: !_editing,
                cursorColor: accent,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.next,
                style: textTheme.headlineMedium?.copyWith(
                  color: accent,
                  fontFeatures: tabularFigures,
                ),
                decoration: InputDecoration(
                  hintText: '0',
                  prefixText: r'$ ',
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: accent, width: 1.5),
                  ),
                  prefixStyle: textTheme.headlineMedium?.copyWith(
                    color: tokens.textMuted,
                  ),
                ),
                validator: (value) {
                  if (_pricePending) return null;
                  final amount = parseAmount(value ?? '');
                  if (amount == null || amount <= 0) {
                    return 'Ingresa un monto mayor que cero';
                  }
                  return null;
                },
              ),
              if (widget.kind.allowsPendingPrice)
                CheckboxListTile(
                  value: _pricePending,
                  onChanged: (value) {
                    setState(() => _pricePending = value ?? false);
                    if (_pricePending) _amount.clear();
                  },
                  activeColor: accent,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Precio por definir'),
                  subtitle: Text(
                    'Lo agregas después editando la compra.',
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textMuted,
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(labelText: 'Descripción'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Ingresa una descripción'
                    : null,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text('Categoría', style: textTheme.labelMedium),
                  ),
                  TextButton.icon(
                    onPressed: _organizeCategories,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Organizar'),
                    style: TextButton.styleFrom(
                      foregroundColor: accent,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (_suggestion(categories) case final suggestion?)
                    ActionChip(
                      key: const ValueKey('category-suggestion'),
                      avatar: Icon(
                        Icons.auto_awesome_rounded,
                        size: 18,
                        color: accent,
                      ),
                      label: Text('Sugerida: ${suggestion.category}'),
                      tooltip: suggestion.reason,
                      onPressed: () =>
                          setState(() => _category = suggestion.category),
                    ),
                  for (final c in _categoryOptions(categories))
                    GestureDetector(
                      onLongPress: categories.isCustom(widget.kind, c)
                          ? () => _removeCategory(c)
                          : null,
                      child: ChoiceChip(
                        label: Text(c),
                        selected: _category == c,
                        showCheckmark: false,
                        selectedColor: accent.withValues(alpha: 0.16),
                        labelStyle: TextStyle(
                          color: _category == c ? accent : tokens.text,
                          fontWeight: _category == c
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                        onSelected: (selected) =>
                            setState(() => _category = selected ? c : null),
                      ),
                    ),
                  ActionChip(
                    avatar: Icon(Icons.add_rounded, size: 18, color: accent),
                    label: const Text('Nueva'),
                    tooltip: 'Crear categoría',
                    onPressed: _addCategory,
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Material(
                color: tokens.surfaceMuted,
                borderRadius: BorderRadius.circular(14),
                child: ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  leading: Icon(Icons.event_outlined, color: tokens.textMuted),
                  title: Text(DateFormat.yMMMMd('es').format(_date)),
                  trailing: Icon(Icons.chevron_right, color: tokens.textMuted),
                  onTap: _pickDate,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _note,
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Nota (opcional)'),
              ),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: widget.kind.onAccent(context),
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  textStyle: const TextStyle(
                    fontFamily: 'Poppins',
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: _submit,
                child: Text(_editing ? 'Guardar cambios' : 'Agregar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NewCategoryDialog extends StatefulWidget {
  const _NewCategoryDialog({required this.validate, required this.accent});

  final String? Function(String) validate;
  final Color accent;

  @override
  State<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends State<_NewCategoryDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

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
    return AlertDialog(
      title: const Text('Nueva categoría'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          maxLength: maxCategoryLength,
          cursorColor: widget.accent,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'Ej.: Mascotas'),
          onFieldSubmitted: (_) => _submit(),
          validator: (value) => widget.validate(value ?? ''),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: widget.accent,
            foregroundColor: onColor(widget.accent),
          ),
          onPressed: _submit,
          child: const Text('Crear'),
        ),
      ],
    );
  }
}
