import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:dbcrypt/dbcrypt.dart';
import 'package:ecoruta_server/src/api.dart';
import 'package:ecoruta_server/src/jce_service.dart';
import 'package:ecoruta_server/src/notifier.dart';
import 'package:ecoruta_server/src/repository.dart';
import 'package:ecoruta_server/src/ws_hub.dart';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:test/test.dart';

const secret = 'secreto-de-prueba';

/// Repositorio en memoria: cubre las reglas de la API, no el SQL.
class FakeRepo implements Repository {
  final users = <String, UserModel>{};
  final passwords = <String, String>{};
  final reports = <String, ReportModel>{};
  final saved = <ChatMessage>[];

  @override
  Future<UserModel?> userById(String id) async => users[id];
  @override
  Future<UserModel?> userByEmail(String email) async {
    for (final u in users.values) {
      if (u.email == email) return u;
    }
    return null;
  }
  @override
  Future<String?> passwordHash(String userId) async => passwords[userId];
  @override
  Future<ReportModel?> reportById(String id) async => reports[id];
  @override
  Future<bool> zoneExists(String id) async => true;
  @override
  Future<void> addMessage(ChatMessage m) async => saved.add(m);
  @override
  Future<UserModel> updateProfile(String id, {String? name, String? zoneId}) async {
    final old = users[id]!;
    return users[id] = UserModel.fromJson({...old.toJson(), if (zoneId != null) 'zoneId': zoneId});
  }

  @override
  Future<({ReportModel? report, bool changed, bool awarded})> setReportStatus(
      String id, String status, {required int points}) async {
    reports[id]!.status = status;
    return (report: reports[id], changed: true, awarded: false);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

UserModel user(String id, String role, String? zone) => UserModel(
    id: id, cedula: id, name: id, email: '$id@example.com', role: role, zoneId: zone);

void main() {
  late FakeRepo repo;
  late WsHub hub;
  late Handler api;

  setUp(() {
    repo = FakeRepo();
    hub = WsHub(repo);
    api = Api(repo, MockJceService(), secret, hub, Notifier(repo, hub, null)).handler;
    repo.users['d1'] = user('d1', 'driver', 'z1');
    repo.users['c1'] = user('c1', 'citizen', 'z1');
    repo.users['c2'] = user('c2', 'citizen', 'z2');
    repo.passwords['c1'] = DBCrypt().hashpw('correcta123', DBCrypt().gensalt());
    for (final z in ['z1', 'z2']) {
      repo.reports[z] = ReportModel(
          id: z, userId: 'c1', zoneId: z, description: 'x', lat: 1, lng: 1, createdAt: DateTime(2026));
    }
  });

  Future<Response> call(String method, String path, String as, Object body) async =>
      api(Request(method, Uri.parse('http://localhost/$path'),
          headers: {'authorization': 'Bearer ${JWT({'sub': as}).sign(SecretKey(secret))}'},
          body: body is String ? body : jsonEncode(body)));

  test('el conductor solo cambia reportes de su zona', () async {
    expect((await call('PATCH', 'reports/z2/status', 'd1', {'status': 'collected'})).statusCode, 403);
    expect(repo.reports['z2']!.status, 'pending');
    expect((await call('PATCH', 'reports/z1/status', 'd1', {'status': 'collected'})).statusCode, 200);
    expect((await call('PATCH', 'reports/nada/status', 'd1', {'status': 'collected'})).statusCode, 404);
  });

  test('rechaza cuerpos demasiado grandes', () async {
    final r = await call('POST', 'reports', 'c1', 'x' * (9 * 1024 * 1024));
    expect(r.statusCode, 413);
  });

  test('bloquea el login tras varios intentos fallidos', () async {
    final creds = {'email': 'c1@example.com', 'password': 'mala'};
    for (var i = 0; i < 5; i++) {
      expect((await call('POST', 'auth/login', 'c1', creds)).statusCode, 401);
    }
    expect((await call('POST', 'auth/login', 'c1', creds)).statusCode, 429);
    expect(
        (await call('POST', 'auth/login', 'c1', {'email': 'c1@example.com', 'password': 'correcta123'}))
            .statusCode,
        429);
  });

  group('websocket', () {
    late HttpServer server;
    setUp(() async {
      server = await io.serve(
          (r) => hub.connect(repo.users[r.url.queryParameters['u']]!)(r), 'localhost', 0);
    });
    tearDown(() => server.close(force: true));

    Future<(WebSocket, List<Map<String, dynamic>>)> open(String u) async {
      final ws = await WebSocket.connect('ws://localhost:${server.port}/?u=$u');
      final got = <Map<String, dynamic>>[];
      ws.listen((m) => got.add(jsonDecode(m as String) as Map<String, dynamic>));
      addTearDown(ws.close);
      return (ws, got);
    }

    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 150));
    String msg(Map<String, dynamic> m) => jsonEncode(m);

    test('no se puede entrar al chat de otra zona', () async {
      final (_, c1) = await open('c1');
      final (ws2, c2) = await open('c2');
      ws2.add(msg({'type': 'join', 'zoneId': 'z1'}));
      await settle();
      ws2.add(msg({'type': 'chat', 'zoneId': 'z1', 'text': 'intruso'}));
      hub.broadcast('zone:z1', {'type': 'prueba'});
      await settle();
      expect(repo.saved, isEmpty);
      expect(c1.map((m) => m['type']), ['prueba']);
      expect(c2, isEmpty);
    });

    test('al cambiar de zona se sale de la sala anterior', () async {
      final (_, c1) = await open('c1');
      await settle();
      await call('PUT', 'me', 'c1', {'zoneId': 'z2'});
      hub.broadcast('zone:z1', {'type': 'vieja'});
      hub.broadcast('zone:z2', {'type': 'nueva'});
      await settle();
      expect(c1.map((m) => m['type']), ['nueva']);
    });

    test('ignora ubicaciones inválidas', () async {
      final (ws, got) = await open('d1');
      ws.add(msg({'type': 'location', 'zoneId': 'z1', 'lat': null, 'lng': 1}));
      ws.add(msg({'type': 'location', 'zoneId': 'z1', 'lat': 18.4, 'lng': -69.3}));
      await settle();
      expect(got.single['lat'], 18.4);
    });
  });
}
