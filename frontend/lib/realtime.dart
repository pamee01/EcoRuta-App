import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'api.dart';

/// Conexión WebSocket única, compartida por mapa, chat y notificaciones.
class Realtime {
  static WebSocketChannel? _ch;
  static final _ctrl = StreamController<Map<String, dynamic>>.broadcast();
  static Stream<Map<String, dynamic>> get events => _ctrl.stream;

  static void connect() {
    if (_ch != null) return;
    _ch = Api.connectWs();
    _ch!.stream.listen(
      (raw) => _ctrl.add(jsonDecode(raw as String) as Map<String, dynamic>),
      onDone: () => _ch = null,
      onError: (_) => _ch = null,
    );
  }

  static void send(Map<String, dynamic> m) => _ch?.sink.add(jsonEncode(m));

  static void close() {
    _ch?.sink.close();
    _ch = null;
  }
}
