import 'dart:io';
import 'package:postgres/postgres.dart' show SslMode;

import 'config.dart';
import 'repository.dart';

/// El `.env` está en la raíz del repo (el mismo que usa docker compose); los
/// programas se pueden arrancar desde ahí o desde `backend/`.
Config loadConfig() {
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

Future<Repository> connectRepository(Config config) => Repository.connect(
      host: config.text('DB_HOST', 'localhost'),
      port: config.positiveInt('DB_PORT', 5432),
      database: config.text('DB_NAME', 'ecoruta'),
      username: config.text('DB_USER', 'ecoruta'),
      password: config.required('DB_PASS'),
      sslMode: _sslMode(config.text('DB_SSL_MODE', 'disable')),
      poolSize: config.positiveInt('DB_POOL_SIZE', 10),
    );
