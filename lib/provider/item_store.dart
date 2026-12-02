import 'dart:convert';

import 'package:fino_app/provider/sync_outbox.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

/// Elementos pequeños (suscripciones, topes de gasto) guardados como JSON en
/// una caja de Hive y sincronizados con la tabla `user_items` de Supabase.
///
/// Cada cambio queda anotado en [SyncOutbox], igual que los registros.
abstract class ItemStore<T> with ChangeNotifier {
  ItemStore(this.kind, String boxName)
    : _box = Hive.box<String>(boxName),
      _outbox = SyncOutbox();

  /// Valor de la columna `kind` en Supabase.
  final String kind;
  final Box<String> _box;
  final SyncOutbox _outbox;

  Map<String, Object?> encode(T item);

  /// El elemento guardado con [id], o `null` si el JSON no es válido.
  T? decode(String id, Map<String, dynamic> json);

  /// Todos los elementos por su id. Los que no se pueden leer se omiten.
  Map<String, T> get items => {
    for (final id in _box.keys.cast<String>()) id: ?_read(id),
  };

  T? _read(String id) {
    try {
      final json = jsonDecode(_box.get(id)!) as Map<String, dynamic>;
      return decode(id, json);
    } on Object {
      return null;
    }
  }

  /// JSON guardado de [id], para subirlo.
  Map<String, Object?>? dataOf(String id) => switch (_box.get(id)) {
    final String raw => jsonDecode(raw) as Map<String, Object?>,
    _ => null,
  };

  Future<void> save(String id, T item) async {
    await _box.put(id, jsonEncode(encode(item)));
    await _outbox.itemChanged(kind, id, PendingChange.upsert);
    notifyListeners();
  }

  Future<void> remove(String id) async {
    await _box.delete(id);
    await _outbox.itemChanged(kind, id, PendingChange.delete);
    notifyListeners();
  }

  /// Sustituye todos los elementos por [data] (id y JSON). Los que no se
  /// pueden leer se omiten.
  Future<void> replaceAll(Map<String, Map<String, dynamic>> data) async {
    for (final id in _box.keys.cast<String>().toList()) {
      if (!data.containsKey(id)) await remove(id);
    }
    await addAll(data, overwrite: true);
  }

  /// Agrega los elementos de [data] cuyo id no existe (o todos, con
  /// [overwrite]) y devuelve cuántos guardó.
  Future<int> addAll(
    Map<String, Map<String, dynamic>> data, {
    bool overwrite = false,
  }) async {
    var added = 0;
    for (final MapEntry(key: id, value: json) in data.entries) {
      if (!overwrite && _box.containsKey(id)) continue;
      final item = decode(id, json);
      if (item == null) continue;
      await _box.put(id, jsonEncode(encode(item)));
      await _outbox.itemChanged(kind, id, PendingChange.upsert);
      added++;
    }
    if (added > 0) notifyListeners();
    return added;
  }

  /// Deja todo pendiente de subir; para la primera sincronización.
  Future<void> markAllPending() async {
    for (final id in _box.keys.cast<String>()) {
      await _outbox.itemChanged(kind, id, PendingChange.upsert);
    }
  }

  /// Aplica cambios bajados de Supabase sin marcarlos como pendientes:
  /// `null` borra el elemento.
  Future<void> applyRemote(Map<String, Map<String, dynamic>?> changes) async {
    if (changes.isEmpty) return;
    for (final MapEntry(key: id, value: data) in changes.entries) {
      if (data == null) {
        await _box.delete(id);
      } else {
        await _box.put(id, jsonEncode(data));
      }
    }
    notifyListeners();
  }
}
