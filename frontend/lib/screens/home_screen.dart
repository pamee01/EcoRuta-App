import 'dart:async';
import 'package:flutter/material.dart';
import '../api.dart';
import '../push.dart';
import '../realtime.dart';
import 'chat_screen.dart';
import 'drivers_screen.dart';
import 'history_screen.dart';
import 'map_screen.dart';
import 'profile_screen.dart';
import 'report_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int index = 0;
  String role = Api.user!.role;
  StreamSubscription? sub;
  StreamSubscription? userSub;

  @override
  void initState() {
    super.initState();
    Realtime.connect();
    // Notificaciones en vivo (FCM se agrega después para segundo plano).
    Push.registerForUser();
    sub = Realtime.events.listen((e) {
      if (e['type'] == 'notification' && mounted) {
        // Con push activo, el aviso visual lo muestra FCM (evita duplicados).
        if (!Push.ready) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${e['title']}: ${e['body']}'),
          ));
        }
        Api.refreshMe().catchError((_) {});
      }
      if (e['type'] == 'zone_changed' && mounted) {
        final zoneId = e['zoneId'] as String?;
        Api.applyZone(zoneId);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(zoneId == null
              ? 'Un administrador te quitó la zona'
              : 'Un administrador cambió tu zona'),
        ));
      }
    });
    // Si cambia el rol con la app abierta, cambian las pestañas.
    userSub = Api.userChanged.listen((_) {
      final current = Api.user?.role;
      if (!mounted || current == null || current == role) return;
      setState(() {
        role = current;
        index = 0;
      });
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    userSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = <(Widget, IconData, String)>[
      (const MapScreen(), Icons.map, 'Mapa'),
      if (role == 'admin')
        (const DriversScreen(), Icons.local_shipping, 'Conductores')
      else ...[
        if (role == 'citizen') (const ReportScreen(), Icons.add_a_photo, 'Reportar'),
        (const HistoryScreen(), Icons.list, role == 'driver' ? 'Recolección' : 'Historial'),
        (const ChatScreen(), Icons.chat, 'Chat'),
      ],
      (const ProfileScreen(), Icons.person, 'Perfil'),
    ];
    return Scaffold(
      body: IndexedStack(index: index, children: [for (final t in tabs) t.$1]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: [
          for (final t in tabs) NavigationDestination(icon: Icon(t.$2), label: t.$3),
        ],
      ),
    );
  }
}
