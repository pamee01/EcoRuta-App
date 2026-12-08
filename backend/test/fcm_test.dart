import 'package:ecoruta_server/src/fcm_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test('un envío fallido no impide los demás', () async {
    final fcm = FcmService('p', MockClient((r) async {
      if (r.body.contains('"token":"roto"')) throw http.ClientException('sin red');
      return r.body.contains('"token":"viejo"')
          ? http.Response('UNREGISTERED', 404)
          : http.Response('{}', 200);
    }));
    final res = await fcm.send(['roto', 'viejo', 'bueno'], 't', 'b');
    expect(res.invalid, ['viejo']);
    expect(res.failed, 1);
  });
}
