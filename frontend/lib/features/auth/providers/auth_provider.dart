import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../main.dart';
import '../../../core/providers/user_provider.dart';
import '../domain/user_profile.dart';

final authStateChangesProvider = StreamProvider<User?>((ref) {
  if (!isFirebaseConfigured) {
    return Stream.value(null);
  }
  try {
    return FirebaseAuth.instance.authStateChanges();
  } catch (_) {
    return Stream.value(null);
  }
});

final isMockLoggedInProvider = StateProvider<bool>((ref) => false);
final mockUserEmailProvider = StateProvider<String>((ref) => '');

final authProfileProvider = FutureProvider<AuthUserProfile?>((ref) async {
  final isMock = ref.watch(isMockLoggedInProvider);
  if (isMock && (!kReleaseMode || !isFirebaseConfigured)) {
    final mockEmail = ref.watch(mockUserEmailProvider);
    final effectiveEmail =
        mockEmail.isNotEmpty ? mockEmail : 'demo@fintools.in';
    final displayName = effectiveEmail.contains('@')
        ? effectiveEmail.split('@').first
        : 'Workspace Admin';
    return AuthUserProfile(
      uid: 'sandbox_uid_local',
      email: effectiveEmail,
      name: displayName,
      role: Role.userAdmin,
      tenantId: 'default-tenant',
      lastActive: DateTime.now(),
    );
  }

  if (!isFirebaseConfigured) return null;

  final user = ref.watch(authStateChangesProvider).value;
  if (user == null) return null;

  try {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();

    if (doc.exists && doc.data() != null) {
      return AuthUserProfile.fromMap(doc.data()!, user.uid);
    } else {
      final defaultProfile = AuthUserProfile(
        uid: user.uid,
        email: user.email ?? '',
        name: user.displayName ?? user.email?.split('@')[0] ?? 'Workspace Admin',
        role: Role.userAdmin,
        tenantId: user.uid,
        lastActive: DateTime.now(),
      );

      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .set(defaultProfile.toMap());

      return defaultProfile;
    }
  } catch (_) {
    return AuthUserProfile(
      uid: user.uid,
      email: user.email ?? '',
      name: user.displayName ?? user.email?.split('@')[0] ?? 'Workspace Admin',
      role: Role.userAdmin,
      tenantId: user.uid,
      lastActive: DateTime.now(),
    );
  }
});

class AuthNotifier extends StateNotifier<AsyncValue<void>> {
  final Ref _ref;
  AuthNotifier(this._ref) : super(const AsyncData(null));

  Future<void> signInWithEmail(String email, String password) async {
    final cleanEmail = email.trim();
    if (!isFirebaseConfigured) {
      _ref.read(mockUserEmailProvider.notifier).state = cleanEmail;
      _ref.read(isMockLoggedInProvider.notifier).state = true;
      if (cleanEmail.isNotEmpty) {
        _ref.read(userProfileProvider.notifier).updateProfile(
          email: cleanEmail,
          fullName: cleanEmail.split('@').first,
        );
      }
      state = const AsyncData(null);
      return;
    }
    state = const AsyncLoading();
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      state = const AsyncData(null);
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  Future<void> signUpWithEmail(String email, String password) async {
    final cleanEmail = email.trim();
    if (!isFirebaseConfigured) {
      _ref.read(mockUserEmailProvider.notifier).state = cleanEmail;
      _ref.read(isMockLoggedInProvider.notifier).state = true;
      if (cleanEmail.isNotEmpty) {
        _ref.read(userProfileProvider.notifier).updateProfile(
          email: cleanEmail,
          fullName: cleanEmail.split('@').first,
        );
      }
      state = const AsyncData(null);
      return;
    }
    state = const AsyncLoading();
    try {
      await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      state = const AsyncData(null);
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }

  Future<String?> signInWithGoogle() async {
    if (!isFirebaseConfigured) {
      return 'Google SSO activates automatically once Firebase Auth keys are configured via --dart-define.';
    }
    state = const AsyncLoading();
    try {
      await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
      state = const AsyncData(null);
      return null;
    } catch (e, st) {
      state = AsyncError(e, st);
      return e.toString();
    }
  }

  Future<String?> signInWithMicrosoft() async {
    if (!isFirebaseConfigured) {
      return 'Microsoft SSO activates automatically once Firebase Auth & Azure AD are configured.';
    }
    state = const AsyncLoading();
    try {
      await FirebaseAuth.instance.signInWithPopup(
        OAuthProvider('microsoft.com'),
      );
      state = const AsyncData(null);
      return null;
    } catch (e, st) {
      state = AsyncError(e, st);
      return e.toString();
    }
  }

  Future<String> sendPasswordReset(String email) async {
    final cleanEmail = email.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      return 'Please enter a valid work email address.';
    }
    if (!isFirebaseConfigured) {
      return 'Running in local sandbox mode — password reset emails send automatically once Firebase Auth is connected.';
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: cleanEmail);
      return 'Password reset link sent to $cleanEmail. Check your inbox.';
    } catch (e) {
      return 'Could not send reset email: $e';
    }
  }

  Future<void> signOut() async {
    state = const AsyncLoading();
    if (isFirebaseConfigured) {
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
    }
    _ref.read(isMockLoggedInProvider.notifier).state = false;
    _ref.read(mockUserEmailProvider.notifier).state = '';
    state = const AsyncData(null);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AsyncValue<void>>((
  ref,
) {
  return AuthNotifier(ref);
});
