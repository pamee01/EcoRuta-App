import 'dart:async';
import 'dart:convert';

import 'package:ecoruta_app/api.dart';
import 'package:ecoruta_app/realtime.dart';
import 'package:ecoruta_app/screens/chat_screen.dart';
import 'package:ecoruta_app/screens/drivers_screen.dart';
import 'package:ecoruta_app/screens/home_screen.dart';
import 'package:ecoruta_app/screens/map_screen.dart';
import 'package:ecoruta_app/screens/profile_screen.dart';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

UserModel user(String id, String role, [String? zone]) => UserModel(
    id: id, cedula: '1', name: 'Nombre $id', email: '$id@example.com', role: role, zoneId: zone);

http.Response js(Object? o, [int status = 200]) => http.Response(jsonEncode(o), status,
    headers: {'content-type': 'application/json; charset=utf-8'});

class FakeGeo extends GeolocatorPlatform {
  final positions = StreamController<Position>();
  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.whileInUse;
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) => positions.stream;
}

void main() {
  late UserModel driver;
  late bool rejectZone;
  late List<Object?> zoneRequests;

  setUp(() {
    driver = user('d1', 'driver');
    rejectZone = false;
    zoneRequests = [];
  });

  Future<http.Response> backend(http.Request r) async {
    final path = r.url.path;
    if (path == '/api/zones') {
      return js([
        for (final z in ['z1', 'z2'])
          ZoneModel(id: z, name: 'Zona $z', schedule: 'Horario $z', path: []).toJson()
      ]);
    }
    if (path == '/api/me') return js(Api.user!.toJson());
    if (path == '/api/admin/drivers') return js([driver.toJson()]);
    if (path == '/api/admin/drivers/d1/zone') {
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      zoneRequests.add(body);
      if (rejectZone) return js({'error': 'Zona no existe'}, 400);
      driver = user('d1', 'driver', body['zoneId'] as String?);
      return js(driver.toJson());
    }
    if (path.startsWith('/api/chat/')) {
      final z = path.split('/').last;
      return js([
        ChatMessage(
                zoneId: z, senderId: 'x', senderName: 'Ana', text: 'Hola $z', at: DateTime(2026))
            .toJson()
      ]);
    }
    if (path == '/api/reports/map') {
      final z = Api.user!.zoneId;
      return js([
        if (z != null)
          ReportModel(
                  id: z,
                  userId: 'c',
                  description: 'Reporte $z',
                  lat: 18.4617,
                  lng: -69.3086,
                  createdAt: DateTime(2026))
              .toJson()
      ]);
    }
    return js([]);
  }

  void testApp(String name, Future<void> Function(WidgetTester) body) => testWidgets(
      name, (t) => http.runWithClient(() => body(t), () => MockClient(backend)));

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testApp('el administrador asigna y quita la zona de un conductor', (t) async {
    Api.user = user('a1', 'admin');
    await t.pumpWidget(const MaterialApp(home: DriversScreen()));
    await t.pumpAndSettle();
    expect(find.text('Nombre d1'), findsOneWidget);

    Future<void> choose(String from, String to) async {
      await t.tap(find.text(from));
      await t.pumpAndSettle();
      await t.tap(find.text(to).last);
      await t.pumpAndSettle();
    }

    await choose('Sin zona', 'Zona z2');
    expect(find.text('Zona z2'), findsOneWidget);
    await choose('Zona z2', 'Sin zona');
    expect(zoneRequests, [
      {'zoneId': 'z2'},
      {'zoneId': null},
    ]);

    rejectZone = true;
    await choose('Sin zona', 'Zona z1');
    expect(find.text('Sin zona'), findsOneWidget);
    expect(find.text('Zona z1'), findsNothing);
  });

  testApp('el conductor ve su zona pero no puede elegirla', (t) async {
    Api.user = user('d1', 'driver');
    await t.pumpWidget(const MaterialApp(home: ProfileScreen()));
    await t.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Un administrador debe asignarte una zona'), findsOneWidget);

    Api.applyZone('z1');
    await t.pumpAndSettle();
    expect(find.text('Zona z1'), findsOneWidget);
  });

  testApp('zone_changed actualiza al conductor y cada rol tiene sus pestañas', (t) async {
    Api.user = user('d1', 'driver');
    await t.pumpWidget(const MaterialApp(home: HomeScreen()));
    await settle(t);
    expect(find.text('Recolección'), findsOneWidget);
    expect(find.text('Reportar'), findsNothing);

    Realtime.emit({'type': 'zone_changed', 'zoneId': 'z2'});
    await settle(t);
    expect(Api.user!.zoneId, 'z2');
    expect(find.text('Horario z2'), findsOneWidget);

    await t.tap(find.text('Perfil').last);
    await settle(t);
    Api.user = user('d1', 'admin');
    await Api.refreshMe();
    await settle(t);
    expect(find.text('Conductores'), findsOneWidget);
    expect(find.text('Chat'), findsNothing);
    expect(t.takeException(), isNull);
    Realtime.close();
  });

  testApp('el mapa recarga los reportes al cambiar de zona', (t) async {
    Api.user = user('d1', 'driver', 'z1');
    await t.pumpWidget(const MaterialApp(home: MapScreen()));
    await settle(t);
    expect(find.byTooltip('Reporte z1'), findsOneWidget);
    Api.applyZone('z2');
    await settle(t);
    expect(find.byTooltip('Reporte z1'), findsNothing);
    expect(find.byTooltip('Reporte z2'), findsOneWidget);
    Api.applyZone(null);
    await settle(t);
    expect(find.byTooltip('Reporte z2'), findsNothing);
  });

  testApp('al quitar la zona se deja de compartir la ubicación y se cierra el chat', (t) async {
    final geo = FakeGeo();
    GeolocatorPlatform.instance = geo;
    Api.user = user('d1', 'driver', 'z1');
    await t.pumpWidget(const MaterialApp(home: ChatScreen()));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.location_off));
    await t.pumpAndSettle();
    expect(geo.positions.hasListener, isTrue);

    Api.applyZone(null);
    await t.pumpAndSettle();
    expect(geo.positions.hasListener, isFalse);
    expect(find.text('Un administrador debe asignarte una zona'), findsOneWidget);

    Api.applyZone('z1');
    await t.pumpAndSettle();
    expect(find.text('Hola z1'), findsOneWidget);
    expect(find.byIcon(Icons.location_off), findsOneWidget);
  });
}
