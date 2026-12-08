import 'package:flutter/material.dart';
import '../api.dart';
import 'home_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool register = false;
  bool loading = false;
  String role = 'citizen';
  final cedula = TextEditingController();
  final name = TextEditingController();
  final email = TextEditingController();
  final pass = TextEditingController();
  final driverCode = TextEditingController();

  @override
  void dispose() {
    for (final c in [cedula, name, email, pass, driverCode]) {
      c.dispose();
    }
    super.dispose();
  }

  void _msg(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _submit() async {
    final asDriver = register && role == 'driver';
    if (asDriver && driverCode.text.trim().isEmpty) {
      _msg('Escribe el código de conductor');
      return;
    }
    setState(() => loading = true);
    try {
      if (register) {
        await Api.register({
          'cedula': cedula.text,
          'name': name.text,
          'email': email.text,
          'password': pass.text,
          'role': role,
          if (asDriver) 'driverCode': driverCode.text.trim(),
        });
      } else {
        await Api.login(email.text, pass.text);
      }
      if (!mounted) return;
      Navigator.pushReplacement(
          context, MaterialPageRoute(builder: (_) => const HomeScreen()));
    } catch (e) {
      _msg('$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Icon(Icons.recycling, size: 72, color: Colors.green),
                const Text('EcoRuta',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                const SizedBox(height: 24),
                if (register) ...[
                  TextField(
                    controller: cedula,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Cédula (11 dígitos)',
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                        labelText: 'Nombre completo', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      labelText: 'Correo', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: pass,
                  obscureText: true,
                  decoration: const InputDecoration(
                      labelText: 'Contraseña', border: OutlineInputBorder()),
                ),
                if (register) ...[
                  const SizedBox(height: 12),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'citizen', label: Text('Ciudadano')),
                      ButtonSegment(value: 'driver', label: Text('Conductor')),
                    ],
                    selected: {role},
                    onSelectionChanged: (s) => setState(() => role = s.first),
                  ),
                  if (role == 'driver') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: driverCode,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                          labelText: 'Código de conductor', border: OutlineInputBorder()),
                    ),
                  ],
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: loading ? null : _submit,
                    child: Text(register ? 'Crear cuenta' : 'Entrar'),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => register = !register),
                  child: Text(register
                      ? 'Ya tengo cuenta'
                      : 'No tengo cuenta, registrarme'),
                ),
              ]),
            ),
          ),
        ),
      );
}
