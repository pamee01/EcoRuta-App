import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'dart:async';
import '../api.dart';
import '../location.dart';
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
  bool _loadFailed = false;

  String? get zoneId => Api.user?.zoneId;

  @override
  void initState() {
    super.initState();
    _loadHistoryIfNeeded();
    sub = Realtime.events.listen((e) {
      if (e['type'] == 'reconnected' && zoneId != null) _loadHistory(zoneId!);
      if (e['type'] == 'chat' && e['zoneId'] == zoneId && mounted) {
        setState(() => messages.add(ChatMessage.fromJson(e)));
      }
    });
    // La pantalla vive dentro de un IndexedStack y no se reconstruye sola al
    // elegir zona en Perfil, así que escuchamos el cambio de usuario para
    // habilitar el chat y cargar su historial sin esperar a otra navegación.
    userSub = Api.userChanged.listen((_) {
      if (sharing && zoneId != _loadedZoneId) {
        _stopSharing();
        _msg('Tu zona cambió: se dejó de compartir la ubicación');
      }
      if (mounted) setState(() {});
      _loadHistoryIfNeeded();
    });
  }

  void _loadHistoryIfNeeded() {
    final z = zoneId;
    if (z == _loadedZoneId && !_loadFailed) return;
    if (z != _loadedZoneId) messages.clear();
    _loadedZoneId = z;
    _loadFailed = false;
    if (z != null) _loadHistory(z);
  }

  void _loadHistory(String z) {
    Api.chatHistory(z).then((h) {
      if (!mounted || z != _loadedZoneId) return;
      // Pueden haber llegado mensajes en vivo durante la carga.
      bool loaded(ChatMessage m) => h.any((x) =>
          x.senderId == m.senderId && x.text == m.text && x.at.isAtSameMomentAs(m.at));
      final all = [...h, ...messages.where((m) => !loaded(m))]
        ..sort((a, b) => a.at.compareTo(b.at));
      setState(() {
        _loadFailed = false;
        messages
          ..clear()
          ..addAll(all);
      });
    }).catchError((_) {
      if (mounted && z == _loadedZoneId) setState(() => _loadFailed = true);
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    userSub?.cancel();
    gps?.cancel();
    input.dispose();
    super.dispose();
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  void _send() {
    final t = input.text.trim();
    if (t.isEmpty || zoneId == null) return;
    if (Realtime.send({'type': 'chat', 'zoneId': zoneId, 'text': t})) {
      input.clear();
    } else {
      _msg('Sin conexión. Intenta de nuevo en unos segundos.');
    }
  }

  void _stopSharing() {
    gps?.cancel();
    if (mounted) setState(() => sharing = false);
  }

  /// Solo conductores: transmite su ubicación a los ciudadanos de la zona.
  Future<void> _toggleShare() async {
    if (sharing) {
      _stopSharing();
      return;
    }
    if (!await ensureLocationPermission()) {
      _msg('Permiso de ubicación denegado');
      return;
    }
    if (!mounted || zoneId == null) return;
    gps = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(distanceFilter: 10),
    ).listen(
      (p) => Realtime.send({
        'type': 'location',
        'zoneId': zoneId,
        'lat': p.latitude,
        'lng': p.longitude,
      }),
      onError: (_) {
        _stopSharing();
        _msg('Se dejó de compartir la ubicación. Revisa el GPS.');
      },
    );
    setState(() => sharing = true);
    Api.startRoute().catchError((_) {}); // push a los ciudadanos de la zona
  }

  @override
  Widget build(BuildContext context) {
    if (zoneId == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Chat')),
        body: Center(
            child: Text(Api.user?.role == 'driver'
                ? 'Un administrador debe asignarte una zona'
                : 'Elige tu zona en Perfil para usar el chat')),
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
        if (_loadFailed)
          ListTile(
            leading: const Icon(Icons.error_outline),
            title: const Text('No se pudieron cargar los mensajes'),
            trailing: TextButton(
              onPressed: () => setState(_loadHistoryIfNeeded),
              child: const Text('Reintentar'),
            ),
          ),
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
