import 'dart:convert';
import 'dart:math';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:postgres/postgres.dart';

import 'schema.dart';

final _rnd = Random.secure();

String newId(String prefix) {
  final bytes = List<int>.generate(8, (_) => _rnd.nextInt(256));
  return prefix + bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Acceso a PostgreSQL. Todas las consultas usan parámetros (sin concatenar SQL).
class Repository {
  final Pool _db;
  Repository._(this._db);

  static Future<Repository> connect({
    required String host,
    required int port,
    required String database,
    required String username,
    required String password,
    SslMode sslMode = SslMode.disable,
    int poolSize = 10,
  }) async {
    final pool = Pool.withEndpoints(
      [
        Endpoint(
          host: host,
          port: port,
          database: database,
          username: username,
          password: password,
        )
      ],
      settings: PoolSettings(maxConnectionCount: poolSize, sslMode: sslMode),
    );
    final repo = Repository._(pool);
    await pool.execute(schemaSql, queryMode: QueryMode.simple);
    return repo;
  }

  Future<void> close() => _db.close();

  Future<List<Map<String, dynamic>>> _q(String sql,
      [Map<String, Object?> params = const {}]) async {
    final r = await _db.execute(Sql.named(sql), parameters: params);
    return r.map((row) => row.toColumnMap()).toList();
  }

  // ---------- mapeos ----------
  UserModel _user(Map<String, dynamic> m) => UserModel(
        id: m['id'],
        cedula: m['cedula'],
        name: m['name'],
        email: m['email'],
        role: m['role'],
        zoneId: m['zone_id'],
        ecoPoints: m['eco_points'],
      );

  ReportModel _report(Map<String, dynamic> m) => ReportModel(
        id: m['id'],
        userId: m['user_id'],
        zoneId: m['zone_id'],
        description: m['description'],
        lat: (m['lat'] as num).toDouble(),
        lng: (m['lng'] as num).toDouble(),
        photoUrl: m['photo_url'],
        status: m['status'],
        createdAt: m['created_at'] as DateTime,
      );

  // ---------- usuarios ----------
  Future<UserModel> createUser(UserModel u, String passwordHash) async {
    final r = await _q('''
      INSERT INTO users (id, cedula, name, email, password_hash, role, zone_id)
      VALUES (@id, @cedula, @name, @email, @hash, @role, @zone)
      RETURNING *''', {
      'id': u.id,
      'cedula': u.cedula,
      'name': u.name,
      'email': u.email,
      'hash': passwordHash,
      'role': u.role,
      'zone': u.zoneId,
    });
    return _user(r.first);
  }

  Future<UserModel?> userById(String id) async {
    final r = await _q('SELECT * FROM users WHERE id = @id', {'id': id});
    return r.isEmpty ? null : _user(r.first);
  }

  Future<UserModel?> userByCedula(String cedula) async {
    final r = await _q('SELECT * FROM users WHERE cedula = @c', {'c': cedula});
    return r.isEmpty ? null : _user(r.first);
  }

  Future<UserModel?> userByEmail(String email) async {
    final r = await _q('SELECT * FROM users WHERE lower(email) = lower(@e)', {'e': email});
    return r.isEmpty ? null : _user(r.first);
  }

  Future<String?> passwordHash(String userId) async {
    final r = await _q('SELECT password_hash FROM users WHERE id = @id', {'id': userId});
    return r.isEmpty ? null : r.first['password_hash'] as String;
  }

  Future<UserModel> updateProfile(String id, {String? name, String? zoneId}) async {
    final r = await _q('''
      UPDATE users SET name = COALESCE(@name, name), zone_id = COALESCE(@zone, zone_id)
      WHERE id = @id RETURNING *''', {'id': id, 'name': name, 'zone': zoneId});
    return _user(r.first);
  }

  Future<UserModel?> makeAdmin(String email) async {
    final r = await _q(
        "UPDATE users SET role = 'admin' WHERE lower(email) = lower(@e) RETURNING *", {'e': email});
    return r.isEmpty ? null : _user(r.first);
  }

  Future<List<UserModel>> drivers() async =>
      (await _q("SELECT * FROM users WHERE role = 'driver' ORDER BY name, id")).map(_user).toList();

  /// Con `zoneId` null le quita la zona. Devuelve null si no es un conductor.
  Future<UserModel?> setDriverZone(String id, String? zoneId) async {
    final r = await _q(
        "UPDATE users SET zone_id = @z WHERE id = @id AND role = 'driver' RETURNING *",
        {'id': id, 'z': zoneId});
    return r.isEmpty ? null : _user(r.first);
  }

  /// Resta los puntos y registra el canje. Devuelve null si no alcanzan.
  Future<UserModel?> redeem(String userId, Reward reward) => _db.runTx((tx) async {
        final r = await tx.execute(
          Sql.named('''
            UPDATE users SET eco_points = eco_points - @c
            WHERE id = @id AND eco_points >= @c RETURNING *'''),
          parameters: {'c': reward.cost, 'id': userId},
        );
        if (r.isEmpty) return null;
        await tx.execute(
          Sql.named('''
            INSERT INTO redemptions (id, user_id, reward_id, cost)
            VALUES (@id, @u, @r, @c)'''),
          parameters: {'id': newId('c'), 'u': userId, 'r': reward.id, 'c': reward.cost},
        );
        return _user(r.first.toColumnMap());
      });

  // ---------- zonas ----------
  Future<List<ZoneModel>> zones() async {
    final r = await _q('SELECT * FROM zones ORDER BY name');
    return r
        .map((m) => ZoneModel.fromJson({
              'id': m['id'],
              'name': m['name'],
              'schedule': m['schedule'],
              'path': jsonDecode(m['path_json'] as String),
            }))
        .toList();
  }

  Future<bool> zoneExists(String id) async =>
      (await _q('SELECT 1 FROM zones WHERE id = @id', {'id': id})).isNotEmpty;

  // ---------- reportes ----------
  Future<ReportModel> createReport(ReportModel r) async {
    final rows = await _q('''
      INSERT INTO reports (id, user_id, zone_id, description, lat, lng, photo_url)
      VALUES (@id, @user, @zone, @desc, @lat, @lng, @photo) RETURNING *''', {
      'id': r.id,
      'user': r.userId,
      'zone': r.zoneId,
      'desc': r.description,
      'lat': r.lat,
      'lng': r.lng,
      'photo': r.photoUrl,
    });
    return _report(rows.first);
  }

  Future<List<ReportModel>> reportsByUser(String userId) async {
    final r = await _q(
        'SELECT * FROM reports WHERE user_id = @u ORDER BY created_at DESC LIMIT 200',
        {'u': userId});
    return r.map(_report).toList();
  }

  Future<List<ReportModel>> reportsByZone(String zoneId) async {
    final r = await _q(
        'SELECT * FROM reports WHERE zone_id = @z ORDER BY created_at DESC LIMIT 200',
        {'z': zoneId});
    return r.map(_report).toList();
  }

  Future<List<ReportModel>> pendingReports({String? zoneId}) async {
    final r = await _q('''
      SELECT * FROM reports
      WHERE status = 'pending' AND (@z::text IS NULL OR zone_id = @z::text)
      ORDER BY created_at DESC LIMIT 500''', {'z': zoneId});
    return r.map(_report).toList();
  }

  Future<ReportModel?> reportById(String id) async {
    final r = await _q('SELECT * FROM reports WHERE id = @id', {'id': id});
    return r.isEmpty ? null : _report(r.first);
  }

  /// Cambia el estado y, la primera vez que se recoge, suma `points` al autor.
  /// `awarded` solo es true una vez por reporte, aunque vuelva a pendiente.
  Future<({ReportModel? report, bool changed, bool awarded})> setReportStatus(
          String id, String status, {required int points}) =>
      _db.runTx((tx) async {
        final updated = await tx.execute(
          Sql.named('UPDATE reports SET status = @s WHERE id = @id AND status <> @s RETURNING *'),
          parameters: {'id': id, 's': status},
        );
        if (updated.isEmpty) {
          final current = await tx.execute(
            Sql.named('SELECT * FROM reports WHERE id = @id'),
            parameters: {'id': id},
          );
          return (
            report: current.isEmpty ? null : _report(current.first.toColumnMap()),
            changed: false,
            awarded: false,
          );
        }
        final report = _report(updated.first.toColumnMap());
        var awarded = false;
        if (status == 'collected') {
          final first = await tx.execute(
            Sql.named('''
              UPDATE reports SET points_awarded = true
              WHERE id = @id AND NOT points_awarded RETURNING id'''),
            parameters: {'id': id},
          );
          awarded = first.isNotEmpty;
          if (awarded) {
            await tx.execute(
              Sql.named('UPDATE users SET eco_points = eco_points + @p WHERE id = @u'),
              parameters: {'p': points, 'u': report.userId},
            );
          }
        }
        return (report: report, changed: true, awarded: awarded);
      });

  // ---------- chat ----------
  Future<void> addMessage(ChatMessage m) => _q('''
      INSERT INTO messages (zone_id, sender_id, sender_name, text, at)
      VALUES (@z, @s, @n, @t, @at)''', {
        'z': m.zoneId,
        's': m.senderId,
        'n': m.senderName,
        't': m.text,
        'at': m.at.toUtc(),
      });

  Future<List<ChatMessage>> messages(String zoneId, {int limit = 100}) async {
    final r = await _q('''
      SELECT * FROM (
        SELECT * FROM messages WHERE zone_id = @z ORDER BY at DESC LIMIT @l
      ) t ORDER BY at ASC''', {'z': zoneId, 'l': limit});
    return r
        .map((m) => ChatMessage(
              zoneId: m['zone_id'],
              senderId: m['sender_id'],
              senderName: m['sender_name'],
              text: m['text'],
              at: m['at'] as DateTime,
            ))
        .toList();
  }

  // ---------- recompensas ----------
  Future<List<Reward>> rewards() async {
    final r = await _q('SELECT * FROM rewards ORDER BY cost');
    return r.map((m) => Reward(m['id'], m['name'], m['cost'])).toList();
  }

  Future<Reward?> rewardById(String id) async {
    final r = await _q('SELECT * FROM rewards WHERE id = @id', {'id': id});
    return r.isEmpty ? null : Reward(r.first['id'], r.first['name'], r.first['cost']);
  }

  // ---------- tokens de dispositivo (FCM) ----------
  Future<void> upsertDeviceToken(String userId, String token, String platform) => _q('''
      INSERT INTO device_tokens (token, user_id, platform) VALUES (@t, @u, @p)
      ON CONFLICT (token) DO UPDATE
        SET user_id = EXCLUDED.user_id, platform = EXCLUDED.platform, updated_at = now()''',
      {'t': token, 'u': userId, 'p': platform});

  Future<void> deleteDeviceToken(String userId, String token) => _q(
      'DELETE FROM device_tokens WHERE token = @t AND user_id = @u',
      {'t': token, 'u': userId});

  /// Para tokens que FCM reporta como inválidos.
  Future<void> removeDeviceToken(String token) =>
      _q('DELETE FROM device_tokens WHERE token = @t', {'t': token});

  Future<List<String>> tokensForUser(String userId) async =>
      (await _q('SELECT token FROM device_tokens WHERE user_id = @u', {'u': userId}))
          .map((m) => m['token'] as String)
          .toList();

  Future<List<String>> tokensForZoneCitizens(String zoneId) async => (await _q('''
      SELECT d.token FROM device_tokens d JOIN users u ON u.id = d.user_id
      WHERE u.zone_id = @z AND u.role = 'citizen' ''', {'z': zoneId}))
      .map((m) => m['token'] as String)
      .toList();
}
