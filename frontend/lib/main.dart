import 'package:flutter/material.dart';
import 'api.dart';
import 'push.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Push.init();
  runApp(const EcoRutaApp());
}

class EcoRutaApp extends StatelessWidget {
  const EcoRutaApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'EcoRuta',
        debugShowCheckedModeBanner: false,
        scaffoldMessengerKey: Push.messengerKey,
        theme: ThemeData(
          colorSchemeSeed: Colors.green,
          useMaterial3: true,
        ),
        home: const StartScreen(),
      );
}

/// Restaura la sesión y permite reintentar si no hay conexión.
class StartScreen extends StatefulWidget {
  const StartScreen({super.key});
  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  late Future<void> loading = Api.load();

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
        future: loading,
        builder: (_, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          if (snap.hasError) {
            return Scaffold(
              body: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('${snap.error}'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => setState(() {
                      loading = Api.load();
                    }),
                    child: const Text('Reintentar'),
                  ),
                ]),
              ),
            );
          }
          return Api.user == null ? const AuthScreen() : const HomeScreen();
        },
      );
}
