# EcoRuta App

Aplicación móvil para reportar residuos y seguir las rutas de recolección. Conecta a los **ciudadanos**, que reportan residuos con foto y ubicación, con los **conductores**, que los recogen en su zona, bajo la supervisión de **administradores**.

Todo el proyecto está escrito en Dart: la app en Flutter, el servidor y los modelos que ambos comparten.

## Contenido

- [Funcionalidades](#funcionalidades)
- [Tecnologías](#tecnologías)
- [Estructura del proyecto](#estructura-del-proyecto)
- [Cómo ejecutar el proyecto](#cómo-ejecutar-el-proyecto)
- [Configuración](#configuración)
- [Pruebas](#pruebas)
- [API](#api)
- [Estado actual](#estado-actual)
- [Equipo](#equipo)

## Funcionalidades

| Función | Ciudadano | Conductor | Administrador |
| --- | :---: | :---: | :---: |
| Registrarse con cédula e iniciar sesión | Sí | Sí (código de alta) | — |
| Ver el mapa con rutas, horarios y reportes pendientes | Su zona | Su zona | Todas |
| Chatear en vivo con su zona | Sí | Sí | No |
| Crear reportes con descripción, foto y ubicación (GPS o punto en el mapa) | Sí | No | No |
| Consultar el historial de sus reportes | Sí | No | No |
| Ver los reportes de su zona y marcarlos como recogidos | No | Sí | No |
| Compartir la ubicación del camión en tiempo real | No | Sí | No |
| Asignar la zona de cada conductor | No | No | Sí |

Cada reporte recogido suma **10 eco-puntos** al ciudadano que lo creó (nunca a quien lo recoge), canjeables por recompensas desde el perfil.

## Tecnologías

| Parte | Herramientas |
| --- | --- |
| App móvil | Flutter, `flutter_map` con OpenStreetMap, `geolocator`, `image_picker` |
| Servidor | Dart, `shelf` (API REST y WebSockets) |
| Base de datos | PostgreSQL 16 |
| Autenticación | JWT y contraseñas cifradas con bcrypt |
| Notificaciones push | Firebase Cloud Messaging (opcional) |
| Entorno local | Docker Compose, solo para la base de datos |

## Estructura del proyecto

```text
EcoRuta-App/
├── frontend/             App Flutter
│   ├── android/          Proyecto nativo de Android
│   └── lib/
│       ├── main.dart     Punto de entrada
│       ├── config.dart   URL del servidor y centro del mapa
│       ├── api.dart      Cliente de la API y sesión
│       ├── realtime.dart Conexión WebSocket
│       ├── push.dart     Notificaciones push
│       └── screens/      Pantallas
├── backend/              Servidor
│   ├── bin/
│   │   ├── server.dart     Punto de entrada
│   │   └── make_admin.dart Convierte una cuenta en administrador
│   └── lib/src/           API, configuración, base de datos y WebSockets
├── shared/               Modelos comunes a la app y al servidor
└── docker-compose.yml    PostgreSQL para desarrollo
```

## Cómo ejecutar el proyecto

### Requisitos

- [Flutter](https://docs.flutter.dev/get-started/install) 3.47 o superior, que incluye Dart 3.13
- Android Studio con un emulador, o un teléfono Android con depuración USB
- [Docker](https://docs.docker.com/get-started/get-docker/), o PostgreSQL instalado localmente

Ejecuta cada paso desde la raíz del repositorio.

### 1. Configuración

Copia la plantilla:

```bash
cp .env.example .env
```

Abre `.env` y define al menos las variables obligatorias (`DB_PASS` y `JWT_SECRET`, de 32 caracteres o más). El resto son opcionales; la sección [Configuración](#configuración) explica cada una.

### 2. Base de datos

```bash
docker compose up -d
```

Sin Docker, crea en PostgreSQL un usuario y una base de datos llamados `ecoruta`, con la contraseña que pusiste en `DB_PASS`.

> [!NOTE]
> PostgreSQL solo aplica `DB_PASS` al crear el volumen. Si ya habías levantado la base de datos con una versión anterior del proyecto, usa `DB_PASS=ecoruta`, la contraseña antigua, o borra el volumen para empezar de cero.

### 3. Servidor

```bash
cd backend
dart pub get
dart run bin/server.dart
```

Arráncalo siempre desde `backend/`, porque busca el archivo `.env` en la carpeta superior. La primera vez crea las tablas y carga las zonas y recompensas iniciales. Para comprobar que funciona, abre <http://localhost:8080/health>: debe responder `ok`.

### 4. App

En otra terminal, con el emulador de Android abierto:

```bash
cd frontend
flutter pub get
flutter run
```

En un teléfono físico, indica la IP de tu computadora. Ambos equipos deben estar en la misma red:

```bash
flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8080
```

Por defecto usa `http://10.0.2.2:8080`, que es tu computadora vista desde el emulador de Android. Las versiones de *release* solo admiten servidores con `https`.

### 5. Primer uso

1. Regístrate como ciudadano. La cédula debe tener un formato y un dígito verificador válidos.

   Para registrarte como conductor necesitas además el código de `DRIVER_SIGNUP_CODE`. Si esa variable está vacía, el servidor no admite conductores nuevos.
2. Elige tu zona en **Perfil**. Es necesaria para usar el chat. Un conductor no elige su zona: se la asigna un administrador (ver más abajo).
3. Para tener un administrador, registra primero la cuenta como ciudadano y luego, desde `backend/`:

   ```bash
   dart run bin/make_admin.dart correo@ejemplo.com
   ```

   Usa el mismo `.env` que el servidor. La API pública nunca puede crear administradores; solo este comando, ejecutado en el servidor.

## Configuración

El servidor lee estas variables del entorno o del archivo `.env`. Si están en ambos, usa las del entorno.

| Variable | Valor por defecto | Descripción |
| --- | --- | --- |
| `DB_PASS` | Obligatoria | Contraseña de la base de datos |
| `JWT_SECRET` | Obligatoria (≥ 32 caracteres) | Clave para firmar los tokens de sesión |
| `DRIVER_SIGNUP_CODE` | Vacío (sin altas) | Código que deben escribir los conductores al registrarse |
| `DB_HOST` | `localhost` | Host de PostgreSQL |
| `DB_PORT` | `5432` | Puerto de PostgreSQL |
| `DB_NAME` | `ecoruta` | Nombre de la base de datos |
| `DB_USER` | `ecoruta` | Usuario de la base de datos |
| `DB_SSL_MODE` | `disable` | `disable`, `require` o `verify-full`. Usa `verify-full` si la base está en otra máquina |
| `DB_POOL_SIZE` | `10` | Conexiones simultáneas a la base de datos |
| `HOST` | `0.0.0.0` | Dirección en la que escucha el servidor |
| `PORT` | `8080` | Puerto del servidor |
| `UPLOADS_DIR` | `uploads` | Carpeta donde se guardan las fotos de los reportes |
| `FCM_SERVICE_ACCOUNT` | Vacío (sin push) | Ruta al JSON de la cuenta de servicio de Firebase |

La app recibe la URL del servidor al compilar, con `--dart-define=API_BASE_URL=...` (ver [paso 4](#4-app)).

### Notificaciones push (opcional)

Sin Firebase, la app funciona igual y muestra el aviso de reporte recogido mientras está abierta. El aviso de «Camión en camino» sí requiere Firebase.

1. Crea un proyecto en la [consola de Firebase](https://console.firebase.google.com).
2. Configura la app:

   ```bash
   cd frontend
   dart pub global activate flutterfire_cli
   flutterfire configure
   ```

3. En la consola, genera una clave privada en **Configuración del proyecto > Cuentas de servicio** y guárdala, por ejemplo, como `backend/firebase-service-account.json`.
4. Define `FCM_SERVICE_ACCOUNT` en `.env` con esa ruta. Si apunta a un archivo que no existe, el servidor no arranca.

Los archivos `.env` y `firebase-service-account.json` están en `.gitignore`. No los subas al repositorio.

## Pruebas

```bash
cd backend
dart test
```

```bash
cd frontend
flutter test
```

Ninguna de las dos necesita la base de datos ni un emulador. Hay un grupo adicional de pruebas del backend contra PostgreSQL real, que se activa definiendo `TEST_DB_PORT` (ver `backend/test/postgres_test.dart`): apunta a una base descartable en `localhost`, con usuario, contraseña y nombre `ecoruta_test`, y la vacía antes de cada ejecución.

## API

Las rutas bajo `/api` requieren la cabecera `Authorization: Bearer <token>`, salvo las de autenticación.

| Método | Ruta | Descripción |
| --- | --- | --- |
| `POST` | `/api/auth/register` | Crear una cuenta |
| `POST` | `/api/auth/login` | Iniciar sesión |
| `GET`, `PUT` | `/api/me` | Consultar o editar el perfil |
| `GET` | `/api/zones` | Zonas, horarios y rutas |
| `GET`, `POST` | `/api/reports` | Listar o crear reportes |
| `GET` | `/api/reports/map` | Reportes pendientes para el mapa (un administrador puede filtrar por `zoneId`) |
| `PATCH` | `/api/reports/<id>/status` | Cambiar el estado de un reporte (conductores, solo de su zona) |
| `GET` | `/api/rewards` | Recompensas disponibles |
| `POST` | `/api/rewards/<id>/redeem` | Canjear una recompensa |
| `GET` | `/api/chat/<zoneId>` | Historial del chat de la zona |
| `POST` | `/api/routes/start` | Avisar que el camión salió (conductores) |
| `POST` | `/api/devices` | Registrar un dispositivo para push |
| `POST` | `/api/devices/unregister` | Eliminar un dispositivo |
| `GET` | `/api/admin/drivers` | Listar conductores (administradores) |
| `PUT` | `/api/admin/drivers/<id>/zone` | Asignar la zona de un conductor (administradores) |
| `GET` | `/ws` | WebSocket: chat, ubicación y avisos |

## Estado actual

Probado en servidor y base de datos reales, y la app en un emulador de Android: registro e inicio de sesión de los tres roles, reportes (creación, foto, eco-puntos otorgados una sola vez), canjes sin saldo negativo, chat por zona, mapa según el rol, y asignación de zona a un conductor desde la pantalla de administrador.

Limitaciones conocidas:

- **Cédula:** la verificación es simulada. Solo valida el formato y el dígito verificador, sin consultar a la JCE.
- **Plataformas:** el repositorio incluye solo el proyecto de Android. iOS está pendiente.
- **Rutas:** las zonas y sus recorridos son datos iniciales definidos en el servidor. Aún no se pueden editar desde la app.
- **Fotos:** las fotos subidas en `/uploads` son públicas para quien tenga el enlace.
- **Límite de intentos:** el límite de intentos de inicio de sesión y de registro de conductor se guarda en memoria y es por IP; se reinicia si el servidor se reinicia y no se comparte entre varias instancias.
- **Canjes repetidos:** reintentar una petición de canje de recompensa que no respondió a tiempo puede cobrar los puntos dos veces.
- **Migraciones:** el esquema se ajusta solo al arrancar el servidor; no hay migraciones versionadas.
- **Push real** (con Firebase) y **TLS** a la base de datos (`DB_SSL_MODE=require` o `verify-full`) no se han probado contra un proveedor real.

## Equipo

Equipo 6 – EcoRuta App.
