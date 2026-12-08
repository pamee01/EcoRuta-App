# EcoRuta

Dart en todo: `shared` (modelos), `server` (shelf + WebSockets), `app` (Flutter).

## Base de datos (PostgreSQL)
```
docker compose up -d            # levanta Postgres en localhost:5432
```
Sin Docker: instala PostgreSQL y crea usuario/base `ecoruta` (contraseña `ecoruta`).
Las tablas y los datos iniciales (zonas, recompensas) se crean solos al arrancar el servidor.
Variables opcionales: `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASS`, `JWT_SECRET`, `PORT`.

## Servidor
```
cd server
dart pub get
dart run bin/server.dart        # http://localhost:8080
```

## App
```
cd app
flutter create . --platforms=android,ios   # genera carpetas nativas (una vez)
flutter pub get
flutter run
```
En `app/lib/api.dart` cambia `host` si usas un celular real (IP de tu PC).

### Permisos
- Android (`android/app/src/main/AndroidManifest.xml`), dentro de <manifest>:
  `INTERNET`, `ACCESS_FINE_LOCATION`, `CAMERA`, y en <application>
  `android:usesCleartextTraffic="true"` (solo desarrollo, por usar http).
- iOS (`Info.plist`): `NSCameraUsageDescription`, `NSLocationWhenInUseUsageDescription`.

## Notificaciones push (Firebase Cloud Messaging)
Funciona sin Firebase (queda desactivado y se usa solo WebSocket). Para activarlo:

1. Crea un proyecto en https://console.firebase.google.com y agrega la app Android (y iOS si aplica).
2. **App**: en `app/` ejecuta
   ```
   dart pub global activate flutterfire_cli
   flutterfire configure
   ```
   Esto reemplaza `lib/firebase_options.dart` y agrega `google-services.json`.
   Android: confirma que el plugin `com.google.gms.google-services` quedó aplicado
   (https://firebase.google.com/docs/flutter/setup) y en `AndroidManifest.xml` agrega
   `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>`.
   iOS: activa Push Notifications y Background Modes y sube la llave APNs en Firebase.
3. **Servidor**: Firebase Console > Configuración del proyecto > Cuentas de servicio >
   "Generar nueva clave privada". Guarda el JSON como `server/firebase-service-account.json`
   (ya está en .gitignore; NUNCA lo subas a Git) y arranca con:
   ```
   FCM_SERVICE_ACCOUNT=firebase-service-account.json dart run bin/server.dart
   ```
4. Eventos con push: reporte recogido (al ciudadano, +10 eco-puntos) y "camión en camino"
   (a los ciudadanos de la zona cuando el conductor activa compartir ubicación; máx. 1 cada 10 min por zona).

## Pendiente / siguiente paso
- Probar FCM en iOS (requiere llave APNs y dispositivo real).
- `JceService` real cuando haya convenio con la JCE.
