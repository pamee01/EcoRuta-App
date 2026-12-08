import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:dbcrypt/dbcrypt.dart';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'attempt_limiter.dart';
import 'cedula.dart';
import 'jce_service.dart';
import 'notifier.dart';
import 'repository.dart';
import 'ws_hub.dart';

Response jsonRes(Object? body, {int status = 200}) => Response(
      status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json'},
    );

Response err(int status, String message) => jsonRes({'error': message}, status: status);

Future<UserModel?> verifyToken(String token, String secret, Repository repo) async {
  final String id;
  try {
    id = '${JWT.verify(token, SecretKey(secret)).payload['sub']}';
  } catch (_) {
    return null;
  }
  return repo.userById(id);
}

const _maxPhotoBytes = 5 * 1024 * 1024;
const _maxBodyBytes = 8 * 1024 * 1024; // una foto de 5 MB en base64 ocupa ~6,7 MB
const _pointsPerReport = 10;
const _maxDescription = 1000;
const _maxName = 100;
const _maxEmail = 254;
const _minPassword = 6;
const _maxPasswordBytes = 72; // bcrypt ignora el resto
const _tokenLifetime = Duration(days: 7);
const _routeCooldownTime = Duration(minutes: 10);
const _attemptWindow = Duration(minutes: 15);

/// Hash de una contraseña descartada: iguala el tiempo de respuesta del login
/// cuando el correo no existe.
const _dummyHash = r'$2b$10$9fCLu8yk/S6v.jvZLhWITOF6a9PLYo/P14/d5gLYBzfMsM9YWSsiq';

class _BodyTooLarge implements Exception {}

class _BadRequest implements Exception {
  final String message;
  _BadRequest(this.message);
}

// bcrypt es síncrono y lento: en otro isolate no bloquea al resto de peticiones.
Future<String> _hashPassword(String password) =>
    Isolate.run(() => DBCrypt().hashpw(password, DBCrypt().gensalt()));
Future<bool> _checkPassword(String password, String hash) =>
    Isolate.run(() => DBCrypt().checkpw(password, hash));

/// Extensión según la cabecera del archivo, o null si no es JPEG ni PNG.
String? _imageExtension(List<int> b) {
  bool startsWith(List<int> magic) =>
      b.length > magic.length && [for (var i = 0; i < magic.length; i++) i].every((i) => b[i] == magic[i]);
  if (startsWith(const [0xFF, 0xD8, 0xFF])) return 'jpg';
  if (startsWith(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return 'png';
  return null;
}

class Api {
  final Repository repo;
  final JceService jce;
  final String secret;
  final WsHub hub;
  final Notifier notifier;
  final Directory uploads;
  final String? driverSignupCode;
  final _routeCooldown = <String, DateTime>{};
  final _loginByAccount = AttemptLimiter(5, _attemptWindow);
  final _loginByIp = AttemptLimiter(30, _attemptWindow);
  final _registerByIp = AttemptLimiter(30, _attemptWindow);
  final _driverCodeByIp = AttemptLimiter(5, _attemptWindow);
  Api(this.repo, this.jce, this.secret, this.hub, this.notifier,
      {required this.uploads, this.driverSignupCode});

  Handler get handler {
    final r = Router(notFoundHandler: (_) => err(404, 'Ruta no encontrada'))
      ..post('/auth/register', _register)
      ..post('/auth/login', _login)
      ..get('/me', _me)
      ..put('/me', _updateMe)
      ..get('/zones', _zones)
      ..get('/rewards', _rewards)
      ..post('/rewards/<id>/redeem', _redeem)
      ..post('/reports', _createReport)
      ..get('/reports', _listReports)
      ..get('/reports/map', _mapReports)
      ..patch('/reports/<id>/status', _setStatus)
      ..post('/devices', _registerDevice)
      ..post('/devices/unregister', _unregisterDevice)
      ..post('/routes/start', _startRoute)
      ..get('/chat/<zoneId>', _chatHistory)
      ..get('/admin/drivers', _drivers)
      ..put('/admin/drivers/<id>/zone', _setDriverZone);
    return const Pipeline()
        .addMiddleware(_errors())
        .addMiddleware(_auth())
        .addHandler(r.call);
  }

  Future<Response> webSocket(Request req) async {
    final UserModel? user;
    try {
      user = await verifyToken(req.url.queryParameters['token'] ?? '', secret, repo);
    } catch (e, st) {
      // Sin la URL: lleva el token.
      stderr.writeln('ERROR /ws: $e\n$st');
      return err(500, 'Error interno');
    }
    if (user == null) return err(401, 'Token inválido');
    return hub.connect(user)(req);
  }

  Middleware _errors() => (inner) => (req) async {
        try {
          return await inner(req);
        } on _BodyTooLarge {
          return err(413, 'Solicitud demasiado grande');
        } on _BadRequest catch (e) {
          return err(400, e.message);
        } catch (e, st) {
          stderr.writeln('ERROR ${req.method} ${req.url}: $e\n$st');
          return err(500, 'Error interno');
        }
      };

  Middleware _auth() => (inner) => (req) async {
        if (req.url.path.startsWith('auth/')) return inner(req);
        final h = req.headers['authorization'] ?? '';
        if (!h.startsWith('Bearer ')) return err(401, 'No autenticado');
        final user = await verifyToken(h.substring(7), secret, repo);
        if (user == null) return err(401, 'Token inválido');
        return inner(req.change(context: {'user': user}));
      };

  Response _noZone(UserModel u) => err(
      400,
      u.role == 'driver'
          ? 'Un administrador debe asignarte una zona'
          : 'Elige tu zona primero');

  UserModel _u(Request r) => r.context['user'] as UserModel;

  String _token(UserModel u) => JWT({'sub': u.id, 'role': u.role})
      .sign(SecretKey(secret), expiresIn: _tokenLifetime);

  Future<Map<String, dynamic>> _body(Request r) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in r.read()) {
      bytes.add(chunk);
      if (bytes.length > _maxBodyBytes) throw _BodyTooLarge();
    }
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes.takeBytes()));
    } on FormatException {
      throw _BadRequest('JSON inválido');
    }
    if (json is! Map<String, dynamic>) throw _BadRequest('Datos inválidos');
    return json;
  }

  String _ip(Request r) =>
      (r.context['shelf.io.connection_info'] as HttpConnectionInfo?)?.remoteAddress.address ?? '';

  Response _tooManyAttempts() => err(429, 'Demasiados intentos. Intenta de nuevo en unos minutos');

  // ---------- Auth ----------
  Future<Response> _register(Request r) async {
    final ip = _ip(r);
    if (!_registerByIp.tryAcquire(ip)) return _tooManyAttempts();
    final b = await _body(r);
    final cedula = normalizeCedula('${b['cedula'] ?? ''}');
    final name = '${b['name'] ?? ''}'.trim();
    final email = '${b['email'] ?? ''}'.trim();
    final password = '${b['password'] ?? ''}';
    final role = b['role'] == 'driver' ? 'driver' : 'citizen';

    if (name.isEmpty || !email.contains('@') || password.length < _minPassword) {
      return err(400, 'Nombre, correo válido y contraseña (mín. $_minPassword) requeridos');
    }
    if (name.length > _maxName || email.length > _maxEmail) {
      return err(400, 'Nombre o correo demasiado largo');
    }
    if (utf8.encode(password).length > _maxPasswordBytes) {
      return err(400, 'Contraseña demasiado larga (máx. $_maxPasswordBytes caracteres)');
    }
    if (role == 'driver') {
      if (!_driverCodeByIp.tryAcquire(ip)) return _tooManyAttempts();
      if (driverSignupCode == null || b['driverCode'] != driverSignupCode) {
        return err(403, 'Código de conductor inválido');
      }
      _driverCodeByIp.reset(ip);
    }
    final check = await jce.verify(cedula);
    if (!check.valid) return err(400, check.message ?? 'Cédula no verificada');
    if (await repo.userByCedula(cedula) != null) return err(409, 'Cédula ya registrada');
    if (await repo.userByEmail(email) != null) return err(409, 'Correo ya registrado');

    try {
      final u = await repo.createUser(
        UserModel(
          id: newId('u'),
          cedula: cedula,
          name: check.fullName ?? name,
          email: email,
          role: role,
        ),
        await _hashPassword(password),
      );
      return jsonRes({'token': _token(u), 'user': u.toJson()}, status: 201);
    } on ServerException catch (e) {
      if (e.code == '23505') return err(409, 'Cédula o correo ya registrados');
      rethrow;
    }
  }

  Future<Response> _login(Request r) async {
    final b = await _body(r);
    final email = '${b['email'] ?? ''}'.trim().toLowerCase();
    if (email.length > _maxEmail) return err(401, 'Credenciales incorrectas');
    final ip = _ip(r);
    // Por correo e IP: si fuera solo por correo, cualquiera bloquearía cuentas ajenas.
    final account = '$ip|$email';
    if (!_loginByIp.tryAcquire(ip) || !_loginByAccount.tryAcquire(account)) {
      return _tooManyAttempts();
    }
    final u = await repo.userByEmail(email);
    final hash = u == null ? null : await repo.passwordHash(u.id);
    final ok = await _checkPassword('${b['password'] ?? ''}', hash ?? _dummyHash);
    if (u == null || hash == null || !ok) return err(401, 'Credenciales incorrectas');
    _loginByIp.refund(ip);
    _loginByAccount.reset(account);
    return jsonRes({'token': _token(u), 'user': u.toJson()});
  }

  // ---------- Perfil ----------
  Response _me(Request r) => jsonRes(_u(r).toJson());

  Future<Response> _updateMe(Request r) async {
    final b = await _body(r);
    String? name = b['name'] is String ? (b['name'] as String).trim() : null;
    if (name != null && name.isEmpty) name = null;
    if (name != null && name.length > _maxName) return err(400, 'Nombre demasiado largo');
    String? zone = b['zoneId'] is String ? b['zoneId'] as String : null;
    if (zone != null && _u(r).role == 'driver') {
      return err(403, 'Tu zona la asigna un administrador');
    }
    if (zone != null && !await repo.zoneExists(zone)) return err(400, 'Zona no existe');
    final u = await repo.updateProfile(_u(r).id, name: name, zoneId: zone);
    if (zone != null) hub.moveUser(u.id, zone);
    return jsonRes(u.toJson());
  }

  // ---------- Zonas / rutas ----------
  Future<Response> _zones(Request r) async =>
      jsonRes((await repo.zones()).map((z) => z.toJson()).toList());

  // ---------- Reportes ----------
  Future<Response> _createReport(Request r) async {
    final u = _u(r);
    // Sin zona, ningún conductor podría recogerlo.
    if (u.zoneId == null) return _noZone(u);
    final b = await _body(r);
    final desc = '${b['description'] ?? ''}'.trim();
    final lat = b['lat'], lng = b['lng'];
    if (desc.isEmpty || lat is! num || lng is! num) {
      return err(400, 'Descripción y ubicación requeridas');
    }
    if (desc.length > _maxDescription) {
      return err(400, 'Descripción demasiado larga (máx. $_maxDescription caracteres)');
    }
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return err(400, 'Ubicación inválida');

    final id = newId('r');
    File? file;
    String? photoUrl;
    final photo = b['photoBase64'];
    if (photo is String && photo.isNotEmpty) {
      final Uint8List bytes;
      try {
        bytes = base64Decode(photo);
      } on FormatException {
        return err(400, 'Foto inválida');
      }
      if (bytes.length > _maxPhotoBytes) return err(413, 'Foto demasiado grande (máx. 5 MB)');
      final ext = _imageExtension(bytes);
      if (ext == null) return err(400, 'La foto debe ser JPEG o PNG');
      file = await File('${uploads.path}/$id.$ext').writeAsBytes(bytes);
      photoUrl = '/uploads/$id.$ext';
    }
    final ReportModel rep;
    try {
      rep = await repo.createReport(ReportModel(
        id: id,
        userId: u.id,
        zoneId: u.zoneId,
        description: desc,
        lat: lat.toDouble(),
        lng: lng.toDouble(),
        photoUrl: photoUrl,
        createdAt: DateTime.now(),
      ));
    } catch (_) {
      await file?.delete();
      rethrow;
    }
    hub.broadcast('zone:${u.zoneId}', {'type': 'new_report', 'report': rep.toJson()});
    return jsonRes(rep.toJson(), status: 201);
  }

  /// Ciudadano: su historial. Conductor: reportes de su zona.
  Future<Response> _listReports(Request r) async {
    final u = _u(r);
    final List<ReportModel> list;
    if (u.role == 'driver') {
      list = u.zoneId == null ? [] : await repo.reportsByZone(u.zoneId!);
    } else {
      list = await repo.reportsByUser(u.id);
    }
    return jsonRes(list.map((e) => e.toJson()).toList());
  }

  /// Pendientes de la zona del usuario. El administrador ve todas, o la que pida.
  Future<Response> _mapReports(Request r) async {
    final u = _u(r);
    final admin = u.role == 'admin';
    if (!admin && u.zoneId == null) return jsonRes([]);
    final list = await repo.pendingReports(
        zoneId: admin ? r.url.queryParameters['zoneId'] : u.zoneId);
    return jsonRes(list.map((e) => e.toJson()).toList());
  }

  Future<Response> _setStatus(Request r, String id) async {
    final u = _u(r);
    if (u.role != 'driver') return err(403, 'Solo conductores');
    final b = await _body(r);
    final status = b['status'];
    if (status != 'collected' && status != 'pending') return err(400, 'Estado inválido');

    final current = await repo.reportById(id);
    if (current == null) return err(404, 'Reporte no encontrado');
    if (current.zoneId == null || current.zoneId != u.zoneId) {
      return err(403, 'El reporte no es de tu zona');
    }
    // Un conductor no gana puntos recogiendo sus propios reportes.
    final points = current.userId == u.id ? 0 : _pointsPerReport;
    final res = await repo.setReportStatus(id, status as String, points: points);
    final rep = res.report;
    if (rep == null) return err(404, 'Reporte no encontrado');

    if (res.changed) {
      hub.broadcast('zone:${rep.zoneId}', {'type': 'report_status', 'id': id, 'status': status});
    }
    if (res.awarded && points > 0) {
      final owner = await repo.userById(rep.userId);
      if (owner != null) {
        unawaited(notifier.notifyUser(
          owner.id,
          'Reporte recogido',
          'Ganaste $_pointsPerReport eco-puntos. Total: ${owner.ecoPoints}',
          type: 'report_collected',
        ));
      }
    }
    return jsonRes(rep.toJson());
  }

  // ---------- Eco-puntos ----------
  Future<Response> _rewards(Request r) async =>
      jsonRes((await repo.rewards()).map((e) => e.toJson()).toList());

  Future<Response> _redeem(Request r, String id) async {
    final rw = await repo.rewardById(id);
    if (rw == null) return err(404, 'Recompensa no existe');
    final u = await repo.redeem(_u(r).id, rw);
    if (u == null) return err(400, 'Puntos insuficientes');
    return jsonRes(u.toJson());
  }

  // ---------- Notificaciones push ----------
  Future<Response> _registerDevice(Request r) async {
    final b = await _body(r);
    final token = '${b['token'] ?? ''}'.trim();
    if (token.isEmpty || token.length > 4096) return err(400, 'Token inválido');
    final platform = b['platform'] == 'ios' ? 'ios' : 'android';
    await repo.upsertDeviceToken(_u(r).id, token, platform);
    return jsonRes({'ok': true});
  }

  Future<Response> _unregisterDevice(Request r) async {
    final b = await _body(r);
    await repo.deleteDeviceToken(_u(r).id, '${b['token'] ?? ''}');
    return jsonRes({'ok': true});
  }

  /// El conductor avisa que salió a recoger: push a los ciudadanos de su zona.
  Future<Response> _startRoute(Request r) async {
    final u = _u(r);
    if (u.role != 'driver') return err(403, 'Solo conductores');
    final zoneId = u.zoneId;
    if (zoneId == null) return _noZone(u);
    final zone = (await repo.zones()).where((z) => z.id == zoneId).firstOrNull;
    final last = _routeCooldown[zoneId];
    if (last != null && DateTime.now().difference(last) < _routeCooldownTime) {
      return jsonRes({'sent': false, 'reason': 'cooldown'});
    }
    _routeCooldown[zoneId] = DateTime.now();
    unawaited(notifier
        .notifyZoneCitizens(
      zoneId,
      'Camión en camino',
      'El camión de recolección inició su ruta en ${zone?.name ?? 'tu zona'}.',
    )
        .then((sent) {
      if (!sent) _routeCooldown.remove(zoneId);
    }));
    return jsonRes({'sent': true});
  }

  // ---------- Administración ----------
  Future<Response> _drivers(Request r) async {
    if (_u(r).role != 'admin') return err(403, 'Solo administradores');
    return jsonRes((await repo.drivers()).map((u) => u.toJson()).toList());
  }

  /// `zoneId` null le quita la zona al conductor.
  Future<Response> _setDriverZone(Request r, String id) async {
    if (_u(r).role != 'admin') return err(403, 'Solo administradores');
    final b = await _body(r);
    final zone = b['zoneId'];
    if (!b.containsKey('zoneId') || zone is! String?) return err(400, 'Zona requerida');
    if (zone != null && !await repo.zoneExists(zone)) return err(400, 'Zona no existe');
    final driver = await repo.setDriverZone(id, zone);
    if (driver == null) return err(404, 'Conductor no encontrado');
    hub.moveUser(id, zone);
    hub.notifyUser(id, {'type': 'zone_changed', 'zoneId': zone});
    return jsonRes(driver.toJson());
  }

  // ---------- Chat ----------
  Future<Response> _chatHistory(Request r, String zoneId) async {
    final u = _u(r);
    if (u.zoneId != zoneId) return err(403, 'Solo puedes ver el chat de tu zona');
    return jsonRes((await repo.messages(zoneId)).map((m) => m.toJson()).toList());
  }
}
