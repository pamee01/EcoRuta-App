import 'dart:io';

import 'package:ecoruta_server/src/repository.dart';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

/// Necesita una base desechable: define TEST_DB_PORT (usuario, clave y base
/// `ecoruta_test` en localhost).
void main() {
  final port = int.tryParse(Platform.environment['TEST_DB_PORT'] ?? '');

  group('SQL', skip: port == null ? 'TEST_DB_PORT no definida' : false, () {
    late Repository repo;
    late Connection db;

    Future<Repository> connect() => Repository.connect(
        host: 'localhost',
        port: port!,
        database: 'ecoruta_test',
        username: 'ecoruta_test',
        password: 'ecoruta_test');

    setUp(() async {
      repo = await connect();
      db = await Connection.open(
          Endpoint(
              host: 'localhost',
              port: port!,
              database: 'ecoruta_test',
              username: 'ecoruta_test',
              password: 'ecoruta_test'),
          settings: const ConnectionSettings(sslMode: SslMode.disable));
      await db.execute('TRUNCATE users, reports, messages, redemptions, device_tokens');
      await repo.createUser(
          UserModel(id: 'u1', cedula: '1', name: 'Ana', email: 'Ana@x.com', role: 'citizen', zoneId: 'z1'),
          'hash');
    });
    tearDown(() async {
      await db.close();
      await repo.close();
    });

    Future<ReportModel> report({String? zone = 'z1'}) => repo.createReport(ReportModel(
        id: newId('r'), userId: 'u1', zoneId: zone, description: 'x', lat: 1, lng: 1, createdAt: DateTime.now()));
    Future<int> points() async => (await repo.userById('u1'))!.ecoPoints;

    test('un reporte da puntos una sola vez', () async {
      final r = await report();
      final both = await Future.wait(
          [for (var i = 0; i < 2; i++) repo.setReportStatus(r.id, 'collected', points: 10)]);
      expect(both.where((x) => x.awarded), hasLength(1));
      expect((await repo.setReportStatus(r.id, 'pending', points: 10)).changed, isTrue);
      final again = await repo.setReportStatus(r.id, 'collected', points: 10);
      expect((again.changed, again.awarded), (true, false));
      expect(await points(), 10);
      expect((await repo.setReportStatus('nada', 'collected', points: 10)).report, isNull);
    });

    test('el canje resta puntos y queda registrado', () async {
      await db.execute("UPDATE users SET eco_points = 70 WHERE id = 'u1'");
      final reward = (await repo.rewardById('r1'))!;
      final res = await Future.wait([repo.redeem('u1', reward), repo.redeem('u1', reward)]);
      expect(res.nonNulls, hasLength(1));
      expect(await points(), 20);
      final rows = await db.execute('SELECT user_id, reward_id, cost FROM redemptions');
      expect(rows, [
        ['u1', 'r1', 50]
      ]);
    });

    test('el esquema se puede reaplicar y asigna zona a reportes antiguos', () async {
      final r = await report(zone: null);
      await (await connect()).close();
      expect((await repo.reportById(r.id))!.zoneId, 'z1');
    });

    test('administrador y zona de los conductores', () async {
      // Restricción de una base anterior al rol admin.
      await db.execute('ALTER TABLE users DROP CONSTRAINT users_role_check');
      await db.execute(
          "ALTER TABLE users ADD CONSTRAINT users_role_check CHECK (role IN ('citizen','driver'))");
      await (await connect()).close();

      await repo.createUser(
          UserModel(id: 'd1', cedula: '2', name: 'Luis', email: 'l@x.com', role: 'driver'), 'hash');
      expect((await repo.drivers()).map((u) => u.id), ['d1']);
      expect((await repo.setDriverZone('d1', 'z2'))!.zoneId, 'z2');
      expect((await repo.setDriverZone('d1', null))!.zoneId, isNull);
      expect(await repo.setDriverZone('u1', 'z2'), isNull);
      expect((await repo.makeAdmin('ANA@x.com'))!.role, 'admin');
      expect(await repo.makeAdmin('nadie@x.com'), isNull);
    });

    test('busca el correo sin distinguir mayúsculas', () async {
      expect((await repo.userByEmail('ana@x.com'))?.id, 'u1');
    });
  });
}
