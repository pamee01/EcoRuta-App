import 'dart:io' show Platform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'api.dart';
import 'firebase_options.dart';

/// Notificaciones push (FCM). Si Firebase no está configurado, se desactiva
/// sin romper la app (las notificaciones siguen llegando por WebSocket).
class Push {
  static final messengerKey = GlobalKey<ScaffoldMessengerState>();
  static bool ready = false;
  static String? _token;

  static String get _platform => Platform.isIOS ? 'ios' : 'android';

  static Future<void> init() async {
    try {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      ready = true;
    } catch (e) {
      debugPrint('Push desactivado: $e');
      return;
    }

    // App abierta: FCM no muestra bandeja del sistema, así que usamos un aviso interno.
    FirebaseMessaging.onMessage.listen((m) async {
      final n = m.notification;
      if (n != null) {
        messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text('${n.title ?? ''}: ${n.body ?? ''}')),
        );
      }
      try {
        await Api.refreshMe(); // actualiza eco-puntos
      } catch (_) {}
    });

    // Si FCM rota el token, se vuelve a registrar en el servidor.
    FirebaseMessaging.instance.onTokenRefresh.listen((t) async {
      _token = t;
      if (Api.token != null) {
        try {
          await Api.registerDevice(t, _platform);
        } catch (_) {}
      }
    });
  }

  /// Llamar con la sesión iniciada: pide permiso y registra el token.
  static Future<void> registerForUser() async {
    if (!ready) return;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      _token = await FirebaseMessaging.instance.getToken();
      if (_token != null) await Api.registerDevice(_token!, _platform);
    } catch (e) {
      debugPrint('No se pudo registrar el dispositivo: $e');
    }
  }

  /// Llamar al cerrar sesión para no recibir avisos de otra cuenta.
  static Future<void> unregister() async {
    if (!ready || _token == null) return;
    try {
      await Api.unregisterDevice(_token!);
    } catch (_) {}
  }
}
