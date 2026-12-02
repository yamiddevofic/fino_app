import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Un mensaje de la conversación con Fip.
class FipMessage {
  FipMessage({required this.fromUser, required this.text, DateTime? at})
    : at = at ?? DateTime.now();

  final bool fromUser;
  final String text;
  final DateTime at;
}

/// Respuesta de Fip y mensajes que quedan hoy.
class FipReply {
  const FipReply(this.text, {this.remaining});

  final String text;
  final int? remaining;
}

class FipException implements Exception {
  const FipException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Quien responde por Fip; las pruebas usan uno falso.
abstract class FipBackend {
  bool get signedIn;

  /// Responde al último mensaje de [history] con el resumen [context] de
  /// las estadísticas. Lanza [FipException] con un mensaje para el usuario.
  Future<FipReply> send(List<FipMessage> history, Map<String, Object?> context);
}

/// Fip en Supabase: la función `fip-chat` guarda la clave de OpenRouter y
/// el cupo diario de mensajes.
class FipService implements FipBackend {
  const FipService(this.client);

  final SupabaseClient client;

  /// Mensajes de la conversación que se envían; igual que MAX_HISTORY en la
  /// función.
  static const maxHistory = 20;

  @override
  bool get signedIn => client.auth.currentUser != null;

  @override
  Future<FipReply> send(
    List<FipMessage> history,
    Map<String, Object?> context,
  ) async {
    final recent = history.length > maxHistory
        ? history.sublist(history.length - maxHistory)
        : history;
    try {
      final response = await client.functions.invoke(
        'fip-chat',
        body: {
          'messages': [
            for (final m in recent)
              {'role': m.fromUser ? 'user' : 'assistant', 'content': m.text},
          ],
          'context': context,
        },
      );
      final data = response.data as Map<String, dynamic>;
      return FipReply(
        data['reply'] as String,
        remaining: data['remaining'] as int?,
      );
    } on FunctionException catch (e) {
      final details = e.details;
      throw FipException(
        details is Map && details['error'] is String
            ? details['error'] as String
            : 'Fip no pudo responder. Intenta de nuevo.',
      );
    } on Exception {
      throw const FipException('No hay conexión. Intenta de nuevo.');
    }
  }
}

/// La conversación con Fip. Vive mientras la app está abierta; no se guarda
/// en el dispositivo ni en el servidor.
class FipChat extends ChangeNotifier {
  FipChat(this.backend);

  final FipBackend backend;

  /// Largo máximo de un mensaje; igual que MAX_USER_CHARS en la función.
  static const maxLength = 1000;

  final _messages = <FipMessage>[];
  bool _sending = false;
  String? _error;
  int? _remaining;
  bool _disposed = false;

  List<FipMessage> get messages => List.unmodifiable(_messages);
  bool get sending => _sending;

  /// Error del último envío; se puede reintentar.
  String? get error => _error;

  /// Mensajes que quedan hoy, si el servidor ya lo dijo.
  int? get remaining => _remaining;
  bool get signedIn => backend.signedIn;

  /// Envía [text] con el resumen que da [context] al momento de enviar.
  Future<void> send(
    String text,
    Map<String, Object?> Function() context,
  ) async {
    final clean = text.trim();
    if (clean.isEmpty || _sending) return;
    _messages.add(
      FipMessage(
        fromUser: true,
        text: clean.length > maxLength ? clean.substring(0, maxLength) : clean,
      ),
    );
    await _ask(context);
  }

  /// Vuelve a pedir la respuesta al último mensaje tras un error.
  Future<void> retry(Map<String, Object?> Function() context) async {
    if (_sending || _error == null || _messages.isEmpty) return;
    if (!_messages.last.fromUser) return;
    await _ask(context);
  }

  /// Empieza una conversación nueva.
  void reset() {
    if (_sending) return;
    _messages.clear();
    _error = null;
    _notify();
  }

  Future<void> _ask(Map<String, Object?> Function() context) async {
    _sending = true;
    _error = null;
    _notify();
    try {
      final reply = await backend.send(List.of(_messages), context());
      _messages.add(FipMessage(fromUser: false, text: reply.text));
      _remaining = reply.remaining ?? _remaining;
    } on FipException catch (e) {
      _error = e.message;
    } finally {
      _sending = false;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
