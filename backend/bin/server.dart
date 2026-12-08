import 'dart:io';
import 'package:ecoruta_server/src/api.dart';
import 'package:ecoruta_server/src/bootstrap.dart';
import 'package:ecoruta_server/src/config.dart';
import 'package:ecoruta_server/src/fcm_service.dart';
import 'package:ecoruta_server/src/jce_service.dart';
import 'package:ecoruta_server/src/notifier.dart';
import 'package:ecoruta_server/src/ws_hub.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

/// El JWT del WebSocket viaja en la URL: no debe quedar en los logs.
void _log(String message, bool isError) {
  final m = message.replaceAll(RegExp(r'token=[^&\s]+'), 'token=***');
  isError ? stderr.writeln(m) : print(m);
}

Future<void> main() async {
  try {
    await _serve(loadConfig());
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

  final repo = await connectRepository(config);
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
