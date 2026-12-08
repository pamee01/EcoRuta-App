import 'dart:async';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../api.dart';
import '../config.dart';
import '../map_tiles.dart';
import '../realtime.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  List<ReportModel> points = [];
  List<ZoneModel> zones = [];
  String? selectedId;
  String? userZoneId = Api.user!.zoneId;
  LatLng? truck; // posición en vivo del camión
  int _loadSeq = 0; // descarta respuestas de una zona anterior
  final subs = <StreamSubscription>[];

  ZoneModel? get selected => zones.where((z) => z.id == selectedId).firstOrNull;

  @override
  void initState() {
    super.initState();
    _load();
    subs.add(Realtime.events.listen((e) {
      if (e['type'] == 'location' && e['zoneId'] == userZoneId && mounted) {
        setState(() => truck = LatLng((e['lat'] as num).toDouble(), (e['lng'] as num).toDouble()));
      }
      if (const {'new_report', 'report_status', 'reconnected'}.contains(e['type'])) _load();
    }));
    subs.add(Api.reportsChanged.listen((_) => _load()));
    subs.add(Api.userChanged.listen((_) {
      final zone = Api.user?.zoneId;
      if (zone == userZoneId || !mounted) return;
      setState(() {
        userZoneId = zone;
        selectedId = zone ?? selectedId;
        truck = null;
        points = [];
      });
      _load();
    }));
  }

  @override
  void dispose() {
    for (final s in subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    try {
      final z = await Api.zones();
      final p = await Api.mapReports();
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        zones = z;
        points = p;
        if (selected == null) {
          selectedId = z.any((x) => x.id == userZoneId) ? userZoneId : z.firstOrNull?.id;
        }
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final zone = selected;
    final route = zone?.path.map((p) => LatLng(p[0], p[1])).toList() ?? [];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mapa de recolección'),
        actions: [
          if (zones.isNotEmpty)
            DropdownButton<String>(
              value: zone?.id,
              underline: const SizedBox(),
              items: zones
                  .map((z) => DropdownMenuItem(value: z.id, child: Text(z.name)))
                  .toList(),
              onChanged: (id) => setState(() => selectedId = id),
            ),
          // El administrador no está en ninguna zona: no recibe avisos en vivo.
          if (Api.user?.role == 'admin')
            IconButton(
                tooltip: 'Actualizar', onPressed: _load, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Column(children: [
        if (zone != null)
          ListTile(
              dense: true,
              leading: const Icon(Icons.schedule),
              title: Text(zone.schedule)),
        Expanded(
          child: FlutterMap(
            options: MapOptions(
              initialCenter: route.isNotEmpty ? route.first : defaultMapCenter,
              initialZoom: 14,
            ),
            children: [
              const AppTileLayer(),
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
