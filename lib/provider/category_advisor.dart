import 'dart:math';

import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/provider/subscription_detector.dart';

/// Modelo de decisión rápido ("Sistema 1") para organizar categorías.
///
/// No genera texto ni usa la red: decide con reglas y estadística sobre los
/// propios registros, en milisegundos y en el dispositivo. Combina tres
/// señales:
///
/// * Nombres casi iguales: tildes, mayúsculas, plurales o errores de tipeo.
/// * Un léxico de conceptos ([_concepts]) que sabe, por ejemplo, que
///   «Iglesia» y «Limosna» son lo mismo para un presupuesto.
/// * Un clasificador Naive Bayes entrenado con los registros ya
///   categorizados, para asignar categoría a los que no la tienen.
///
/// Cuando no está seguro se abstiene: solo propone lo que tiene evidencia.
/// Las propuestas no se aplican solas; el usuario las revisa.
sealed class CategorySuggestion {
  const CategorySuggestion();

  /// Explicación corta para el usuario.
  String get reason;
}

/// Juntar varias categorías en una. [into] puede ser una de ellas o un nombre
/// nuevo que las agrupa.
class MergeCategories extends CategorySuggestion {
  const MergeCategories({
    required this.from,
    required this.into,
    required this.records,
    required this.reason,
  });

  final List<String> from;
  final String into;

  /// Registros que cambiarán de categoría.
  final int records;

  @override
  final String reason;
}

/// Poner una categoría a un registro sin categoría o en «Otro».
class AssignCategory extends CategorySuggestion {
  const AssignCategory({
    required this.recordId,
    required this.recordName,
    required this.current,
    required this.category,
    required this.confidence,
    required this.reason,
  });

  final String recordId;
  final String recordName;
  final String? current;
  final String category;

  /// Entre 0 y 1.
  final double confidence;

  @override
  final String reason;
}

/// Quitar una categoría propia que ningún registro usa.
class RemoveUnused extends CategorySuggestion {
  const RemoveUnused(this.name);

  final String name;

  @override
  String get reason => 'Ningún registro la usa';
}

/// Confianza mínima para asignar una categoría a un registro sin ella, y a
/// uno que está en «Otro» (cambiar una elección del usuario exige más).
const _minConfidence = 0.75;
const _minConfidenceFromOther = 0.85;

/// Propone cómo organizar las categorías de [kind]: primero las fusiones,
/// luego las asignaciones (ya con los nombres resultantes) y por último las
/// categorías sin uso.
List<CategorySuggestion> adviseCategories({
  required RecordKind kind,
  required List<String> custom,
  required Iterable<FinanceRecord> records,
}) {
  final predefined = kind.categories;
  final all = [
    ...predefined.where((c) => c != 'Otro'),
    ...custom,
    if (predefined.contains('Otro')) 'Otro',
  ];
  final counts = <String, int>{};
  for (final r in records) {
    if (r.category case final c?) {
      counts.update(c, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  // Categorías que usan los registros aunque ya no estén en la lista.
  final used = {...all, ...counts.keys};

  final merges = _merges(kind, used, predefined, counts);
  final renamed = <String, String>{
    for (final m in merges)
      for (final f in m.from) f: m.into,
  };
  String finalName(String c) => renamed[c] ?? c;

  final model = CategoryModel.train(
    kind: kind,
    records: [
      for (final r in records)
        if (r.category case final c? when c != 'Otro') (r.name, finalName(c)),
    ],
    categories: {for (final c in used) finalName(c)},
  );

  final assigns = <AssignCategory>[];
  for (final r in records) {
    final id = r.id;
    final current = r.category;
    if (id == null || (current != null && current != 'Otro')) continue;
    final prediction = model.predict(r.name);
    if (prediction == null) continue;
    final threshold = current == null
        ? _minConfidence
        : _minConfidenceFromOther;
    if (prediction.confidence < threshold || prediction.category == current) {
      continue;
    }
    assigns.add(
      AssignCategory(
        recordId: id,
        recordName: r.name,
        current: current,
        category: prediction.category,
        confidence: prediction.confidence,
        reason: prediction.reason,
      ),
    );
  }

  if (kind == RecordKind.expense) {
    assigns.addAll(
      _payPerUseMoves(records, {for (final c in used) finalName(c)}),
    );
  }

  final merged = {for (final m in merges) ...m.from};
  final unused = [
    for (final c in custom)
      if ((counts[c] ?? 0) == 0 &&
          !merged.contains(c) &&
          !renamed.containsValue(c))
        RemoveUnused(c),
  ];

  return [...merges, ...assigns, ...unused];
}

/// Pagos de IA por consumo: tokens, créditos de una API.
final _aiUsage = RegExp(
  r'\b(tokens?|openrouter|open router|openai|anthropic|api|ia|ai|gpt|llm)\b',
);

/// Palabras que no dicen de qué servicio es un pago.
final _filler = RegExp(r'\b(en|de|del|la|el|para|a)\b');

/// Gastos de pago por uso (créditos, tokens, recargas) guardados en una
/// categoría de suscripciones: no se cobran solos cada mes, así que van en
/// una categoría propia donde se les puede poner un tope. También mueve los
/// otros gastos de ese servicio ("Open Router AI" junto a "Créditos en
/// OpenRouter").
List<AssignCategory> _payPerUseMoves(
  Iterable<FinanceRecord> records,
  Set<String> categories,
) {
  final inSubscriptions = [
    for (final r in records)
      if (r.id != null && isSubscriptionCategory(r.category)) r,
  ];
  String compact(String text) => text.replaceAll(' ', '');
  final paid = [
    for (final r in inSubscriptions)
      if (payPerUseWords.hasMatch(categoryKey(r.name))) r,
  ];
  if (paid.isEmpty) return const [];
  final services = {
    for (final r in paid)
      compact(
        categoryKey(
          r.name,
        ).replaceAll(payPerUseWords, ' ').replaceAll(_filler, ' '),
      ),
  }..removeWhere((s) => s.length < 4);

  String target(String name) {
    final wanted = _aiUsage.hasMatch(categoryKey(name))
        ? 'Consumo IA'
        : 'Pago por uso';
    for (final c in categories) {
      if (categoryKey(c) == categoryKey(wanted)) return c;
    }
    return wanted;
  }

  return [
    for (final r in inSubscriptions)
      if (paid.contains(r) ||
          services.any((s) => compact(categoryKey(r.name)).startsWith(s)))
        AssignCategory(
          recordId: r.id!,
          recordName: r.name,
          current: r.category,
          category: target(r.name),
          confidence: .9,
          reason: 'Es pago por uso, no una suscripción',
        ),
  ];
}

/// Agrupa las categorías equivalentes: mismo concepto del léxico o nombres
/// casi iguales.
List<MergeCategories> _merges(
  RecordKind kind,
  Set<String> categories,
  List<String> predefined,
  Map<String, int> counts,
) {
  final concepts = _concepts[kind] ?? const {};
  final groups = <String, Set<String>>{};
  final groupReason = <String, String>{};

  for (final c in categories) {
    if (c == 'Otro') continue;
    final concept = _conceptOf(c, concepts);
    if (concept != null) {
      groups.putIfAbsent('concept:$concept', () => {}).add(c);
      groupReason['concept:$concept'] = 'Son del mismo tipo de gasto';
    }
  }

  // Nombres casi iguales que el léxico no conoce ("Regalo" y "Regalos").
  final loose = [
    for (final c in categories)
      if (c != 'Otro' && !groups.values.any((g) => g.contains(c))) c,
  ];
  for (var i = 0; i < loose.length; i++) {
    for (var j = i + 1; j < loose.length; j++) {
      if (_similarNames(loose[i], loose[j])) {
        final key = groups.keys.firstWhere(
          (k) => groups[k]!.contains(loose[i]) || groups[k]!.contains(loose[j]),
          orElse: () => 'name:${loose[i]}',
        );
        groups.putIfAbsent(key, () => {}).addAll([loose[i], loose[j]]);
        groupReason[key] = 'Tienen casi el mismo nombre';
      }
    }
  }

  final result = <MergeCategories>[];
  for (final MapEntry(key: key, value: members) in groups.entries) {
    if (members.length < 2) continue;
    final ordered = members.toList()
      ..sort((a, b) => (counts[b] ?? 0).compareTo(counts[a] ?? 0));
    // Destino: una predefinida del grupo; si no, el nombre del concepto; si
    // no, la más usada.
    final concept = key.startsWith('concept:') ? key.substring(8) : null;
    final into =
        ordered.where(predefined.contains).firstOrNull ??
        (concept != null
            ? (members
                      .where((m) => categoryKey(m) == categoryKey(concept))
                      .firstOrNull ??
                  concept)
            : ordered.first);
    final from = [
      for (final m in ordered)
        if (m != into) m,
    ];
    if (from.isEmpty) continue;
    result.add(
      MergeCategories(
        from: from,
        into: into,
        records: from.fold(0, (sum, c) => sum + (counts[c] ?? 0)),
        reason: groupReason[key]!,
      ),
    );
  }
  result.sort((a, b) => b.records.compareTo(a.records));
  return result;
}

/// Concepto del léxico al que pertenece el nombre de una categoría.
String? _conceptOf(String category, Map<String, List<String>> concepts) {
  final tokens = _tokens(category);
  for (final MapEntry(key: concept, value: stems) in concepts.entries) {
    if (categoryKey(concept) == categoryKey(category)) return concept;
    for (final t in tokens) {
      if (stems.any((s) => _matches(t, s))) return concept;
    }
  }
  return null;
}

bool _similarNames(String a, String b) {
  final sa = _stem(categoryKey(a)), sb = _stem(categoryKey(b));
  if (sa == sb) return true;
  final shortest = min(sa.length, sb.length);
  return shortest >= 5 && _distance(sa, sb) <= (shortest >= 8 ? 2 : 1);
}

/// Predicción de [CategoryModel].
class CategoryPrediction {
  const CategoryPrediction(this.category, this.confidence, this.reason);

  final String category;
  final double confidence;
  final String reason;
}

/// Clasificador Naive Bayes sobre las palabras de la descripción, con el
/// léxico de conceptos como conocimiento previo.
class CategoryModel {
  CategoryModel._(
    this._kind,
    this._exact,
    this._tokenCounts,
    this._totals,
    this._categories,
  );

  /// Entrena con pares (descripción, categoría). [categories] son las
  /// categorías a las que puede asignar.
  factory CategoryModel.train({
    required RecordKind kind,
    required Iterable<(String, String)> records,
    required Set<String> categories,
  }) {
    final exact = <String, Map<String, int>>{};
    final tokenCounts = <String, Map<String, int>>{};
    final totals = <String, int>{};
    for (final (name, category) in records) {
      final key = categoryKey(name);
      exact
          .putIfAbsent(key, () => {})
          .update(category, (n) => n + 1, ifAbsent: () => 1);
      totals.update(category, (n) => n + 1, ifAbsent: () => 1);
      for (final t in _tokens(name)) {
        tokenCounts
            .putIfAbsent(category, () => {})
            .update(t, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return CategoryModel._(kind, exact, tokenCounts, totals, categories);
  }

  final RecordKind _kind;
  final Map<String, Map<String, int>> _exact;
  final Map<String, Map<String, int>> _tokenCounts;
  final Map<String, int> _totals;
  final Set<String> _categories;

  /// Categoría más probable para [name], o `null` si no hay evidencia.
  CategoryPrediction? predict(String name) {
    // 1. Misma descripción ya categorizada antes: decisión directa.
    if (_exact[categoryKey(name)] case final seen?) {
      final total = seen.values.fold(0, (a, b) => a + b);
      final best = seen.entries.reduce((a, b) => a.value >= b.value ? a : b);
      if (_categories.contains(best.key)) {
        return CategoryPrediction(
          best.key,
          best.value / total,
          total == 1
              ? 'Ya la usaste para «$name»'
              : 'Así la registraste $total veces',
        );
      }
    }

    // 2. Palabras de la descripción: historial más léxico.
    final tokens = _tokens(name);
    if (tokens.isEmpty) return null;
    final concepts = _concepts[_kind] ?? const {};
    final vocabulary =
        {for (final m in _tokenCounts.values) ...m.keys}.length + 1;
    final totalRecords = _totals.values.fold(0, (a, b) => a + b);

    final scores = <String, double>{};
    final evidence = <String, String>{};
    for (final category in _categories) {
      if (category == 'Otro') continue;
      final concept = _conceptOf(category, concepts);
      final stems = concept == null ? const <String>[] : concepts[concept]!;
      final counts = _tokenCounts[category] ?? const {};
      final total = counts.values.fold(0, (a, b) => a + b);
      var score = log(
        ((_totals[category] ?? 0) + 1) / (totalRecords + _categories.length),
      );
      var supported = false;
      for (final t in tokens) {
        // El léxico vale como si la palabra se hubiera visto 3 veces.
        final lexicon = stems.any((s) => _matches(t, s)) ? 3 : 0;
        final seen = (counts[t] ?? 0) + lexicon;
        if (seen > 0) {
          supported = true;
          evidence[category] ??= lexicon > 0
              ? 'Por la palabra «$t»'
              : 'Por registros parecidos';
        }
        score += log((seen + 0.5) / (total + 3 + 0.5 * vocabulary));
      }
      if (supported) scores[category] = score;
    }
    if (scores.isEmpty) return null;

    // Probabilidad relativa entre las candidatas con evidencia, más una
    // candidata "ninguna" para no forzar decisiones con poca señal.
    final best = scores.entries.reduce((a, b) => a.value >= b.value ? a : b);
    final maxScore = best.value;
    final none = maxScore - 2.5;
    final denominator =
        scores.values.fold(0.0, (s, v) => s + exp(v - maxScore)) +
        exp(none - maxScore);
    return CategoryPrediction(best.key, 1 / denominator, evidence[best.key]!);
  }
}

/// Sugiere la categoría de un registro nuevo según su descripción.
CategoryPrediction? suggestCategory({
  required RecordKind kind,
  required String name,
  required List<String> categories,
  required Iterable<FinanceRecord> records,
}) {
  if (name.trim().length < 3) return null;
  final prediction = CategoryModel.train(
    kind: kind,
    records: [
      for (final r in records)
        if (r.category case final c? when c != 'Otro') (r.name, c),
    ],
    categories: categories.toSet(),
  ).predict(name);
  return prediction != null && prediction.confidence >= _minConfidence
      ? prediction
      : null;
}

/// Palabras significativas, sin tildes y en singular aproximado.
List<String> _tokens(String text) => [
  for (final word in categoryKey(text).split(RegExp(r'[^a-z0-9ñ]+')))
    if (word.length >= 3 && !_stopWords.contains(word)) _stem(word),
];

String _stem(String word) {
  if (word.length > 5 && word.endsWith('es')) {
    return word.substring(0, word.length - 2);
  }
  if (word.length > 4 && word.endsWith('s')) {
    return word.substring(0, word.length - 1);
  }
  return word;
}

/// Si la palabra [token] corresponde a la raíz [stem] del léxico.
bool _matches(String token, String stem) =>
    token.startsWith(stem) ||
    (token.length >= 4 && stem.startsWith(token)) ||
    (token.length >= 6 && _distance(token, stem) <= 1);

int _distance(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = [i, ...List<int>.filled(b.length, 0)];
    for (var j = 1; j <= b.length; j++) {
      current[j] = min(
        min(current[j - 1] + 1, previous[j] + 1),
        previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
      );
    }
    previous = current;
  }
  return previous[b.length];
}

const _stopWords = {
  'con', 'para', 'por', 'del', 'las', 'los', 'una', 'uno', 'sin', 'mas', //
  'que', 'pro', 'the',
};

/// Léxico de conceptos por sección: nombre del concepto y raíces de las
/// palabras que lo indican (sin tildes).
const _concepts = <RecordKind, Map<String, List<String>>>{
  RecordKind.expense: {
    'Comida': [
      'comida',
      'almuerz',
      'desayun',
      'cena',
      'restaura',
      'arepa',
      'empanad',
      'sandwich',
      'yogur',
      'pan',
    ],
    'Antojos': [
      'antojo',
      'chatarra',
      'dulce',
      'golosina',
      'colacion',
      'mecato',
      'snack',
      'gomita',
      'chocola',
      'helado',
      'pipa',
      'bebida',
      'gaseosa',
      'gatorade',
      'powerade',
      'chocorramo',
      'millo',
    ],
    'Fe': [
      'fe',
      'iglesia',
      'religio',
      'limosna',
      'ofrenda',
      'diezmo',
      'donacion',
      'veladora',
      'vela',
      'misa',
      'sant',
      'virgen',
      'arcang',
      'bautiz',
    ],
    'Estudio': [
      'estudi',
      'util',
      'escolar',
      'fotocopia',
      'copia',
      'libro',
      'cuaderno',
      'lapicero',
      'anillad',
      'impresion',
      'curso',
      'post-it',
    ],
    'Suscripciones': [
      'suscripcion',
      'netflix',
      'spotify',
      'capcut',
      'claude',
      'gemini',
      'workspace',
      'openrouter',
      'credito',
      'chatgpt',
      'youtube',
      'disney',
      'icloud',
      'google one',
    ],
    'Vivienda': [
      'vivienda',
      'arriendo',
      'recibo',
      'limpieza',
      'aseo',
      'jabon',
      'lavadora',
    ],
    'Transporte': [
      'transporte',
      'taxi',
      'bus',
      'gasolina',
      'pasaje',
      'moto',
      'uber',
    ],
    'Salud': [
      'salud',
      'medicina',
      'medicament',
      'pastilla',
      'farmacia',
      'noxpirin',
      'crema de dient',
    ],
    'Regalos': ['regalo', 'obsequio'],
    'Tecnología': [
      'tecnologia',
      'audifono',
      'cargador',
      'extension',
      'celular',
      'computador',
    ],
    'Ropa': ['ropa', 'zapato', 'camisa', 'saco', 'pantalon'],
    'Deudas': ['deuda', 'prestamo', 'cuota'],
  },
  RecordKind.income: {
    'Freelance': [
      'freelance',
      'proyecto',
      'trabajo',
      'desarroll',
      'bitacora',
      'diapositiva',
      'hoja de vida',
      'edicion',
      'arreglo',
    ],
    'Salario': ['salario', 'nomina', 'sueldo', 'quincena'],
    'Regalo': ['regalo', 'comunion', 'cumplea'],
  },
  RecordKind.debt: {
    'Fiado': ['fiado', 'fianza', 'tienda'],
    'Tarjeta': ['tarjeta'],
    'Préstamo': ['prestamo'],
  },
  RecordKind.buy: {
    'Mercado': ['mercado', 'supermercado', 'viveres'],
    'Tecnología': [
      'tecnologia',
      'celular',
      'computador',
      'audifono',
      'cargador',
    ],
    'Ropa': ['ropa', 'zapato', 'camisa', 'pantalon'],
    'Hogar': ['hogar', 'mueble', 'cocina', 'nevera', 'lavadora'],
  },
};
