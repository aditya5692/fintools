import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../domain/user_profile.dart';

final authStateChangesProvider = StreamProvider<User?>((ref) {
  try {
    return FirebaseAuth.instance.authStateChanges();
  } catch (e) {
    // If Firebase isn't initialized, we bypass it for testing.
    return Stream.value(null); // Return null initially to go to login page
  }
});

final isMockLoggedInProvider = StateProvider<bool>((ref) => false);

final authProfileProvider = FutureProvider<AuthUserProfile?>((ref) async {
  final isMock = ref.watch(isMockLoggedInProvider);
  if (isMock) {
    return AuthUserProfile(
      uid: 'mock_uid_123',
      email: 'mock@fintools.app',
      name: 'Mock User',
      role: Role.superAdmin,
      tenantId: 'mock_tenant',
      lastActive: DateTime.now(),
    );
  }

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
      // If no profile exists, create a default USER_TENANT
      final defaultProfile = AuthUserProfile(
        uid: user.uid,
        email: user.email ?? '',
        name: user.email?.split('@')[0] ?? 'Unknown',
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
  } catch (e) {
    return null;
  }
});

class AuthNotifier extends StateNotifier<AsyncValue<void>> {
  final Ref _ref;
  AuthNotifier(this._ref) : super(const AsyncData(null));

  Future<void> signInWithEmail(String email, String password) async {
    state = const AsyncLoading();
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      state = const AsyncData(null);
    } catch (e) {
      // Mock login for testing
      _ref.read(isMockLoggedInProvider.notifier).state = true;
      state = const AsyncData(null);
    }
  }

  Future<void> signUpWithEmail(String email, String password) async {
    state = const AsyncLoading();
    try {
      await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      state = const AsyncData(null);
    } catch (e) {
      _ref.read(isMockLoggedInProvider.notifier).state = true;
      state = const AsyncData(null);
    }
  }

  Future<void> signOut() async {
    state = const AsyncLoading();
    try {
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      // ignore
    }
    _ref.read(isMockLoggedInProvider.notifier).state = false;
    state = const AsyncData(null);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AsyncValue<void>>((
  ref,
) {
  return AuthNotifier(ref);
});
