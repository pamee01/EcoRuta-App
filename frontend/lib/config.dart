import 'package:latlong2/latlong.dart';

/// URL del servidor, sin barra final. Por defecto, el PC visto desde el emulador
/// de Android. En un celular real:
/// flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8080
const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8080');

/// Centro inicial de los mapas: donde están las zonas de recolección.
const defaultMapCenter = LatLng(18.4617, -69.3086);
