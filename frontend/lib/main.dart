import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/routes/app_router.dart';
import 'core/theme/app_theme.dart';
import 'firebase_options_stub.dart';

bool _firebaseInitialized = false;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    // Note: The user will need to configure real Firebase options
    // via `flutterfire configure` eventually.
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    _firebaseInitialized = true;
  } catch (e) {
    debugPrint("Firebase initialization error: $e");
    _firebaseInitialized = false;
  }

  if (!_firebaseInitialized) {
    debugPrint(
      'WARNING: Firebase is not explicitly configured or failed to initialize.',
    );
    // Allow the app to run anyway for UI testing
  }

  runApp(const ProviderScope(child: LeaseSaaSApp()));
}

class LeaseSaaSApp extends ConsumerWidget {
  const LeaseSaaSApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'LeaseSaaS Accounting',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system, // Automatically adapts to system preference
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    );
  }
}
