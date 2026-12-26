import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/routes/app_router.dart';
import 'core/theme/app_theme.dart';
import 'firebase_options_stub.dart';

bool _firebaseInitialized = false;

/// True only when real Firebase credentials (not placeholder stubs) are configured and initialized.
bool get isFirebaseConfigured => _firebaseInitialized;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final options = DefaultFirebaseOptions.currentPlatform;
  final hasRealConfig =
      options.apiKey.isNotEmpty &&
      !options.apiKey.startsWith('REPLACE_WITH_') &&
      !options.projectId.startsWith('REPLACE_WITH_');

  if (hasRealConfig) {
    try {
      await Firebase.initializeApp(options: options);
      _firebaseInitialized = true;
      // Wait for Firebase Auth to restore any existing IndexedDB/localStorage session
      // BEFORE GoRouter runs its initial redirect — prevents logout flicker on page refresh.
      try {
        await FirebaseAuth.instance
            .authStateChanges()
            .first
            .timeout(const Duration(seconds: 2));
      } catch (_) {}
    } catch (e) {
      debugPrint('Firebase initialization error: $e');
      _firebaseInitialized = false;
    }
  } else {
    debugPrint(
      'Firebase stub detected — running in local workspace mode with browser session retention.',
    );
  }

  runApp(const ProviderScope(child: LeaseSaaSApp()));
}

class LeaseSaaSApp extends ConsumerWidget {
  const LeaseSaaSApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'Fintools — Ind AS 116 / IFRS 16 / Ind AS 118',
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.light,
      routerConfig: router,
      debugShowCheckedModeBanner: false,
    );
  }
}
