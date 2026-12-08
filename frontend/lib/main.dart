import 'package:flutter/material.dart';
import 'api.dart';
import 'push.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Push.init();
  await Api.load();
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
        home: Api.user == null ? const AuthScreen() : const HomeScreen(),
      );
}
