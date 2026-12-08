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

  @override
  void initState() {
    super.initState();
    Future.wait([Api.zones(), Api.rewards(), Api.refreshMe()]).then((r) {
      if (!mounted) return;
      setState(() {
        zones = r[0] as List<ZoneModel>;
        rewards = r[1] as List<Reward>;
      });
    });
  }

  Future<void> _editName() async {
    final c = TextEditingController(text: Api.user!.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Editar nombre'),
        content: TextField(controller: c),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
        ],
      ),
    );
    if (ok == true) {
      await Api.updateMe({'name': c.text});
      setState(() {});
    }
  }

  Future<void> _setZone(String? id) async {
    if (id == null) return;
    await Api.updateMe({'zoneId': id});
    // Reconecta para unirse a la sala de la nueva zona.
    Realtime.close();
    Realtime.connect();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final u = Api.user!;
    return Scaffold(
      appBar: AppBar(title: const Text('Perfil')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person)),
          title: Text(u.name),
          subtitle: Text('${u.email}\nCédula: ${u.cedula} · ${u.role == 'driver' ? 'Conductor' : 'Ciudadano'}'),
          isThreeLine: true,
          trailing: IconButton(onPressed: _editName, icon: const Icon(Icons.edit)),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: zones.any((z) => z.id == u.zoneId) ? u.zoneId : null,
          decoration: const InputDecoration(labelText: 'Mi zona', border: OutlineInputBorder()),
          items: zones.map((z) => DropdownMenuItem(value: z.id, child: Text(z.name))).toList(),
          onChanged: _setZone,
        ),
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
                          setState(() {});
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context)
                                .showSnackBar(SnackBar(content: Text('$e')));
                          }
                        }
                      }
                    : null,
                child: const Text('Canjear'),
              ),
            ),
          ),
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
