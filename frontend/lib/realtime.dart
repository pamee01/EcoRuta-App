import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'api.dart';

/// Conexión WebSocket única, compartida por mapa, chat y notificaciones.
/// Si se cae, reintenta sola y al volver emite {'type': 'reconnected'} para que
/// las pantallas recuperen lo que se perdieron.
class Realtime {
  static WebSocketChannel? _ch;
  static bool _ready = false;
  static int _failures = 0;
  static Timer? _retry;
  static final _ctrl = StreamController<Map<String, dynamic>>.broadcast();
  static Stream<Map<String, dynamic>> get events => _ctrl.stream;

  @visibleForTesting
  static void emit(Map<String, dynamic> e) => _ctrl.add(e);

  static void connect() {
    if (_ch != null) return;
    _retry?.cancel();
    final ch = _ch = Api.connectWs();
    ch.ready.then((_) {
      if (!identical(ch, _ch)) return;
      _ready = true;
      if (_failures > 0) _ctrl.add({'type': 'reconnected'});
      _failures = 0;
    }).catchError((_) => _lost(ch));
    ch.stream.listen(
      (raw) => _ctrl.add(jsonDecode(raw as String) as Map<String, dynamic>),
      onDone: () => _lost(ch),
      onError: (_) => _lost(ch),
    );
  }

  static void _lost(WebSocketChannel ch) {
    if (!identical(ch, _ch)) return;
    _ch = null;
    _ready = false;
    _retry = Timer(Duration(seconds: min(30, 1 << min(_failures, 5))), connect);
    _failures++;
  }

  /// Devuelve false si no hay conexión y el mensaje no se envió.
  static bool send(Map<String, dynamic> m) {
    if (!_ready) return false;
    _ch!.sink.add(jsonEncode(m));
    return true;
  }

  static void close() {
    _retry?.cancel();
    final ch = _ch;
    _ch = null;
    _ready = false;
    _failures = 0;
    ch?.sink.close();
  }
}
