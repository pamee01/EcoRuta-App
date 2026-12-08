import 'dart:async';
import 'dart:io';

import 'package:ecoruta_app/realtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('se puede enviar tras cambiar de zona y tras una caída', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final connections = StreamController<void>.broadcast();
    final received = <Object?>[];
    late WebSocket last;
    var closed = 0;
    server.listen((r) async {
      final ws = await WebSocketTransformer.upgrade(r);
      last = ws;
      ws.listen(received.add, onDone: () => closed++);
      connections.add(null);
    });

    // apiBaseUrl es constante: se redirige la conexión al servidor local.
    await IOOverrides.runZoned(() async {
      var connected = connections.stream.first;
      Realtime.connect();
      await connected;

      connected = connections.stream.first;
      Realtime.close();
      Realtime.connect();
      await connected;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(closed, 1);

      Realtime.send({'type': 'chat', 'text': 'hola'});
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(received, hasLength(1));

      // El servidor corta la conexión: se informa del fallo y se reconecta sola.
      final back = Realtime.events.firstWhere((e) => e['type'] == 'reconnected');
      await last.close();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(Realtime.send({'type': 'chat', 'text': 'perdido'}), isFalse);
      await back.timeout(const Duration(seconds: 5));
      expect(Realtime.send({'type': 'chat', 'text': 'de vuelta'}), isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(received, hasLength(2));
      Realtime.close();
    }, socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) {
      return Zone.root.run(() => Socket.startConnect(server.address, server.port));
    });
  });
}
