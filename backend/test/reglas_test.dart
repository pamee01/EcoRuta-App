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
  int? lastPoints;
  bool down = false;
  bool failInsert = false;

  @override
  Future<UserModel?> userById(String id) async =>
      down ? throw const SocketException('base de datos caída') : users[id];
  @override
  Future<UserModel?> userByCedula(String cedula) async => null;
  @override
  Future<UserModel> createUser(UserModel u, String passwordHash) async {
    passwords[u.id] = passwordHash;
    return users[u.id] = u;
  }

  @override
  Future<ReportModel> createReport(ReportModel r) async =>
      failInsert ? throw TypeError() : reports[r.id] = r;
  @override
  Future<List<ZoneModel>> zones() async => [];
  @override
  Future<List<ReportModel>> pendingReports({String? zoneId}) async =>
      reports.values.where((r) => zoneId == null || r.zoneId == zoneId).toList();
  @override
  Future<List<UserModel>> drivers() async =>
      users.values.where((u) => u.role == 'driver').toList();
  @override
  Future<UserModel?> setDriverZone(String id, String? zoneId) async {
    if (users[id]?.role != 'driver') return null;
    return users[id] = user(id, 'driver', zoneId);
  }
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
    lastPoints = points;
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
  late Directory uploads;

  Handler build({String? driverCode}) => Api(
          repo, MockJceService(), secret, hub, Notifier(repo, hub, null),
          uploads: uploads, driverSignupCode: driverCode)
      .handler;

  setUp(() {
    repo = FakeRepo();
    hub = WsHub(repo);
    uploads = Directory.systemTemp.createTempSync('ecoruta_test');
    addTearDown(() => uploads.deleteSync(recursive: true));
    api = build();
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

  test('el login acepta espacios y mayúsculas en el correo', () async {
    final r = await call(
        'POST', 'auth/login', 'c1', {'email': ' C1@Example.com ', 'password': 'correcta123'});
    expect(r.statusCode, 200);
  });

  test('los intentos simultáneos no se saltan el límite', () async {
    final rs = await Future.wait([
      for (var i = 0; i < 8; i++)
        call('POST', 'auth/login', 'c1', {'email': 'nadie@example.com', 'password': 'mala'})
    ]);
    expect(rs.where((r) => r.statusCode == 401), hasLength(5));
    expect(rs.where((r) => r.statusCode == 429), hasLength(3));
  });

  group('registro', () {
    Map<String, dynamic> form(String role, [String? code]) => {
          'cedula': '00000000000',
          'name': 'Ana',
          'email': 'ana@example.com',
          'password': 'secreta1',
          'role': role,
          if (code != null) 'driverCode': code,
        };
    Future<Response> register(Map<String, dynamic> f) => call('POST', 'auth/register', 'x', f);

    test('el conductor necesita el código correcto', () async {
      api = build(driverCode: 'camion');
      final before = repo.users.length;
      expect((await register(form('driver'))).statusCode, 403);
      final wrong = await register(form('driver', 'otro'));
      expect(wrong.statusCode, 403);
      expect(jsonDecode(await wrong.readAsString()), {'error': 'Código de conductor inválido'});
      expect(repo.users, hasLength(before));
      final ok = await register(form('driver', 'camion'));
      expect(ok.statusCode, 201);
      expect((jsonDecode(await ok.readAsString()) as Map)['user']['role'], 'driver');
    });

    test('sin código configurado no se admiten conductores', () async {
      expect((await register(form('driver'))).statusCode, 403);
      expect((await register(form('driver', ''))).statusCode, 403);
    });

    test('el ciudadano no necesita código', () async {
      expect((await register(form('citizen'))).statusCode, 201);
    });

    test('limita los intentos de adivinar el código', () async {
      api = build(driverCode: 'camion');
      for (var i = 0; i < 5; i++) {
        expect((await register(form('driver', '$i'))).statusCode, 403);
      }
      expect((await register(form('driver', 'camion'))).statusCode, 429);
    });

    test('rechaza textos demasiado largos', () async {
      expect((await register({...form('citizen'), 'name': 'a' * 101})).statusCode, 400);
      expect((await register({...form('citizen'), 'password': 'ñ' * 37})).statusCode, 400);
    });
  });

  group('crear reporte', () {
    Future<Response> create(Map<String, dynamic> extra, {String as = 'c1'}) =>
        call('POST', 'reports', as, {'description': 'bolsa', 'lat': 1, 'lng': 1, ...extra});
    final jpeg = base64Encode([0xFF, 0xD8, 0xFF, 0xE0, 0]);

    test('exige tener zona', () async {
      repo.users['c3'] = user('c3', 'citizen', null);
      expect((await create({}, as: 'c3')).statusCode, 400);
    });

    test('valida tipos, longitud y foto', () async {
      expect((await create({'lat': 'x'})).statusCode, 400);
      expect((await create({'description': 'a' * 1001})).statusCode, 400);
      expect((await create({'photoBase64': '%%%'})).statusCode, 400);
      expect((await create({'photoBase64': base64Encode(utf8.encode('<html></html>'))})).statusCode, 400);
      expect(uploads.listSync(), isEmpty);
      expect((await create({'photoBase64': jpeg})).statusCode, 201);
      expect(uploads.listSync(), hasLength(1));
    });

    test('si falla el guardado responde 500 y no deja la foto', () async {
      repo.failInsert = true;
      expect((await create({'photoBase64': jpeg})).statusCode, 500);
      expect(uploads.listSync(), isEmpty);
    });
  });

  group('zonas y administración', () {
    setUp(() => repo.users['a1'] = user('a1', 'admin', null));

    Future<List<dynamic>> mapZones(String as, [String query = '']) async {
      final r = await call('GET', 'reports/map$query', as, '');
      return [for (final e in jsonDecode(await r.readAsString()) as List) e['zoneId']];
    }

    test('el mapa solo muestra la zona propia', () async {
      repo.users['c3'] = user('c3', 'citizen', null);
      expect(await mapZones('c1'), ['z1']);
      expect(await mapZones('c1', '?zoneId=z2'), ['z1']);
      expect(await mapZones('c3', '?zoneId=z2'), isEmpty);
      expect(await mapZones('a1'), ['z1', 'z2']);
      expect(await mapZones('a1', '?zoneId=z2'), ['z2']);
    });

    test('el conductor no cambia su zona, pero sí su nombre', () async {
      expect((await call('PUT', 'me', 'd1', {'zoneId': 'z2'})).statusCode, 403);
      expect(repo.users['d1']!.zoneId, 'z1');
      expect((await call('PUT', 'me', 'd1', {'name': 'Luis'})).statusCode, 200);
    });

    test('solo el administrador ve conductores y les asigna zona', () async {
      for (final u in ['c1', 'd1']) {
        expect((await call('GET', 'admin/drivers', u, '')).statusCode, 403);
        expect((await call('PUT', 'admin/drivers/d1/zone', u, {'zoneId': 'z2'})).statusCode, 403);
      }
      expect((await call('GET', 'admin/drivers', 'a1', '')).statusCode, 200);
      expect((await call('PUT', 'admin/drivers/d1/zone', 'a1', {'zoneId': 'z2'})).statusCode, 200);
      expect(repo.users['d1']!.zoneId, 'z2');
      expect((await call('PUT', 'admin/drivers/d1/zone', 'a1', {})).statusCode, 400);
      expect((await call('PUT', 'admin/drivers/d1/zone', 'a1', {'zoneId': null})).statusCode, 200);
      expect(repo.users['d1']!.zoneId, isNull);
      expect((await call('PUT', 'admin/drivers/c1/zone', 'a1', {'zoneId': 'z2'})).statusCode, 404);
    });

    test('nadie se registra como administrador', () async {
      final r = await call('POST', 'auth/register', 'x', {
        'cedula': '00000000000', 'name': 'Ana', 'email': 'ana@example.com',
        'password': 'secreta1', 'role': 'admin',
      });
      expect((jsonDecode(await r.readAsString()) as Map)['user']['role'], 'citizen');
    });

    test('el conductor no gana puntos con sus propios reportes', () async {
      repo.reports['propio'] = ReportModel(
          id: 'propio', userId: 'd1', zoneId: 'z1', description: 'x', lat: 1, lng: 1, createdAt: DateTime(2026));
      await call('PATCH', 'reports/propio/status', 'd1', {'status': 'collected'});
      expect(repo.lastPoints, 0);
      await call('PATCH', 'reports/z1/status', 'd1', {'status': 'collected'});
      expect(repo.lastPoints, 10);
    });
  });

  test('una caída de la base de datos no se responde como token inválido', () async {
    repo.down = true;
    expect((await call('GET', 'zones', 'c1', '')).statusCode, 500);
  });

  test('token inválido y ruta desconocida responden JSON', () async {
    final bad = await api(Request('GET', Uri.parse('http://localhost/me'),
        headers: {'authorization': 'Bearer basura'}));
    expect(bad.statusCode, 401);
    final missing = await call('GET', 'nada', 'c1', '');
    expect(missing.statusCode, 404);
    expect(jsonDecode(await missing.readAsString()), contains('error'));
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

    test('al quitarle la zona, el conductor sale de la sala y recibe el aviso', () async {
      repo.users['a1'] = user('a1', 'admin', null);
      final (_, d1) = await open('d1');
      await settle();
      await call('PUT', 'admin/drivers/d1/zone', 'a1', {'zoneId': null});
      hub.broadcast('zone:z1', {'type': 'vieja'});
      await settle();
      expect(d1, [
        {'type': 'zone_changed', 'zoneId': null}
      ]);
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
