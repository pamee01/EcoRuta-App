import 'dart:async';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import '../api.dart';
import '../push.dart';
import '../realtime.dart';
import 'auth_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  List<ZoneModel> zones = [];
  List<Reward> rewards = [];
  final subs = <StreamSubscription>[];
  int _zoneErrors = 0; // al cambiar, el desplegable vuelve a la zona guardada

  @override
  void initState() {
    super.initState();
    _load();
    subs.add(Api.userChanged.listen((_) {
      if (mounted && Api.user != null) setState(() {});
    }));
    subs.add(Realtime.events.listen((e) {
      if (e['type'] == 'reconnected') _load();
    }));
  }

  @override
  void dispose() {
    for (final s in subs) {
      s.cancel();
    }
    super.dispose();
  }

  void _error(Object e) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
  }

  Future<void> _load() async {
    try {
      final z = await Api.zones();
      final r = await Api.rewards();
      await Api.refreshMe();
      if (!mounted) return;
      setState(() {
        zones = z;
        rewards = r;
      });
    } catch (e) {
      _error(e);
    }
  }

  Future<void> _editName() async {
    var name = Api.user!.name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Editar nombre'),
        content: TextFormField(initialValue: name, onChanged: (v) => name = v),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await Api.updateMe({'name': name});
      } catch (e) {
        _error(e);
      }
    }
  }

  Future<void> _setZone(String? id) async {
    if (id == null) return;
    try {
      await Api.updateMe({'zoneId': id});
    } catch (e) {
      _error(e);
      if (mounted) setState(() => _zoneErrors++);
      return;
    }
    // Reconecta para unirse a la sala de la nueva zona.
    Realtime.close();
    Realtime.connect();
  }

  String _roleName(String role) => switch (role) {
        'driver' => 'Conductor',
        'admin' => 'Administrador',
        _ => 'Ciudadano',
      };

  /// El conductor no elige su zona: la asigna un administrador.
  Widget _driverZone(String? zoneId) => ListTile(
        leading: const Icon(Icons.place),
        title: const Text('Mi zona'),
        subtitle: Text(zoneId == null
            ? 'Un administrador debe asignarte una zona'
            : zones.where((z) => z.id == zoneId).firstOrNull?.name ?? ''),
      );

  @override
  Widget build(BuildContext context) {
    final u = Api.user!;
    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person)),
          title: Text(u.name),
          subtitle: Text('${u.email}\nCédula: ${u.cedula} · ${_roleName(u.role)}'),
          isThreeLine: true,
          trailing: IconButton(onPressed: _editName, icon: const Icon(Icons.edit)),
        ),
        const SizedBox(height: 8),
        if (u.role == 'driver') _driverZone(u.zoneId),
        if (u.role == 'citizen')
          DropdownButtonFormField<String>(
            key: ValueKey(_zoneErrors),
            value: zones.any((z) => z.id == u.zoneId) ? u.zoneId : null,
            decoration: const InputDecoration(labelText: 'Mi zona', border: OutlineInputBorder()),
            items: zones.map((z) => DropdownMenuItem(value: z.id, child: Text(z.name))).toList(),
            onChanged: _setZone,
          ),
        if (u.role != 'admin') ...[
          const Divider(height: 32),
          Text('Eco-puntos: ${u.ecoPoints}',
              style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          for (final r in rewards)
            Card(
              child: ListTile(
                leading: const Icon(Icons.card_giftcard),
                title: Text(r.name),
                subtitle: Text('${r.cost} puntos'),
                trailing: FilledButton(
                  onPressed: u.ecoPoints >= r.cost
                      ? () async {
                          try {
                            await Api.redeem(r.id);
                          } catch (e) {
                            _error(e);
                          }
                        }
                      : null,
                  child: const Text('Canjear'),
                ),
              ),
            ),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () async {
            Realtime.close();
            await Push.unregister();
            await Api.logout();
            if (!context.mounted) return;
            Navigator.pushAndRemoveUntil(context,
                MaterialPageRoute(builder: (_) => const AuthScreen()), (_) => false);
          },
          icon: const Icon(Icons.logout),
          label: const Text('Cerrar sesión'),
        ),
      ]),
    );
  }
}
