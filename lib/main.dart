import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:yandex_maps_mapkit/init.dart' as init;

import 'auth_screen.dart';
import 'config.dart';
import 'role_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kMapkitKey.isNotEmpty) {
    await init.initMapkit(apiKey: kMapkitKey);
  }
  if (kSupabaseUrl.isNotEmpty) {
    await Supabase.initialize(url: kSupabaseUrl, anonKey: kSupabaseKey);
  }
  runApp(const TaxiApp());
}

class TaxiApp extends StatelessWidget {
  const TaxiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Такси',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.amber),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.amber,
        brightness: Brightness.dark,
      ),
      themeMode: ThemeMode.system,
      home: const AuthGate(),
    );
  }
}

/// Нет входа -> экран входа. Есть вход -> выбор роли.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    if (kSupabaseUrl.isEmpty) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Не заданы SUPABASE_URL и SUPABASE_ANON_KEY.\n\n'
              'Добавьте их в --dart-define при сборке '
              '(в GitHub Actions — из секретов).',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        final session = Supabase.instance.client.auth.currentSession;
        return session == null ? const LoginScreen() : const RoleScreen();
      },
    );
  }
}
