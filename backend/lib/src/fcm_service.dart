import 'dart:convert';
import 'dart:io';
import 'package:googleapis_auth/auth_io.dart';

/// Envía notificaciones con la API HTTP v1 de Firebase Cloud Messaging.
/// Se autentica con una cuenta de servicio (OAuth2); el token se renueva solo.
class FcmService {
  final String projectId;
  final AuthClient _client;
  FcmService._(this.projectId, this._client);

  /// Lee la ruta del JSON de la cuenta de servicio desde FCM_SERVICE_ACCOUNT.
  /// Si no está configurada, devuelve null y el servidor funciona sin push.
  static Future<FcmService?> fromEnv() async {
    final path = Platform.environment['FCM_SERVICE_ACCOUNT'];
    if (path == null || !File(path).existsSync()) {
      print('FCM desactivado (define FCM_SERVICE_ACCOUNT con la ruta del JSON).');
      return null;
    }
    final json = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    final client = await clientViaServiceAccount(
      ServiceAccountCredentials.fromJson(json),
      ['https://www.googleapis.com/auth/firebase.messaging'],
    );
    print('FCM activo para el proyecto ${json['project_id']}');
    return FcmService._('${json['project_id']}', client);
  }

  /// Envía a cada token y devuelve los que FCM marcó como ya no válidos.
  Future<List<String>> send(
    List<String> tokens,
    String title,
    String body, {
    Map<String, String> data = const {},
  }) async {
    final invalid = <String>[];
    final url = Uri.parse(
        'https://fcm.googleapis.com/v1/projects/$projectId/messages:send');
    for (final t in tokens) {
      final res = await _client.post(
        url,
        headers: {'content-type': 'application/json'},
        body: jsonEncode({
          'message': {
            'token': t,
            'notification': {'title': title, 'body': body},
            'data': data,
            'android': {'priority': 'HIGH'},
          }
        }),
      );
      if (res.statusCode == 404 || res.body.contains('UNREGISTERED')) {
        invalid.add(t);
      } else if (res.statusCode >= 400) {
        stderr.writeln('FCM ${res.statusCode}: ${res.body}');
      }
    }
    return invalid;
  }

  void close() => _client.close();
}
