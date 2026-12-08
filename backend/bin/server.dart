import 'dart:io';
import 'package:ecoruta_server/src/api.dart';
import 'package:ecoruta_server/src/config.dart';
import 'package:ecoruta_server/src/fcm_service.dart';
import 'package:ecoruta_server/src/jce_service.dart';
import 'package:ecoruta_server/src/notifier.dart';
import 'package:ecoruta_server/src/repository.dart';
import 'package:ecoruta_server/src/ws_hub.dart';
import 'package:postgres/postgres.dart' show SslMode;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

/// El `.env` está en la raíz del repo (el mismo que usa docker compose); el
/// servidor se puede arrancar desde ahí o desde `backend/`.
Config _loadConfig() {
  final file = [File('.env'), File('../.env')].where((f) => f.existsSync()).firstOrNull;
  return Config(
    dotEnv: file == null ? {} : parseDotEnv(file.readAsLinesSync()),
    system: Platform.environment,
  );
}

SslMode _sslMode(String value) => switch (value) {
      'disable' => SslMode.disable,
      'require' => SslMode.require,
      'verify-full' => SslMode.verifyFull,
      _ => throw ConfigException('DB_SSL_MODE debe ser disable, require o verify-full.'),
    };

/// El JWT del WebSocket viaja en la URL: no debe quedar en los logs.
void _log(String message, bool isError) {
  final m = message.replaceAll(RegExp(r'token=[^&\s]+'), 'token=***');
  isError ? stderr.writeln(m) : print(m);
}

Future<void> main() async {
  try {
    await _serve(_loadConfig());
  } on ConfigException catch (e) {
    stderr.writeln(e);
    exit(1);
  }
}

Future<void> _serve(Config config) async {
  final secret = config.required('JWT_SECRET', minLength: 32);
  final host = config.text('HOST', '0.0.0.0');
  final port = config.positiveInt('PORT', 8080);
  final uploads = Directory(config.text('UPLOADS_DIR', 'uploads'));
  final fcmPath = config.optional('FCM_SERVICE_ACCOUNT');
  if (fcmPath != null && !File(fcmPath).existsSync()) {
    throw ConfigException('FCM_SERVICE_ACCOUNT apunta a un archivo que no existe: $fcmPath');
  }

  final repo = await Repository.connect(
    host: config.text('DB_HOST', 'localhost'),
    port: config.positiveInt('DB_PORT', 5432),
    database: config.text('DB_NAME', 'ecoruta'),
    username: config.text('DB_USER', 'ecoruta'),
    password: config.required('DB_PASS'),
    sslMode: _sslMode(config.text('DB_SSL_MODE', 'disable')),
    poolSize: config.positiveInt('DB_POOL_SIZE', 10),
  );
  print('PostgreSQL conectado, esquema listo.');

  uploads.createSync(recursive: true);
  final hub = WsHub(repo);
  final fcm = await FcmService.fromFile(fcmPath);
  final api = Api(
    repo,
    MockJceService(),
    secret,
    hub,
    Notifier(repo, hub, fcm),
    uploads: uploads,
    driverSignupCode: config.optional('DRIVER_SIGNUP_CODE'),
  );

  final root = Router(notFoundHandler: (_) => err(404, 'Ruta no encontrada'))
    ..get('/health', (Request _) => Response.ok('ok'))
    ..get('/ws', api.webSocket)
    ..mount('/uploads/', createStaticHandler(uploads.path))
    ..mount('/api/', api.handler);

  final handler = const Pipeline().addMiddleware(logRequests(logger: _log)).addHandler(root.call);
  final server = await io.serve(handler, host, port);
  print('EcoRuta server en http://${server.address.host}:${server.port}');

  Future<void> shutdown(ProcessSignal _) async {
    await server.close();
    fcm?.close();
    await repo.close();
    exit(0);
  }

  ProcessSignal.sigint.watch().listen(shutdown);
  // Windows no permite escuchar SIGTERM.
  if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(shutdown);
}
