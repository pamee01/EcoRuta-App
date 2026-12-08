import 'dart:convert';
import 'dart:io';
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;

/// Envía notificaciones con la API HTTP v1 de Firebase Cloud Messaging.
/// Se autentica con una cuenta de servicio (OAuth2); el token se renueva solo.
class FcmService {
  static const _batchSize = 20;
  static const _timeout = Duration(seconds: 10);

  final String projectId;
  final http.Client _client;
  FcmService(this.projectId, this._client);

  /// [path] es la ruta del JSON de la cuenta de servicio. Sin ella, devuelve
  /// null y el servidor funciona sin push.
  static Future<FcmService?> fromFile(String? path) async {
    if (path == null) {
      print('FCM desactivado (define FCM_SERVICE_ACCOUNT con la ruta del JSON).');
      return null;
    }
    final json = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    final client = await clientViaServiceAccount(
      ServiceAccountCredentials.fromJson(json),
      ['https://www.googleapis.com/auth/firebase.messaging'],
    );
    print('FCM activo para el proyecto ${json['project_id']}');
    return FcmService('${json['project_id']}', client);
  }

  /// Envía a todos los tokens, aunque alguno falle. Devuelve los que FCM marcó
  /// como ya no válidos y cuántos envíos fallaron por otra causa.
  Future<({List<String> invalid, int failed})> send(
    List<String> tokens,
    String title,
    String body, {
    Map<String, String> data = const {},
  }) async {
    final invalid = <String>[];
    var failed = 0;

    Future<void> sendOne(String token) async {
      try {
        final res = await _client
            .post(
              Uri.parse('https://fcm.googleapis.com/v1/projects/$projectId/messages:send'),
              headers: {'content-type': 'application/json'},
              body: jsonEncode({
                'message': {
                  'token': token,
                  'notification': {'title': title, 'body': body},
                  'data': data,
                  'android': {'priority': 'HIGH'},
                }
              }),
            )
            .timeout(_timeout);
        if (res.statusCode == 404 || res.body.contains('UNREGISTERED')) {
          invalid.add(token);
        } else if (res.statusCode >= 400) {
          failed++;
          stderr.writeln('FCM ${res.statusCode}: ${res.body}');
        }
      } catch (e) {
        failed++;
        stderr.writeln('Error enviando push: $e');
      }
    }

    for (var i = 0; i < tokens.length; i += _batchSize) {
      await Future.wait(tokens.skip(i).take(_batchSize).map(sendOne));
    }
    return (invalid: invalid, failed: failed);
  }

  void close() => _client.close();
}
