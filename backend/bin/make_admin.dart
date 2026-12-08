import 'dart:io';
import 'package:ecoruta_server/src/bootstrap.dart';
import 'package:ecoruta_server/src/config.dart';

/// Convierte en administrador una cuenta ya registrada. Solo se puede hacer
/// desde el servidor: la API no permite crear administradores.
Future<void> main(List<String> args) async {
  if (args.length != 1) {
    stderr.writeln('Uso: dart run bin/make_admin.dart correo@ejemplo.com');
    exit(64);
  }
  try {
    final repo = await connectRepository(loadConfig());
    final user = await repo.makeAdmin(args.single.trim());
    await repo.close();
    if (user == null) {
      stderr.writeln('No hay ninguna cuenta con ese correo. Regístrala primero en la app.');
      exit(1);
    }
    print('${user.name} (${user.email}) ahora es administrador.');
  } on ConfigException catch (e) {
    stderr.writeln(e);
    exit(1);
  }
}
