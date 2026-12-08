import 'dart:async';
import 'dart:io';

import 'package:ecoruta_app/realtime.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tras reconectar (cambio de zona) se siguen enviando mensajes', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final connections = StreamController<void>.broadcast();
    final received = <Object?>[];
    var closed = 0;
    server.listen((r) async {
      final ws = await WebSocketTransformer.upgrade(r);
      ws.listen(received.add, onDone: () => closed++);
      connections.add(null);
    });

    // Api.host es fijo: se redirige la conexión al servidor local.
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
      Realtime.close();
    }, socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) {
      return Zone.root.run(() => Socket.startConnect(server.address, server.port));
    });
  });
}
