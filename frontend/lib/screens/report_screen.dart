import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import '../api.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  final desc = TextEditingController();
  XFile? photo;
  Position? pos;
  bool sending = false;

  Future<void> _takePhoto() async {
    final f = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 60, maxWidth: 1280);
    if (f != null) setState(() => photo = f);
  }

  Future<void> _locate() async {
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      _msg('Permiso de ubicación denegado');
      return;
    }
    final p = await Geolocator.getCurrentPosition();
    setState(() => pos = p);
  }

  void _msg(String t) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _send() async {
    if (desc.text.trim().isEmpty || pos == null) {
      _msg('Agrega una descripción y tu ubicación');
      return;
    }
    setState(() => sending = true);
    try {
      String? b64;
      if (photo != null) b64 = base64Encode(await File(photo!.path).readAsBytes());
      await Api.createReport(
        description: desc.text.trim(),
        lat: pos!.latitude,
        lng: pos!.longitude,
        photoBase64: b64,
      );
      desc.clear();
      setState(() {
        photo = null;
        pos = null;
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
              label: Text(pos == null
                  ? 'Usar mi ubicación'
                  : '${pos!.latitude.toStringAsFixed(5)}, ${pos!.longitude.toStringAsFixed(5)}')),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: sending ? null : _send, child: const Text('Enviar reporte')),
        ]),
      );
}
