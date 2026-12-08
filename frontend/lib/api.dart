import 'dart:async';
import 'dart:convert';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

class Api {
  // 10.0.2.2 = localhost del PC visto desde el emulador de Android.
  // En un celular real, usa la IP de tu PC (ej. 192.168.1.10).
  static const host = '10.0.2.2:8080';
  static const base = 'http://$host/api';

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

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    token = p.getString('token');
    if (token != null) {
      try {
        user = UserModel.fromJson(await _req('GET', '/me'));
      } catch (_) {
        token = null;
      }
    }
  }

  static Future<void> logout() async {
    token = null;
    user = null;
    (await SharedPreferences.getInstance()).remove('token');
  }

  static Future<dynamic> _req(String method, String path, [Object? body]) async {
    final uri = Uri.parse('$base$path');
    final headers = {
      'content-type': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    };
    final enc = body == null ? null : jsonEncode(body);
    final res = switch (method) {
      'GET' => await http.get(uri, headers: headers),
      'POST' => await http.post(uri, headers: headers, body: enc),
      'PUT' => await http.put(uri, headers: headers, body: enc),
      'PATCH' => await http.patch(uri, headers: headers, body: enc),
      _ => throw ArgumentError(method),
    };
    final data = jsonDecode(res.body);
    if (res.statusCode >= 400) {
      throw ApiException(data is Map ? '${data['error']}' : 'Error ${res.statusCode}');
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

  static String photoUrl(String path) => 'http://$host$path';

  static WebSocketChannel connectWs() =>
      WebSocketChannel.connect(Uri.parse('ws://$host/ws?token=$token'));
}
