import 'dart:async';
import 'package:flutter/material.dart';
import '../api.dart';
import '../push.dart';
import '../realtime.dart';
import 'chat_screen.dart';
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
  StreamSubscription? sub;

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
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDriver = Api.user!.role == 'driver';
    final pages = <Widget>[
      const MapScreen(),
      if (!isDriver) const ReportScreen(),
      const HistoryScreen(),
      const ChatScreen(),
      const ProfileScreen(),
    ];
    final items = <NavigationDestination>[
      const NavigationDestination(icon: Icon(Icons.map), label: 'Mapa'),
      if (!isDriver)
        const NavigationDestination(icon: Icon(Icons.add_a_photo), label: 'Reportar'),
      NavigationDestination(
          icon: const Icon(Icons.list),
          label: isDriver ? 'Recolección' : 'Historial'),
      const NavigationDestination(icon: Icon(Icons.chat), label: 'Chat'),
      const NavigationDestination(icon: Icon(Icons.person), label: 'Perfil'),
    ];
    return Scaffold(
      body: IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: items,
      ),
    );
  }
}
