import 'dart:io';
import 'package:ecoruta_server/src/api.dart';
import 'package:ecoruta_server/src/fcm_service.dart';
import 'package:ecoruta_server/src/jce_service.dart';
import 'package:ecoruta_server/src/notifier.dart';
import 'package:ecoruta_server/src/repository.dart';
import 'package:ecoruta_server/src/ws_hub.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

/// Variables del sistema y, si existe, el `.env` de la raíz del repo (el mismo
/// que usa docker compose). Las del sistema tienen prioridad.
final Map<String, String> _vars = {..._dotEnv(File('../.env')), ...Platform.environment};

Map<String, String> _dotEnv(File f) {
  if (!f.existsSync()) return {};
  final vars = <String, String>{};
  for (final line in f.readAsLinesSync()) {
    final i = line.indexOf('=');
    if (i < 1 || line.trimLeft().startsWith('#')) continue;
    vars[line.substring(0, i).trim()] = line.substring(i + 1).trim();
  }
  return vars;
}

String _env(String k, String d) => _vars[k] ?? d;

String _required(String k) {
  final v = _vars[k] ?? '';
  if (v.isEmpty) {
    stderr.writeln('Falta la variable $k. Copia .env.example a .env y complétala.');
    exit(1);
  }
  return v;
}

/// El JWT del WebSocket viaja en la URL: no debe quedar en los logs.
void _log(String message, bool isError) {
  final m = message.replaceAll(RegExp(r'token=[^&\s]+'), 'token=***');
  isError ? stderr.writeln(m) : print(m);
}

Future<void> main() async {
  final secret = _required('JWT_SECRET');
  final port = int.parse(_env('PORT', '8080'));

  final repo = await Repository.connect(
    host: _env('DB_HOST', 'localhost'),
    port: int.parse(_env('DB_PORT', '5432')),
    database: _env('DB_NAME', 'ecoruta'),
    username: _env('DB_USER', 'ecoruta'),
    password: _required('DB_PASS'),
  );
  print('PostgreSQL conectado, esquema listo.');

  Directory('uploads').createSync(recursive: true);
  final hub = WsHub(repo);
  final fcm = await FcmService.fromEnv();
  final notifier = Notifier(repo, hub, fcm);
  final api = Api(repo, MockJceService(), secret, hub, notifier);

  final root = Router()
    ..get('/health', (Request _) => Response.ok('ok'))
    ..get('/ws', (Request req) async {
      final token = req.url.queryParameters['token'] ?? '';
      final user = await verifyToken(token, secret, repo);
      if (user == null) return Response(401, body: 'Token inválido');
      return hub.connect(user)(req);
    })
    ..mount('/uploads/', createStaticHandler('uploads'))
    ..mount('/api/', api.handler);

  final handler = const Pipeline().addMiddleware(logRequests(logger: _log)).addHandler(root.call);
  final server = await io.serve(handler, InternetAddress.anyIPv4, port);
  print('EcoRuta server en http://${server.address.host}:${server.port}');

  ProcessSignal.sigint.watch().listen((_) async {
    await server.close();
    fcm?.close();
    await repo.close();
    exit(0);
  });
}
