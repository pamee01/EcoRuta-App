import 'dart:convert';

import 'package:ecoruta_app/api.dart';
import 'package:ecoruta_app/config.dart';
import 'package:ecoruta_app/screens/chat_screen.dart';
import 'package:ecoruta_app/screens/history_screen.dart';
import 'package:ecoruta_app/screens/report_screen.dart';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// Backend mínimo en memoria.
class FakeBackend {
  final reports = <Map<String, dynamic>>[];
  Map<String, dynamic> user = UserModel(
    id: 'u1',
    cedula: '00000000000',
    name: 'Ana',
    email: 'ana@example.com',
    role: 'citizen',
  ).toJson();

  Future<http.Response> handle(http.Request r) async {
    final path = r.url.path;
    if (path.endsWith('.png')) return http.Response.bytes(_png, 200);
    if (path == '/api/reports' && r.method == 'GET') return _json(reports);
    if (path == '/api/reports' && r.method == 'POST') {
      final b = jsonDecode(r.body) as Map<String, dynamic>;
      final report = ReportModel(
        id: 'r${reports.length}',
        userId: 'u1',
        description: b['description'],
        lat: b['lat'],
        lng: b['lng'],
        createdAt: DateTime(2026),
      ).toJson();
      reports.add(report);
      return _json(report);
    }
    if (path == '/api/me' && r.method == 'PUT') {
      user = {...user, ...jsonDecode(r.body) as Map<String, dynamic>};
      return _json(user);
    }
    if (path.startsWith('/api/chat/')) {
      final zone = path.split('/').last;
      return _json([
        ChatMessage(
          zoneId: zone,
          senderId: 'u2',
          senderName: 'Luis',
          text: 'Hola $zone',
          at: DateTime(2026),
        ).toJson(),
      ]);
    }
    return http.Response('{"error":"no encontrado"}', 404);
  }

  http.Response _json(Object body) => http.Response(jsonEncode(body), 200);
}

void main() {
  late FakeBackend backend;

  setUp(() {
    backend = FakeBackend();
    Api.user = UserModel.fromJson(backend.user);
  });

  void testApp(String name, Future<void> Function(WidgetTester) body) => testWidgets(
      name, (t) => http.runWithClient(() => body(t), () => MockClient(backend.handle)));

  testApp('un reporte nuevo aparece en el historial sin refrescar', (t) async {
    await t.pumpWidget(const MaterialApp(home: HistoryScreen()));
    await t.pumpAndSettle();
    expect(find.text('Sin reportes todavía'), findsOneWidget);

    await Api.createReport(description: 'Basura en la esquina', lat: 18.5, lng: -69.9);
    await t.pumpAndSettle();
    expect(find.text('Basura en la esquina'), findsOneWidget);
  });

  testApp('elegir zona habilita el chat y carga su historial', (t) async {
    await t.pumpWidget(const MaterialApp(home: ChatScreen()));
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);

    await Api.updateMe({'zoneId': 'z1'});
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Hola z1'), findsOneWidget);

    await Api.updateMe({'zoneId': 'z2'});
    await t.pumpAndSettle();
    expect(find.text('Hola z1'), findsNothing);
    expect(find.text('Hola z2'), findsOneWidget);
  });

  testApp('se puede reportar un punto marcado en el mapa, sin GPS', (t) async {
    await t.pumpWidget(const MaterialApp(home: ReportScreen()));
    await t.enterText(find.byType(TextField), 'Escombros');
    await t.tap(find.text('Marcar en el mapa'));
    await t.pumpAndSettle();

    await t.tapAt(t.getCenter(find.byType(FlutterMap)) + const Offset(100, -100));
    await t.pumpAndSettle(const Duration(milliseconds: 500));
    await t.tap(find.text('Usar este punto'));
    await t.pumpAndSettle();
    await t.tap(find.text('Enviar reporte'));
    await t.pumpAndSettle();

    // Al noreste del centro inicial.
    final report = backend.reports.single;
    expect(report['lat'], greaterThan(defaultMapCenter.latitude));
    expect(report['lng'], greaterThan(defaultMapCenter.longitude));
  });
}
