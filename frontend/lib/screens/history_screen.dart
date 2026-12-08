import 'dart:async';
import 'package:ecoruta_shared/ecoruta_shared.dart';
import 'package:flutter/material.dart';
import '../api.dart';
import '../realtime.dart';

/// Ciudadano: historial de sus reportes.
/// Conductor: reportes de su zona, con botón para marcar como recogido.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<ReportModel>> future = Api.myReports();
  StreamSubscription? _reportsSub;
  StreamSubscription? _wsSub;
  StreamSubscription? _userSub;
  String? _zoneId = Api.user!.zoneId;

  @override
  void initState() {
    super.initState();
    // La pantalla vive dentro de un IndexedStack y no se reconstruye sola al
    // crear un reporte, así que escuchamos los cambios explícitamente en vez
    // de depender de que el usuario pulse "actualizar".
    _reportsSub = Api.reportsChanged.listen((_) => _reload());
    _wsSub = Realtime.events.listen((e) {
      // 'notification' avisa al autor aunque esté en otra zona que su reporte.
      const refresh = {'report_status', 'notification', 'reconnected'};
      final driver = Api.user?.role == 'driver';
      if (refresh.contains(e['type']) || (driver && e['type'] == 'new_report')) _reload();
    });
    _userSub = Api.userChanged.listen((_) {
      if (Api.user?.zoneId == _zoneId) return;
      _zoneId = Api.user?.zoneId;
      _reload();
    });
  }

  @override
  void dispose() {
    _reportsSub?.cancel();
    _wsSub?.cancel();
    _userSub?.cancel();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    // Con llaves: si el callback de setState devuelve un Future, Flutter lanza un error.
    setState(() {
      future = Api.myReports();
    });
  }

  Future<void> _collect(String id) async {
    try {
      await Api.setStatus(id, 'collected');
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final driver = Api.user!.role == 'driver';
    return Scaffold(
      appBar: AppBar(
        title: Text(driver ? 'Recolección de mi zona' : 'Historial de reportes'),
        actions: [IconButton(onPressed: _reload, icon: const Icon(Icons.refresh))],
      ),
      body: FutureBuilder<List<ReportModel>>(
        future: future,
        builder: (_, snap) {
          // Al recargar se mantiene la lista anterior para no perder el scroll.
          if (snap.connectionState != ConnectionState.done && !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          final list = snap.data!;
          if (list.isEmpty) {
            return Center(
                child: Text(driver && Api.user?.zoneId == null
                    ? 'Un administrador debe asignarte una zona'
                    : 'Sin reportes todavía'));
          }
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final r = list[i];
              final done = r.status == 'collected';
              return ListTile(
                leading: r.photoUrl != null
                    ? Image.network(Api.photoUrl(r.photoUrl!), width: 56, height: 56, fit: BoxFit.cover)
                    : const Icon(Icons.delete_outline),
                title: Text(r.description),
                subtitle: Text(
                    '${done ? 'Recogido' : 'Pendiente'} · ${r.createdAt.toLocal().toString().substring(0, 16)}'),
                trailing: driver && !done
                    ? IconButton(
                        icon: const Icon(Icons.check_circle, color: Colors.green),
                        onPressed: () => _collect(r.id),
                      )
                    : Icon(done ? Icons.check : Icons.hourglass_bottom,
                        color: done ? Colors.green : Colors.orange),
              );
            },
          );
        },
      ),
    );
  }
}
