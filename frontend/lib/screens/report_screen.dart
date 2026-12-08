import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import '../api.dart';
import '../location.dart';
import 'location_picker_screen.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  final desc = TextEditingController();
  XFile? photo;
  double? lat;
  double? lng;
  bool sending = false;
  int _locationRequest = 0; // descarta respuestas de GPS que llegan tarde

  @override
  void dispose() {
    desc.dispose();
    super.dispose();
  }

  Future<void> _takePhoto() async {
    final f = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 60, maxWidth: 1280);
    if (f != null && mounted) setState(() => photo = f);
  }

  Future<void> _locate() async {
    final request = ++_locationRequest;
    try {
      if (!await ensureLocationPermission()) {
        _msg('Permiso de ubicación denegado');
        return;
      }
      final p = await Geolocator.getCurrentPosition();
      if (!mounted || request != _locationRequest) return;
      setState(() {
        lat = p.latitude;
        lng = p.longitude;
      });
    } catch (_) {
      if (request == _locationRequest) {
        _msg('No se pudo obtener tu ubicación. Activa el GPS o marca el punto en el mapa.');
      }
    }
  }

  Future<void> _pickOnMap() async {
    final initial = lat != null && lng != null ? LatLng(lat!, lng!) : null;
    final result = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(builder: (_) => LocationPickerScreen(initial: initial)),
    );
    if (result != null && mounted) {
      _locationRequest++;
      setState(() {
        lat = result.latitude;
        lng = result.longitude;
      });
    }
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _send() async {
    if (desc.text.trim().isEmpty || lat == null || lng == null) {
      _msg('Agrega una descripción y la ubicación');
      return;
    }
    setState(() => sending = true);
    try {
      String? b64;
      if (photo != null) b64 = base64Encode(await File(photo!.path).readAsBytes());
      await Api.createReport(
        description: desc.text.trim(),
        lat: lat!,
        lng: lng!,
        photoBase64: b64,
      );
      if (!mounted) return;
      _locationRequest++;
      desc.clear();
      setState(() {
        photo = null;
        lat = null;
        lng = null;
      });
      _msg('Reporte enviado');
    } catch (e) {
      _msg('$e');
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Reportar residuos')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          TextField(
            controller: desc,
            maxLines: 3,
            decoration: const InputDecoration(
                labelText: 'Describe el residuo', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          if (photo != null) Image.file(File(photo!.path), height: 200),
          OutlinedButton.icon(
              onPressed: _takePhoto,
              icon: const Icon(Icons.camera_alt),
              label: Text(photo == null ? 'Tomar foto' : 'Cambiar foto')),
          OutlinedButton.icon(
              onPressed: _locate,
              icon: const Icon(Icons.my_location),
              label: const Text('Usar mi ubicación actual')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: _pickOnMap,
              icon: const Icon(Icons.map),
              label: const Text('Marcar en el mapa')),
          if (lat != null && lng != null) ...[
            const SizedBox(height: 8),
            Text('Ubicación elegida: ${lat!.toStringAsFixed(5)}, ${lng!.toStringAsFixed(5)}'),
          ],
          const SizedBox(height: 16),
          FilledButton(
              onPressed: sending ? null : _send, child: const Text('Enviar reporte')),
        ]),
      );
}
