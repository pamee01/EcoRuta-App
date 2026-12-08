import 'package:geolocator/geolocator.dart';

/// Pide el permiso de ubicación si hace falta. Devuelve false si se deniega.
Future<bool> ensureLocationPermission() async {
  var perm = await Geolocator.checkPermission();
  if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
  return perm != LocationPermission.denied && perm != LocationPermission.deniedForever;
}
