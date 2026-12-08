import 'dart:convert';

import 'package:ecoruta_app/screens/auth_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final code = find.widgetWithText(TextField, 'Código de conductor');

  // El servidor simulado siempre rechaza, para no salir de la pantalla.
  void testRegister(
    String name,
    Future<void> Function(WidgetTester, List<Map<String, dynamic>> sent) body,
  ) =>
      testWidgets(name, (t) async {
        t.view.physicalSize = const Size(1200, 2400);
        addTearDown(t.view.reset);
        final sent = <Map<String, dynamic>>[];
        await http.runWithClient(() async {
          await t.pumpWidget(const MaterialApp(home: AuthScreen()));
          await t.tap(find.text('No tengo cuenta, registrarme'));
          await t.pumpAndSettle();
          await body(t, sent);
        },
            () => MockClient((r) async {
                  sent.add(jsonDecode(r.body) as Map<String, dynamic>);
                  return http.Response(jsonEncode({'error': 'Código de conductor inválido'}), 403,
                      headers: {'content-type': 'application/json; charset=utf-8'});
                }));
      });

  testRegister('el conductor debe escribir el código y ve el error del servidor', (t, sent) async {
    await t.tap(find.text('Conductor'));
    await t.pumpAndSettle();
    await t.tap(find.text('Crear cuenta'));
    await t.pump();
    expect(find.text('Escribe el código de conductor'), findsOneWidget);
    expect(sent, isEmpty);

    await t.enterText(code, ' abc ');
    await t.tap(find.text('Crear cuenta'));
    await t.pumpAndSettle();
    expect(sent.single['role'], 'driver');
    expect(sent.single['driverCode'], 'abc');
    expect(find.text('Código de conductor inválido'), findsOneWidget);
  });

  testRegister('al ciudadano no se le pide ni se envía código', (t, sent) async {
    await t.tap(find.text('Conductor'));
    await t.pumpAndSettle();
    await t.enterText(code, 'abc');
    await t.tap(find.text('Ciudadano'));
    await t.pumpAndSettle();
    expect(code, findsNothing);

    await t.tap(find.text('Crear cuenta'));
    await t.pumpAndSettle();
    expect(sent.single['role'], 'citizen');
    expect(sent.single, isNot(contains('driverCode')));
  });
}
