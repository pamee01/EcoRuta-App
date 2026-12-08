import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:async';
import '../api.dart';
import '../realtime.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final input = TextEditingController();
  final messages = <ChatMessage>[];
  StreamSubscription? sub;
  StreamSubscription? userSub;
  StreamSubscription<Position>? gps;
  bool sharing = false;
  String? _loadedZoneId;

  String? get zoneId => Api.user!.zoneId;

  @override
  void initState() {
    super.initState();
    _loadHistoryIfNeeded();
    sub = Realtime.events.listen((e) {
      if (e['type'] == 'chat' && e['zoneId'] == zoneId && mounted) {
        setState(() => messages.add(ChatMessage.fromJson(e)));
      }
    });
    // La pantalla vive dentro de un IndexedStack y no se reconstruye sola al
    // elegir zona en Perfil, así que escuchamos el cambio de usuario para
    // habilitar el chat y cargar su historial sin esperar a otra navegación.
    userSub = Api.userChanged.listen((_) {
      if (mounted) setState(() {});
      _loadHistoryIfNeeded();
    });
  }

  void _loadHistoryIfNeeded() {
    final z = zoneId;
    if (z == null || z == _loadedZoneId) return;
    _loadedZoneId = z;
    messages.clear();
    Api.chatHistory(z).then((h) {
      if (mounted && z == _loadedZoneId) setState(() => messages.addAll(h));
    }).catchError((_) {
      if (z == _loadedZoneId) _loadedZoneId = null;
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    userSub?.cancel();
    gps?.cancel();
    super.dispose();
  }

  void _send() {
    final t = input.text.trim();
    if (t.isEmpty || zoneId == null) return;
    Realtime.send({'type': 'chat', 'zoneId': zoneId, 'text': t});
    input.clear();
  }

  /// Solo conductores: transmite su ubicación a los ciudadanos de la zona.
  Future<void> _toggleShare() async {
    if (sharing) {
      await gps?.cancel();
      setState(() => sharing = false);
      return;
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
    gps = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(distanceFilter: 10),
    ).listen((p) => Realtime.send({
          'type': 'location',
          'zoneId': zoneId,
          'lat': p.latitude,
          'lng': p.longitude,
        }));
    setState(() => sharing = true);
    Api.startRoute().catchError((_) {}); // push a los ciudadanos de la zona
  }

  @override
  Widget build(BuildContext context) {
    if (zoneId == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chat')),
        body: const Center(child: Text('Elige tu zona en Perfil para usar el chat')),
      );
    }
    final driver = Api.user!.role == 'driver';
    return Scaffold(
      appBar: AppBar(title: const Text('Chat de la zona'), actions: [
        if (driver)
          IconButton(
            tooltip: 'Compartir ubicación del camión',
            onPressed: _toggleShare,
            icon: Icon(sharing ? Icons.location_on : Icons.location_off,
                color: sharing ? Colors.green : null),
          ),
      ]),
      body: Column(children: [
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: messages.length,
            itemBuilder: (_, i) {
              final m = messages[i];
              final mine = m.senderId == Api.user!.id;
              return Align(
                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                child: Card(
                  color: mine ? Colors.green.shade100 : null,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (!mine)
                        Text(m.senderName,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      Text(m.text),
                    ]),
                  ),
                ),
              );
            },
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: input,
                  onSubmitted: (_) => _send(),
                  decoration: const InputDecoration(
                      hintText: 'Escribe un mensaje', border: OutlineInputBorder()),
                ),
              ),
              IconButton(onPressed: _send, icon: const Icon(Icons.send)),
            ]),
          ),
        ),
      ]),
    );
  }
}
