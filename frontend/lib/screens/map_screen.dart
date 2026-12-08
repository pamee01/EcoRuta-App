import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../api.dart';
import '../realtime.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  List<ReportModel> points = [];
  List<ZoneModel> zones = [];
  ZoneModel? selected;
  LatLng? truck; // posición en vivo del camión
  var sub;

  @override
  void initState() {
    super.initState();
    _load();
    sub = Realtime.events.listen((e) {
      if (e['type'] == 'location' && mounted) {
        setState(() => truck = LatLng((e['lat'] as num).toDouble(), (e['lng'] as num).toDouble()));
      }
      if (e['type'] == 'new_report') _load();
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final z = await Api.zones();
      final p = await Api.mapReports();
      if (!mounted) return;
      setState(() {
        zones = z;
        points = p;
        selected ??= z.where((x) => x.id == Api.user!.zoneId).firstOrNull ?? z.firstOrNull;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final route = selected?.path.map((p) => LatLng(p[0], p[1])).toList() ?? [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mapa de recolección'),
        actions: [
          if (zones.isNotEmpty)
            DropdownButton<ZoneModel>(
              value: selected,
              underline: const SizedBox(),
              items: zones
                  .map((z) => DropdownMenuItem(value: z, child: Text(z.name)))
                  .toList(),
              onChanged: (z) => setState(() => selected = z),
            ),
        ],
      ),
      body: Column(children: [
        if (selected != null)
          ListTile(
              dense: true,
              leading: const Icon(Icons.schedule),
              title: Text(selected!.schedule)),
        Expanded(
          child: FlutterMap(
            options: MapOptions(
              initialCenter: route.isNotEmpty ? route.first : const LatLng(18.4617, -69.3086),
              initialZoom: 14,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.ecoruta.app',
              ),
              if (route.isNotEmpty)
                PolylineLayer(polylines: [
                  Polyline(points: route, strokeWidth: 4, color: Colors.green),
                ]),
              MarkerLayer(markers: [
                for (final r in points)
                  Marker(
                    point: LatLng(r.lat, r.lng),
                    width: 36,
                    height: 36,
                    child: Tooltip(
                      message: r.description,
                      child: const Icon(Icons.delete, color: Colors.red, size: 32),
                    ),
                  ),
                if (truck != null)
                  Marker(
                    point: truck!,
                    width: 44,
                    height: 44,
                    child: const Icon(Icons.local_shipping, color: Colors.blue, size: 40),
                  ),
              ]),
            ],
          ),
        ),
      ]),
    );
  }
}
