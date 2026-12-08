import 'dart:convert';
import 'dart:io';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'repository.dart';

const _maxChatLength = 500;
const _pingInterval = Duration(seconds: 30);

class _Client {
  final WebSocketChannel ch;
  final UserModel user;
  final Set<String> rooms = {};
  bool closed = false;
  _Client(this.ch, this.user);
  void send(Map<String, dynamic> m) => ch.sink.add(jsonEncode(m));
}

/// Mensajes del cliente:
///  {type:'join', zoneId}
///  {type:'location', zoneId, lat, lng}   (solo conductores)
///  {type:'chat', zoneId, text}
class WsHub {
  final Repository repo;
  WsHub(this.repo);

  final _rooms = <String, Set<_Client>>{};
  final _byUser = <String, Set<_Client>>{};

  Handler connect(UserModel user) => webSocketHandler((WebSocketChannel ch, _) {
        final c = _Client(ch, user);
        _byUser.putIfAbsent(user.id, () => {}).add(c);
        if (user.zoneId != null) _join(c, 'zone:${user.zoneId}');

        ch.stream.listen(
          (raw) => _onMessage(c, raw),
          onDone: () => _drop(c),
          onError: (_) => _drop(c),
        );
      }, pingInterval: _pingInterval);

  void _remove(Map<String, Set<_Client>> index, String key, _Client c) {
    final set = index[key];
    set?.remove(c);
    if (set != null && set.isEmpty) index.remove(key);
  }

  void _join(_Client c, String room) {
    if (c.closed) return;
    c.rooms.add(room);
    _rooms.putIfAbsent(room, () => {}).add(c);
  }

  /// Al cambiar de zona (o quedarse sin ella), saca al usuario de las salas anteriores.
  void moveUser(String userId, String? zoneId) {
    for (final c in _byUser[userId] ?? <_Client>{}) {
      for (final r in c.rooms) {
        _remove(_rooms, r, c);
      }
      c.rooms.clear();
      if (zoneId != null) _join(c, 'zone:$zoneId');
    }
  }

  void _drop(_Client c) {
    c.closed = true;
    for (final r in c.rooms) {
      _remove(_rooms, r, c);
    }
    _remove(_byUser, c.user.id, c);
  }

  Future<void> _onMessage(_Client c, dynamic raw) async {
    final Map<String, dynamic> m;
    final String? zoneId;
    try {
      m = jsonDecode(raw as String) as Map<String, dynamic>;
      zoneId = m['zoneId'] as String?;
    } catch (_) {
      return; // mensaje mal formado: se ignora
    }
    try {
      final room = 'zone:$zoneId';
      switch (m['type']) {
        case 'join':
          // c.user es una foto del momento de conectar: se consulta la zona actual.
          final current = await repo.userById(c.user.id);
          if (zoneId != null && current?.zoneId == zoneId) _join(c, room);
          break;
        case 'location':
          if (c.user.role != 'driver' || !c.rooms.contains(room)) return;
          final lat = m['lat'], lng = m['lng'];
          if (lat is! num || lng is! num || lat.abs() > 90 || lng.abs() > 180) return;
          broadcast(room, {
            'type': 'location',
            'zoneId': zoneId,
            'driverId': c.user.id,
            'lat': lat,
            'lng': lng,
          });
          break;
        case 'chat':
          final text = '${m['text'] ?? ''}'.trim();
          if (text.isEmpty || text.length > _maxChatLength || zoneId == null || !c.rooms.contains(room)) return;
          final msg = ChatMessage(
            zoneId: zoneId,
            senderId: c.user.id,
            senderName: c.user.name,
            text: text,
            at: DateTime.now().toUtc(),
          );
          await repo.addMessage(msg);
          broadcast(room, {'type': 'chat', ...msg.toJson()});
          break;
      }
    } catch (e, st) {
      stderr.writeln('ERROR ws ${m['type']}: $e\n$st');
    }
  }

  void broadcast(String room, Map<String, dynamic> data) {
    for (final c in _rooms[room] ?? <_Client>{}) {
      c.send(data);
    }
  }

  void notifyUser(String userId, Map<String, dynamic> data) {
    for (final c in _byUser[userId] ?? <_Client>{}) {
      c.send(data);
    }
  }
}
