import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Permite marcar manualmente un punto en el mapa (tap o arrastrando el
/// marcador) en vez de depender siempre del GPS.
class LocationPickerScreen extends StatefulWidget {
  final LatLng? initial;
  const LocationPickerScreen({super.key, this.initial});

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  static const _defaultCenter = LatLng(18.4861, -69.9312); // Santo Domingo
  late LatLng point = widget.initial ?? _defaultCenter;

  void _confirm() => Navigator.pop(context, point);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Marca la ubicación en el mapa'),
        actions: [IconButton(onPressed: _confirm, icon: const Icon(Icons.check))],
      ),
      body: Stack(children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: point,
            initialZoom: 15,
            onTap: (_, latlng) => setState(() => point = latlng),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.ecoruta.app',
            ),
            MarkerLayer(markers: [
              Marker(
                point: point,
                width: 44,
                height: 44,
                alignment: Alignment.topCenter,
                child: const Icon(Icons.location_pin, color: Colors.red, size: 44),
              ),
            ]),
          ],
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            color: Theme.of(context).colorScheme.surface,
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(
                child: Text(
                    'Toca el mapa para elegir el punto\n${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}'),
              ),
              FilledButton(onPressed: _confirm, child: const Text('Usar este punto')),
            ]),
          ),
        ),
      ]),
    );
  }
}
