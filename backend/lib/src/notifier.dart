import 'dart:io';
import 'fcm_service.dart';
import 'repository.dart';
import 'ws_hub.dart';

/// Une los dos canales: WebSocket (app abierta) y FCM (segundo plano o cerrada).
class Notifier {
  final Repository repo;
  final WsHub hub;
  final FcmService? fcm;
  Notifier(this.repo, this.hub, this.fcm);

  Future<void> notifyUser(String userId, String title, String body,
      {String type = 'notification'}) async {
    hub.notifyUser(userId, {'type': 'notification', 'title': title, 'body': body});
    await _push(() => repo.tokensForUser(userId), title, body, type);
  }

  /// Devuelve false si no se pudo avisar a nadie y conviene reintentar.
  Future<bool> notifyZoneCitizens(String zoneId, String title, String body,
          {String type = 'route_started'}) =>
      _push(() => repo.tokensForZoneCitizens(zoneId), title, body, type);

  Future<bool> _push(Future<List<String>> Function() findTokens, String title, String body,
      String type) async {
    final f = fcm;
    if (f == null) return true;
    var sent = false;
    try {
      final tokens = await findTokens();
      if (tokens.isEmpty) return true;
      final res = await f.send(tokens, title, body, data: {'type': type});
      sent = res.failed < tokens.length;
      for (final t in res.invalid) {
        await repo.removeDeviceToken(t);
      }
    } catch (e) {
      stderr.writeln('Error enviando push: $e');
    }
    return sent;
  }
}
