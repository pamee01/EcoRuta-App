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

  @override
  void initState() {
    super.initState();
    // La pantalla vive dentro de un IndexedStack y no se reconstruye sola al
    // crear un reporte, así que escuchamos los cambios explícitamente en vez
    // de depender de que el usuario pulse "actualizar".
    _reportsSub = Api.reportsChanged.listen((_) => _reload());
    _wsSub = Realtime.events.listen((e) {
      if (e['type'] == 'new_report') _reload();
    });
  }

  @override
  void dispose() {
    _reportsSub?.cancel();
    _wsSub?.cancel();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    // Con llaves: si el callback de setState devuelve un Future, Flutter lanza un error.
    setState(() {
      future = Api.myReports();
    });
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
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          final list = snap.data!;
          if (list.isEmpty) return const Center(child: Text('Sin reportes todavía'));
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
                        onPressed: () async {
                          await Api.setStatus(r.id, 'collected');
                          _reload();
                        },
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
