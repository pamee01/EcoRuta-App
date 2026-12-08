import 'dart:async';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import '../api.dart';
import '../realtime.dart';

/// Administrador: asigna la zona de cada conductor.
class DriversScreen extends StatefulWidget {
  const DriversScreen({super.key});
  @override
  State<DriversScreen> createState() => _DriversScreenState();
}

class _DriversScreenState extends State<DriversScreen> {
  List<UserModel>? drivers;
  List<ZoneModel> zones = [];
  Object? error;
  final saving = <String>{};
  StreamSubscription? sub;

  @override
  void initState() {
    super.initState();
    _load();
    sub = Realtime.events.listen((e) {
      if (e['type'] == 'reconnected') _load();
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
      final d = await Api.drivers();
      if (!mounted) return;
      setState(() {
        zones = z;
        drivers = d;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = e);
      if (drivers != null) _msg('$e');
    }
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _setZone(UserModel driver, String? zoneId) async {
    if (zoneId == driver.zoneId) return;
    setState(() => saving.add(driver.id));
    try {
      final updated = await Api.setDriverZone(driver.id, zoneId);
      if (!mounted) return;
      setState(() {
        drivers = [for (final d in drivers!) d.id == updated.id ? updated : d];
      });
      _msg('Zona de ${updated.name} actualizada');
    } catch (e) {
      _msg('$e');
    } finally {
      if (mounted) setState(() => saving.remove(driver.id));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Conductores'),
          actions: [
            IconButton(
                tooltip: 'Actualizar', onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
        ),
        body: _body(),
      );

  Widget _body() {
    final list = drivers;
    if (list == null) {
      return Center(child: error == null ? const CircularProgressIndicator() : Text('$error'));
    }
    if (list.isEmpty) return const Center(child: Text('No hay conductores registrados'));
    return ListView.separated(
      itemCount: list.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final d = list[i];
        return ListTile(
          leading: const Icon(Icons.local_shipping),
          title: Text(d.name),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.email),
            DropdownButton<String?>(
              isExpanded: true,
              value: zones.any((z) => z.id == d.zoneId) ? d.zoneId : null,
              items: [
                const DropdownMenuItem(value: null, child: Text('Sin zona')),
                for (final z in zones) DropdownMenuItem(value: z.id, child: Text(z.name)),
              ],
              onChanged: saving.contains(d.id) ? null : (z) => _setZone(d, z),
            ),
          ]),
        );
      },
    );
  }
}
