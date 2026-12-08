import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../config.dart';
import '../map_tiles.dart';

/// Permite marcar un punto tocando el mapa, en vez de depender siempre del GPS.
class LocationPickerScreen extends StatefulWidget {
  final LatLng? initial;
  const LocationPickerScreen({super.key, this.initial});

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  late LatLng? point = widget.initial;

  void _confirm() => Navigator.pop(context, point);

  @override
  Widget build(BuildContext context) {
    final p = point;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Marca la ubicación en el mapa'),
        actions: [IconButton(onPressed: p == null ? null : _confirm, icon: const Icon(Icons.check))],
      ),
      body: Stack(children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: widget.initial ?? defaultMapCenter,
            initialZoom: 15,
            onTap: (_, latlng) => setState(() => point = latlng),
          ),
          children: [
            const AppTileLayer(),
            MarkerLayer(markers: [
              if (p != null)
                Marker(
                  point: p,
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
                child: Text(p == null
                    ? 'Toca el mapa para elegir el punto'
                    : '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}'),
              ),
              FilledButton(onPressed: p == null ? null : _confirm, child: const Text('Usar este punto')),
            ]),
          ),
        ),
      ]),
    );
  }
}
