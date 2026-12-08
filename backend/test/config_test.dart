import 'package:ecoruta_server/src/config.dart';
import 'package:test/test.dart';

void main() {
  test('lee .env como docker compose', () {
    expect(
        parseDotEnv([
          '# comentario',
          'A="con comillas"',
          "B='a#b \$c' # nota",
          'C=valor # nota',
          'D=a#b=c',
          'export E=1',
          'F=',
          'G= # solo nota',
        ]),
        {'A': 'con comillas', 'B': r'a#b $c', 'C': 'valor', 'D': 'a#b=c', 'E': '1', 'F': '', 'G': ''});
  });

  test('una variable vacía cuenta como no definida', () {
    final c = Config(dotEnv: {'PORT': '', 'DB_PASS': 'x'}, system: {'DB_PASS': ''});
    expect(c.positiveInt('PORT', 8080), 8080);
    expect(c.required('DB_PASS'), 'x');
  });

  test('rechaza valores inválidos', () {
    final c = Config(dotEnv: {'PORT': 'abc', 'JWT_SECRET': 'corto'}, system: {});
    expect(() => c.positiveInt('PORT', 1), throwsA(isA<ConfigException>()));
    expect(() => c.required('JWT_SECRET', minLength: 32), throwsA(isA<ConfigException>()));
    expect(() => c.required('NADA'), throwsA(isA<ConfigException>()));
  });
}
