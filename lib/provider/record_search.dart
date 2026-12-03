import 'package:fino_app/models/finance_record.dart';
import 'package:fino_app/models/record_kind.dart';
import 'package:fino_app/provider/category_provider.dart';
import 'package:fino_app/utils/amount.dart';
import 'package:intl/intl.dart';

/// Un registro encontrado, con su sección.
typedef SearchHit = ({RecordKind kind, FinanceRecord record});

/// Búsqueda interpretada: lo que el usuario escribió en lenguaje natural
/// ("gastos de comida en octubre de más de 50 mil") convertido en filtros.
class RecordQuery {
  const RecordQuery({
    this.kinds = const {},
    this.from,
    this.to,
    this.min,
    this.max,
    this.done,
    this.undated = false,
    this.noPrice = false,
    this.noCategory = false,
    this.terms = const [],
    this.labels = const [],
  });

  /// Secciones; vacío es todas.
  final Set<RecordKind> kinds;

  /// Primer y último día, incluidos.
  final DateTime? from;
  final DateTime? to;

  final double? min;
  final double? max;

  /// `true`: ya pagadas o compradas; `false`: pendientes.
  final bool? done;
  final bool undated;
  final bool noPrice;
  final bool noCategory;

  /// Palabras que se buscan en el nombre, la categoría y la nota.
  final List<String> terms;

  /// Filtros entendidos, para mostrarlos: "Gastos", "Noviembre 2026".
  final List<String> labels;

  bool get isEmpty => terms.isEmpty && labels.isEmpty;
}

const _months = {
  'enero': 1,
  'febrero': 2,
  'marzo': 3,
  'abril': 4,
  'mayo': 5,
  'junio': 6,
  'julio': 7,
  'agosto': 8,
  'septiembre': 9,
  'setiembre': 9,
  'octubre': 10,
  'noviembre': 11,
  'diciembre': 12,
};

const _kindWords = {
  'gasto': RecordKind.expense,
  'gastos': RecordKind.expense,
  'gaste': RecordKind.expense,
  'pague': RecordKind.expense,
  'egresos': RecordKind.expense,
  'ingreso': RecordKind.income,
  'ingresos': RecordKind.income,
  'gane': RecordKind.income,
  'recibi': RecordKind.income,
  'deuda': RecordKind.debt,
  'deudas': RecordKind.debt,
  'debo': RecordKind.debt,
  'compra': RecordKind.buy,
  'compras': RecordKind.buy,
};

const _stopWords = {
  'a',
  'al',
  'con',
  'cual',
  'cuales',
  'cuando',
  'cuanta',
  'cuantas',
  'cuanto',
  'cuantos',
  'dame',
  'de',
  'del',
  'donde',
  'el',
  'en',
  'es',
  'fue',
  'he',
  'la',
  'las',
  'lo',
  'los',
  'me',
  'mi',
  'mis',
  'mostrar',
  'muestrame',
  'o',
  'para',
  'por',
  'que',
  'se',
  'su',
  'sus',
  'todas',
  'todo',
  'todos',
  'un',
  'una',
  'unas',
  'unos',
  'ver',
  'y',
};

/// Un monto escrito: "50000", "50.000", "$ 50.000", "50k", "50 mil",
/// "1,5 millones", "2 palos".
const _number =
    r'\$?\s?(?<![a-z0-9])(\d+(?:[.,]\d+)*)\s?'
    r'(millones|millon|mil|palos|palo|k|m)?\b';

double? _amountOf(Match m, int group) {
  final value = parseAmount(m[group]!);
  if (value == null) return null;
  return value *
      switch (m[group + 1]) {
        'k' || 'mil' => 1e3,
        'm' || 'millon' || 'millones' || 'palo' || 'palos' => 1e6,
        _ => 1,
      };
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Convierte [input] en filtros. Entiende, sin importar tildes ni
/// mayúsculas:
///
/// - secciones: "gastos", "ingresos", "deudas", "compras", "gasté";
/// - fechas: "hoy", "ayer", "esta semana", "este mes", "mes pasado",
///   "noviembre", "octubre de 2025", "en 2025", "últimos 15 días";
/// - montos: "más de 50 mil", "menos de $20.000", "entre 10k y 50k" o un
///   monto suelto ("45.000"), que busca los cercanos;
/// - estados: "pendientes", "pagadas", "sin fecha", "sin precio",
///   "sin categoría".
///
/// Lo demás son palabras que se buscan en el nombre, la categoría y la nota.
RecordQuery parseRecordQuery(String input, {required DateTime now}) {
  var text =
      ' ${categoryKey(input.replaceAll(RegExp(r'''[¿?¡!;:"'()]|,(?=\s|$)'''), ' '))} ';
  final labels = <String>[];
  final today = _day(now);
  DateTime? from, to;

  bool take(String pattern, void Function(Match m) found) {
    var any = false;
    text = text.replaceAllMapped(RegExp(pattern), (m) {
      found(m);
      any = true;
      return ' ';
    });
    return any;
  }

  void range(DateTime start, DateTime end, String label) {
    from = from == null || start.isBefore(from!) ? start : from;
    to = to == null || end.isAfter(to!) ? end : to;
    labels.add(label);
  }

  // Fechas.
  take(r'\bhoy\b', (_) => range(today, today, 'Hoy'));
  take(r'\bayer\b', (_) {
    final day = today.subtract(const Duration(days: 1));
    range(day, day, 'Ayer');
  });
  take(r'\bultim[oa]s (\d+) dias\b', (m) {
    final days = int.parse(m[1]!);
    range(
      today.subtract(Duration(days: days - 1)),
      today,
      'Últimos $days días',
    );
  });
  take(r'\bultima semana\b', (_) {
    range(today.subtract(const Duration(days: 6)), today, 'Últimos 7 días');
  });
  final monday = today.subtract(Duration(days: today.weekday - 1));
  take(r'\b(esta|la) semana\b', (_) => range(monday, today, 'Esta semana'));
  take(r'\bsemana pasada\b', (_) {
    range(
      monday.subtract(const Duration(days: 7)),
      monday.subtract(const Duration(days: 1)),
      'Semana pasada',
    );
  });
  take(r'\b(este|el) mes\b', (_) {
    range(DateTime(now.year, now.month), today, 'Este mes');
  });
  take(r'\b(mes pasado|pasado mes)\b', (_) {
    range(
      DateTime(now.year, now.month - 1),
      DateTime(now.year, now.month, 0),
      'Mes pasado',
    );
  });
  take(r'\b(este|el) ano\b', (_) {
    range(DateTime(now.year), today, 'Este año');
  });
  take(r'\bano pasado\b', (_) {
    range(DateTime(now.year - 1), DateTime(now.year - 1, 12, 31), 'Año pasado');
  });
  final monthFormat = DateFormat('MMMM y', 'es');
  take('\\b(${_months.keys.join('|')})(?:(?: de| del)? (20\\d\\d))?\\b', (m) {
    final month = _months[m[1]]!;
    final year = m[2] != null
        ? int.parse(m[2]!)
        : month <= now.month
        ? now.year
        : now.year - 1;
    range(
      DateTime(year, month),
      DateTime(year, month + 1, 0),
      _capitalize(monthFormat.format(DateTime(year, month))),
    );
  });
  take(r'\b(?:en|del|de|ano) (20\d\d)\b', (m) {
    final year = int.parse(m[1]!);
    range(DateTime(year), DateTime(year, 12, 31), '$year');
  });

  // Montos.
  double? min, max;
  take('\\bentre $_number y $_number', (m) {
    final a = _amountOf(m, 1), b = _amountOf(m, 3);
    if (a == null || b == null) return;
    min = a < b ? a : b;
    max = a < b ? b : a;
    labels.add('Entre ${formatCop(min!)} y ${formatCop(max!)}');
  });
  take(r'(?:>=?|\bmas de|\bmayor(?:es)? (?:a|que|de)|\bsobre|\bdesde|'
      r'\bminimo|\bpor encima de|\barriba de)\s*'
      '$_number', (m) {
    min = _amountOf(m, 1);
    if (min != null) labels.add('Más de ${formatCop(min!)}');
  });
  take(r'(?:<=?|\bmenos de|\bmenor(?:es)? (?:a|que|de)|\bhasta|\bmaximo|'
      r'\bbajo|\bpor debajo de|\bdebajo de)\s*'
      '$_number', (m) {
    max = _amountOf(m, 1);
    if (max != null) labels.add('Menos de ${formatCop(max!)}');
  });
  take(_number, (m) {
    final value = _amountOf(m, 1);
    if (value == null || value == 0) return;
    min = value * .95;
    max = value * 1.05;
    labels.add('Cerca de ${formatCop(value)}');
  });

  // Estados.
  bool? done;
  final kinds = <RecordKind>{};
  var undated = false, noPrice = false, noCategory = false;
  if (take(r'\bsin fecha\b', (_) {})) {
    undated = true;
    labels.add('Sin fecha');
  }
  if (take(r'\bsin precio\b', (_) {})) {
    noPrice = true;
    labels.add('Sin precio');
  }
  if (take(r'\bsin categoria\b', (_) {})) {
    noCategory = true;
    labels.add('Sin categoría');
  }
  if (take(
    r'\b(pendientes?|por pagar|por comprar|no pagad[ao]s?|no comprad[ao]s?)\b',
    (_) {},
  )) {
    done = false;
    labels.add('Pendientes');
  } else if (take(
    r'\b(pagad[ao]s?|comprad[ao]s?|cancelad[ao]s?|listas?)\b',
    (_) {},
  )) {
    done = true;
    labels.add('Ya pagadas o compradas');
  }

  // Secciones y palabras.
  final terms = <String>[];
  for (final word in text.split(' ')) {
    if (word.isEmpty || _stopWords.contains(word)) continue;
    final kind = _kindWords[word];
    if (kind != null) {
      if (kinds.add(kind)) labels.insert(0, kind.title);
      continue;
    }
    terms.add(word);
  }

  return RecordQuery(
    kinds: kinds,
    from: from,
    to: to,
    min: min,
    max: max,
    done: done,
    undated: undated,
    noPrice: noPrice,
    noCategory: noCategory,
    terms: terms,
    labels: labels,
  );
}

/// Registros de [records] que cumplen [query]: los más parecidos primero y,
/// entre iguales, los más recientes.
List<SearchHit> searchRecords(
  Map<RecordKind, List<FinanceRecord>> records,
  RecordQuery query,
) {
  final scored = <(SearchHit, int)>[];
  for (final MapEntry(key: kind, value: list) in records.entries) {
    if (query.kinds.isNotEmpty && !query.kinds.contains(kind)) continue;
    for (final r in list) {
      final score = _score(kind, r, query);
      if (score != null) scored.add(((kind: kind, record: r), score));
    }
  }
  scored.sort((a, b) {
    final byScore = b.$2.compareTo(a.$2);
    if (byScore != 0) return byScore;
    final da = a.$1.record.date, db = b.$1.record.date;
    if (da == null || db == null) return da == null ? (db == null ? 0 : 1) : -1;
    return db.compareTo(da);
  });
  return [for (final (hit, _) in scored) hit];
}

/// Qué tanto se parece [r] a la búsqueda, o `null` si no la cumple.
int? _score(RecordKind kind, FinanceRecord r, RecordQuery q) {
  final date = r.date;
  if (q.undated && date != null) return null;
  if (q.from != null || q.to != null) {
    if (date == null) return null;
    final day = _day(date);
    if (q.from != null && day.isBefore(q.from!)) return null;
    if (q.to != null && day.isAfter(q.to!)) return null;
  }
  if (q.min != null || q.max != null) {
    if (r.pricePending) return null;
    if (q.min != null && r.amount < q.min!) return null;
    if (q.max != null && r.amount > q.max!) return null;
  }
  if (q.noPrice && !r.pricePending) return null;
  if (q.noCategory && r.category != null) return null;
  if (q.done != null && (!kind.canMarkDone || r.done != q.done)) return null;

  var total = 0;
  for (final term in q.terms) {
    final score = _termScore(term, r);
    if (score == 0) return null;
    total += score;
  }
  return total;
}

int _termScore(String term, FinanceRecord r) {
  final name = categoryKey(r.name);
  final category = categoryKey(r.category ?? '');
  final note = categoryKey(r.note ?? '');
  if (name == term) return 6;
  if (name.split(' ').any((w) => w.startsWith(term))) return 4;
  if (name.contains(term) || name.replaceAll(' ', '').contains(term)) {
    return 3;
  }
  if (category.contains(term)) return 3;
  if (_fuzzy(term, name)) return 2;
  if (note.contains(term) || _fuzzy(term, category)) return 1;
  return 0;
}

/// Si alguna palabra de [field] es [term] con un error de escritura (dos en
/// palabras largas): "netflx" encuentra "Netflix".
bool _fuzzy(String term, String field) {
  final allowed = term.length >= 7
      ? 2
      : term.length >= 4
      ? 1
      : 0;
  if (allowed == 0) return false;
  for (final word in field.split(' ')) {
    if ((word.length - term.length).abs() > allowed) continue;
    if (_distance(term, word) <= allowed) return true;
  }
  return false;
}

/// Distancia de edición entre [a] y [b].
int _distance(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      current[j] = [
        previous[j] + 1,
        current[j - 1] + 1,
        previous[j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
    }
    previous = current;
  }
  return previous[b.length];
}
