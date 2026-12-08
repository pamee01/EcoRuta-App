import 'dart:async';
import 'dart:convert';
import 'package:ecoruta_app/api.dart';
import 'package:ecoruta_app/screens/chat_screen.dart';
import 'package:ecoruta_app/screens/history_screen.dart';
import 'package:ecoruta_app/screens/location_picker_screen.dart';
import 'package:ecoruta_app/screens/map_screen.dart';
import 'package:ecoruta_app/screens/report_screen.dart';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

UserModel u([String? zone, String role = 'citizen']) =>
    UserModel(id: 'u1', cedula: '1', name: 'QA', email: 'q@q', role: role, zoneId: zone);
http.Response js(Object? o, [int s = 200]) =>
    http.Response(jsonEncode(o), s, headers: {'content-type': 'application/json; charset=utf-8'});
Map msg(String z, String t) =>
    {'zoneId': z, 'senderId': 'x', 'senderName': 'Ana', 'text': t, 'at': '2026-01-01T00:00:00Z'};
Map rep(String d) => {
      'id': d,
      'userId': 'u1',
      'zoneId': null,
      'description': d,
      'lat': 1,
      'lng': 1,
      'photoUrl': null,
      'status': 'pending',
      'createdAt': '2026-01-01T00:00:00Z'
    };

class FakeGeo extends GeolocatorPlatform {
  final c = Completer<Position>();
  LocationPermission perm = LocationPermission.whileInUse;
  @override
  Future<LocationPermission> checkPermission() async => perm;
  @override
  Future<LocationPermission> requestPermission() async => perm;
  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) => c.future;
}

void main() {
  testWidgets('historial: refresca al crear reporte', (t) async {
    final list = [];
    await http.runWithClient(() async {
      Api.user = u();
      await t.pumpWidget(const MaterialApp(home: HistoryScreen()));
      await t.pump();
      await t.pump();
      expect(find.text('Sin reportes todavía'), findsOneWidget);
      await Api.createReport(description: 'bolsa', lat: 1, lng: 1);
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('bolsa'), findsOneWidget);
    },
        () => MockClient((r) async {
              if (r.method == 'POST') {
                list.add(rep('bolsa'));
                return js({}, 201);
              }
              return js(list);
            }));
  });

  testWidgets('historial: boton actualizar (flujo viejo)', (t) async {
    var list = [];
    await http.runWithClient(() async {
      Api.user = u();
      await t.pumpWidget(const MaterialApp(home: HistoryScreen()));
      await t.pump();
      await t.pump();
      list = [rep('nuevo')];
      await t.tap(find.byIcon(Icons.refresh));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('nuevo'), findsOneWidget);
    }, () => MockClient((r) async => js(list)));
  });

  testWidgets('historial: conductor cambia de zona', (t) async {
    await http.runWithClient(() async {
      Api.user = u('A', 'driver');
      await t.pumpWidget(const MaterialApp(home: HistoryScreen()));
      await t.pump();
      await t.pump();
      expect(find.text('repA'), findsOneWidget);
      await Api.updateMe({'zoneId': 'B'});
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('repB'), findsOneWidget);
    },
        () => MockClient((r) async => r.method == 'PUT'
            ? js(u('B', 'driver').toJson())
            : js([rep('rep${Api.user!.zoneId}')])));
  });

  testWidgets('chat: se habilita al elegir zona', (t) async {
    await http.runWithClient(() async {
      Api.user = u();
      await t.pumpWidget(const MaterialApp(home: ChatScreen()));
      expect(find.textContaining('Elige tu zona'), findsOneWidget);
      await Api.updateMe({'zoneId': 'A'});
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('Chat de la zona'), findsOneWidget);
      expect(find.text('hola A'), findsOneWidget);
    },
        () => MockClient(
            (r) async => r.method == 'PUT' ? js(u('A').toJson()) : js([msg('A', 'hola A')])));
  });

  testWidgets('chat: cambio rapido A->B no mezcla historiales', (t) async {
    final a = Completer<http.Response>();
    await http.runWithClient(() async {
      Api.user = u('A');
      await t.pumpWidget(const MaterialApp(home: ChatScreen()));
      await Api.updateMe({'zoneId': 'B'});
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('hola B'), findsOneWidget);
      a.complete(js([msg('A', 'hola A')]));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('hola A'), findsNothing);
    },
        () => MockClient((r) {
              if (r.method == 'PUT') return Future.value(js(u('B').toJson()));
              return r.url.path.endsWith('/A') ? a.future : Future.value(js([msg('B', 'hola B')]));
            }));
  });

  testWidgets('chat: reintenta historial tras un fallo', (t) async {
    var n = 0;
    await http.runWithClient(() async {
      Api.user = u();
      await t.pumpWidget(const MaterialApp(home: ChatScreen()));
      await Api.updateMe({'zoneId': 'A'});
      await t.pump();
      await t.pump();
      expect(t.takeException(), isNull);
      await Api.refreshMe();
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('hola A'), findsOneWidget);
    },
        () => MockClient((r) async => r.url.path.endsWith('/me')
            ? js(u('A').toJson())
            : (n++ == 0 ? js({'error': 'boom'}, 500) : js([msg('A', 'hola A')]))));
  });

  testWidgets('picker: tocar el mapa y confirmar', (t) async {
    LatLng? res;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => TextButton(
                onPressed: () async => res = await Navigator.push<LatLng>(
                    c,
                    MaterialPageRoute(
                        builder: (_) => const LocationPickerScreen(initial: LatLng(18.46, -69.3)))),
                child: const Text('go')))));
    await t.tap(find.text('go'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tapAt(t.getCenter(find.byType(FlutterMap)) + const Offset(100, -80));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Usar este punto'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(res, isNotNull);
    expect(res!.longitude, greaterThan(-69.3));
    expect(res!.latitude, greaterThan(18.46));
  });

  testWidgets('picker: confirmar sin tocar no deberia dar punto', (t) async {
    await t.pumpWidget(const MaterialApp(home: ReportScreen()));
    await t.tap(find.text('Marcar en el mapa'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Usar este punto'), warnIfMissed: false);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(LocationPickerScreen), findsOneWidget);
    expect(find.textContaining('Ubicación elegida'), findsNothing);
  });

  testWidgets('reporte: GPS lento no pisa el punto manual', (t) async {
    final g = FakeGeo();
    GeolocatorPlatform.instance = g;
    await t.pumpWidget(const MaterialApp(home: ReportScreen()));
    await t.tap(find.text('Usar mi ubicación actual'));
    await t.pump();
    await t.tap(find.text('Marcar en el mapa'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await t.tapAt(t.getCenter(find.byType(FlutterMap)));
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(find.text('Usar este punto'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('Ubicación elegida: 18.4'), findsOneWidget);
    g.c.complete(Position(
        latitude: 10,
        longitude: 10,
        timestamp: DateTime(2026),
        accuracy: 1,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0));
    await t.pump();
    await t.pump();
    expect(find.textContaining('Ubicación elegida: 18.4'), findsOneWidget);
  });

  testWidgets('reporte: permiso denegado avisa y el mapa sigue usable', (t) async {
    GeolocatorPlatform.instance = FakeGeo()..perm = LocationPermission.deniedForever;
    await t.pumpWidget(const MaterialApp(home: ReportScreen()));
    await t.tap(find.text('Usar mi ubicación actual'));
    await t.pump();
    await t.pump();
    expect(find.text('Permiso de ubicación denegado'), findsOneWidget);
    await t.tap(find.text('Marcar en el mapa'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(LocationPickerScreen), findsOneWidget);
  });

  testWidgets('mapa: recargar las zonas conserva la seleccionada', (t) async {
    ZoneModel z(String id) =>
        ZoneModel(id: id, name: 'Zona $id', schedule: 'Horario $id', path: []);
    var loads = 0;
    await http.runWithClient(() async {
      Api.user = u('B');
      await t.pumpWidget(const MaterialApp(home: MapScreen()));
      await t.pump();
      await t.pump();
      await t.pump();
      expect(find.text('Horario B'), findsOneWidget);
      await Api.createReport(description: 'x', lat: 1, lng: 1);
      await t.pump();
      await t.pump();
      await t.pump();
      expect(loads, 2);
      expect(t.takeException(), isNull);
      expect(find.text('Horario B'), findsOneWidget);
    },
        () => MockClient((r) async {
              if (!r.url.path.endsWith('/zones')) return js([]);
              loads++;
              return js([z('A').toJson(), z('B').toJson()]);
            }));
  });

  test('sesión: solo se descarta si el servidor responde 401', () async {
    Future<void> load(MockClient c) => http.runWithClient(Api.load, () => c);
    SharedPreferences.setMockInitialValues({'token': 'abc'});
    Api.user = null;
    await expectLater(load(MockClient((_) async => throw http.ClientException('sin red'))),
        throwsA(isA<ApiException>()));
    expect(Api.token, 'abc');
    await expectLater(
        load(MockClient((_) async => http.Response('<html>', 502))), throwsA(isA<ApiException>()));
    expect(Api.token, 'abc');
    await load(MockClient((_) async => js({'error': 'Token inválido'}, 401)));
    expect(Api.token, isNull);
    expect((await SharedPreferences.getInstance()).getString('token'), isNull);
  });

  testWidgets('chat: si falla la carga avisa y permite reintentar', (t) async {
    var n = 0;
    await http.runWithClient(() async {
      Api.user = u('A');
      await t.pumpWidget(const MaterialApp(home: ChatScreen()));
      await t.pumpAndSettle();
      expect(find.text('hola A'), findsNothing);
      await t.tap(find.text('Reintentar'));
      await t.pumpAndSettle();
      expect(find.text('hola A'), findsOneWidget);
      expect(find.text('Reintentar'), findsNothing);
    },
        () => MockClient(
            (r) async => n++ == 0 ? js({'error': 'boom'}, 500) : js([msg('A', 'hola A')])));
  });

  testWidgets('chat: volver rápido a la misma zona no duplica el historial', (t) async {
    final pending = <Completer<http.Response>>[];
    await http.runWithClient(() async {
      Api.user = u('A');
      await t.pumpWidget(const MaterialApp(home: ChatScreen()));
      await Api.updateMe({'zoneId': 'B'});
      await t.pump();
      await Api.updateMe({'zoneId': 'A'});
      await t.pump();
      expect(pending, hasLength(3));
      for (final (i, z) in ['A', 'B', 'A'].indexed) {
        pending[i].complete(js([msg(z, 'hola $z')]));
      }
      await t.pumpAndSettle();
      expect(find.text('hola A'), findsOneWidget);
      expect(find.text('hola B'), findsNothing);
    }, () => MockClient((r) {
      if (r.method == 'PUT') {
        return Future.value(js(u(jsonDecode(r.body)['zoneId'] as String).toJson()));
      }
      pending.add(Completer());
      return pending.last.future;
    }));
  });
}
