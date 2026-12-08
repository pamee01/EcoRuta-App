import 'dart:async';
import 'dart:convert';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'config.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, [this.statusCode]);
  @override
  String toString() => message;
}

class Api {
  static const _timeout = Duration(seconds: 30);

  static String? token;
  static UserModel? user;

  /// Emite cada vez que `user` cambia (login, editar perfil, elegir zona, etc.)
  /// para que pantallas ya construidas (p. ej. dentro de un IndexedStack) puedan
  /// refrescarse aunque su widget padre no las reconstruya.
  static final _userChanged = StreamController<void>.broadcast();
  static Stream<void> get userChanged => _userChanged.stream;

  /// Emite cada vez que se crea un reporte nuevo, para que el historial
  /// se refresque sin depender de que el usuario pulse "actualizar".
  static final _reportsChanged = StreamController<void>.broadcast();
  static Stream<void> get reportsChanged => _reportsChanged.stream;

  /// Restaura la sesión guardada. Solo la descarta si el servidor la rechaza;
  /// si no hay conexión, lanza ApiException para poder reintentar.
  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    token = p.getString('token');
    if (token != null) {
      try {
        user = UserModel.fromJson(await _req('GET', '/me'));
      } on ApiException catch (e) {
        if (e.statusCode != 401) rethrow;
        await logout();
      }
    }
  }

  static Future<void> logout() async {
    token = null;
    user = null;
    (await SharedPreferences.getInstance()).remove('token');
  }

  static Future<dynamic> _req(String method, String path, [Object? body]) async {
    final uri = Uri.parse('$apiBaseUrl/api$path');
    final headers = {
      'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    };
    final enc = body == null ? null : jsonEncode(body);
    final http.Response res;
    try {
      res = await switch (method) {
        'GET' => http.get(uri, headers: headers),
        'POST' => http.post(uri, headers: headers, body: enc),
        'PUT' => http.put(uri, headers: headers, body: enc),
        'PATCH' => http.patch(uri, headers: headers, body: enc),
        _ => throw ArgumentError(method),
      }
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('El servidor tardó demasiado en responder');
    } on http.ClientException {
      throw ApiException('No se pudo conectar con el servidor');
    }
    Object? data;
    try {
      data = jsonDecode(res.body);
    } on FormatException {
      throw ApiException('Respuesta inesperada del servidor (${res.statusCode})', res.statusCode);
    }
    if (res.statusCode >= 400) {
      throw ApiException(
          data is Map ? '${data['error']}' : 'Error ${res.statusCode}', res.statusCode);
    }
    return data;
  }

  static Future<void> _saveSession(Map<String, dynamic> d) async {
    token = d['token'];
    user = UserModel.fromJson(d['user']);
    (await SharedPreferences.getInstance()).setString('token', token!);
    _userChanged.add(null);
  }

  static Future<void> login(String email, String password) async =>
      _saveSession(await _req('POST', '/auth/login', {'email': email, 'password': password}));

  static Future<void> register(Map<String, dynamic> body) async =>
      _saveSession(await _req('POST', '/auth/register', body));

  static Future<void> refreshMe() async {
    user = UserModel.fromJson(await _req('GET', '/me'));
    _userChanged.add(null);
  }

  static Future<void> updateMe(Map<String, dynamic> body) async {
    user = UserModel.fromJson(await _req('PUT', '/me', body));
    _userChanged.add(null);
  }

  /// Un administrador cambió la zona del conductor (aviso por WebSocket).
  static void applyZone(String? zoneId) {
    if (user == null) return;
    user!.zoneId = zoneId;
    _userChanged.add(null);
  }

  static Future<List<UserModel>> drivers() async =>
      (await _req('GET', '/admin/drivers') as List).map((e) => UserModel.fromJson(e)).toList();

  static Future<UserModel> setDriverZone(String id, String? zoneId) async =>
      UserModel.fromJson(await _req('PUT', '/admin/drivers/$id/zone', {'zoneId': zoneId}));

  static Future<List<ZoneModel>> zones() async =>
      (await _req('GET', '/zones') as List).map((e) => ZoneModel.fromJson(e)).toList();

  static Future<List<ReportModel>> myReports() async =>
      (await _req('GET', '/reports') as List).map((e) => ReportModel.fromJson(e)).toList();

  static Future<List<ReportModel>> mapReports({String? zoneId}) async {
    final q = zoneId == null ? '' : '?zoneId=$zoneId';
    return (await _req('GET', '/reports/map$q') as List)
        .map((e) => ReportModel.fromJson(e))
        .toList();
  }

  static Future<void> createReport({
    required String description,
    required double lat,
    required double lng,
    String? photoBase64,
  }) async {
    await _req('POST', '/reports', {
      'description': description,
      'lat': lat,
      'lng': lng,
      'photoBase64': photoBase64,
    });
    _reportsChanged.add(null);
  }

  static Future<void> setStatus(String id, String status) =>
      _req('PATCH', '/reports/$id/status', {'status': status});

  static Future<List<Reward>> rewards() async =>
      (await _req('GET', '/rewards') as List).map((e) => Reward.fromJson(e)).toList();

  static Future<void> redeem(String id) async {
    user = UserModel.fromJson(await _req('POST', '/rewards/$id/redeem'));
    _userChanged.add(null);
  }

  static Future<List<ChatMessage>> chatHistory(String zoneId) async =>
      (await _req('GET', '/chat/$zoneId') as List).map((e) => ChatMessage.fromJson(e)).toList();

  static Future<void> registerDevice(String token, String platform) async {
    await _req('POST', '/devices', {'token': token, 'platform': platform});
  }

  static Future<void> unregisterDevice(String token) async {
    await _req('POST', '/devices/unregister', {'token': token});
  }

  /// Conductor: avisa a los ciudadanos de su zona que salió la ruta.
  static Future<void> startRoute() async {
    await _req('POST', '/routes/start');
  }

  static String photoUrl(String path) => '$apiBaseUrl$path';

  static WebSocketChannel connectWs() {
    final uri = Uri.parse('$apiBaseUrl/ws');
    return WebSocketChannel.connect(uri.replace(
      scheme: uri.scheme == 'https' ? 'wss' : 'ws',
      queryParameters: {'token': token ?? ''},
    ));
  }
}
