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
    await _push(await repo.tokensForUser(userId), title, body, type);
  }

  Future<void> notifyZoneCitizens(String zoneId, String title, String body,
      {String type = 'route_started'}) async {
    await _push(await repo.tokensForZoneCitizens(zoneId), title, body, type);
  }

  Future<void> _push(List<String> tokens, String title, String body, String type) async {
    final f = fcm;
    if (f == null || tokens.isEmpty) return;
    try {
      final invalid = await f.send(tokens, title, body, data: {'type': type});
      for (final t in invalid) {
        await repo.removeDeviceToken(t);
      }
    } catch (e) {
      stderr.writeln('Error enviando push: $e');
    }
  }
}
