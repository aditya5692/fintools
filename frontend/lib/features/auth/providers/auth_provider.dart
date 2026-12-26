import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../main.dart';
import '../../../core/providers/user_provider.dart';
import '../../../core/storage/web_storage.dart';
import '../domain/user_profile.dart';

const String _kAuthSessionKey = 'fintools_auth_session_v1';
const int _kSessionTtlDays = 30;

class _PersistedSandboxSession {
  final bool loggedIn;
  final String email;
  final String name;
  final Role role;
  final bool rememberMe;
  final DateTime expiresAt;

  const _PersistedSandboxSession({
    required this.loggedIn,
    required this.email,
    required this.name,
    required this.role,
    required this.rememberMe,
    required this.expiresAt,
  });

  static _PersistedSandboxSession? load() {
    try {
      final raw =
          readSessionStorage(_kAuthSessionKey) ??
          readLocalStorage(_kAuthSessionKey);
      if (raw == null || raw.isEmpty) return null;
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final expiresAt = DateTime.tryParse(map['expiresAt']?.toString() ?? '');
      if (expiresAt == null || DateTime.now().isAfter(expiresAt)) {
        removeLocalStorage(_kAuthSessionKey);
        removeSessionStorage(_kAuthSessionKey);
        return null;
      }
      final roleStr = (map['role']?.toString() ?? 'userAdmin').toLowerCase();
      Role parsedRole = Role.userAdmin;
      if (roleStr == 'superadmin') parsedRole = Role.superAdmin;
      if (roleStr == 'reviewer') parsedRole = Role.reviewer;
      if (roleStr == 'editor') parsedRole = Role.editor;
      if (roleStr == 'usertenant' || roleStr == 'viewer' || roleStr == 'auditor') {
        parsedRole = Role.userTenant;
      }
      final session = _PersistedSandboxSession(
        loggedIn: map['loggedIn'] == true,
        email: map['email']?.toString() ?? '',
        name: map['name']?.toString() ?? '',
        role: parsedRole,
        rememberMe: map['rememberMe'] != false,
        expiresAt: expiresAt,
      );
      // Sliding session renewal on every page load so active users are never logged out on refresh
      if (session.loggedIn) {
        save(
          email: session.email,
          name: session.name,
          role: session.role,
          rememberMe: session.rememberMe,
        );
      }
      return session;
    } catch (_) {
      return null;
    }
  }

  static void save({
    required String email,
    required String name,
    required Role role,
    required bool rememberMe,
  }) {
    final expiresAt = DateTime.now().add(
      Duration(days: rememberMe ? _kSessionTtlDays : 1),
    );
    final payload = jsonEncode({
      'loggedIn': true,
      'email': email,
      'name': name,
      'role': role.name,
      'rememberMe': rememberMe,
      'expiresAt': expiresAt.toIso8601String(),
    });
    if (rememberMe) {
      writeLocalStorage(_kAuthSessionKey, payload);
      removeSessionStorage(_kAuthSessionKey);
    } else {
      writeSessionStorage(_kAuthSessionKey, payload);
      removeLocalStorage(_kAuthSessionKey);
    }
  }

  static void clear() {
    removeLocalStorage(_kAuthSessionKey);
    removeSessionStorage(_kAuthSessionKey);
  }
}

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

/// Automatically restored from localStorage (Keep me signed in) or sessionStorage across refreshes.
final isMockLoggedInProvider = StateProvider<bool>((ref) {
  if (isFirebaseConfigured) return false;
  return _PersistedSandboxSession.load()?.loggedIn ?? false;
});
final mockUserEmailProvider = StateProvider<String>(
  (ref) => _PersistedSandboxSession.load()?.email ?? '',
);
final mockUserNameProvider = StateProvider<String>(
  (ref) => _PersistedSandboxSession.load()?.name ?? '',
);
final mockUserRoleProvider = StateProvider<Role>(
  (ref) => _PersistedSandboxSession.load()?.role ?? Role.userAdmin,
);

final authProfileProvider = FutureProvider<AuthUserProfile?>((ref) async {
  final isMock = ref.watch(isMockLoggedInProvider);
  if (isMock && (!kReleaseMode || !isFirebaseConfigured)) {
    final mockEmail = ref.watch(mockUserEmailProvider);
    final mockName = ref.watch(mockUserNameProvider);
    final mockRole = ref.watch(mockUserRoleProvider);
    final effectiveEmail =
        mockEmail.isNotEmpty ? mockEmail : 'finance@yourcompany.com';
    final displayName = mockName.isNotEmpty
        ? mockName
        : (effectiveEmail.contains('@')
              ? effectiveEmail.split('@').first
              : 'Workspace Admin');
    return AuthUserProfile(
      uid: 'sandbox_uid_local',
      email: effectiveEmail,
      name: displayName,
      role: mockRole,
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
    // Fail CLOSED to least-privilege viewer role on Firestore read failure
    return AuthUserProfile(
      uid: user.uid,
      email: user.email ?? '',
      name: user.displayName ?? user.email?.split('@')[0] ?? 'Workspace User',
      role: Role.userTenant,
      tenantId: user.uid,
      lastActive: DateTime.now(),
    );
  }
});

String formatAuthError(Object error) {
  final raw = error.toString();
  if (raw.contains('user-not-found') || raw.contains('invalid-credential')) {
    return 'Incorrect email or password. Please verify your credentials.';
  }
  if (raw.contains('wrong-password')) {
    return 'Incorrect password. Use "Forgot password?" to reset.';
  }
  if (raw.contains('email-already-in-use')) {
    return 'An account with this work email already exists. Try signing in instead.';
  }
  if (raw.contains('weak-password')) {
    return 'Password is too weak. Use at least 8 characters with letters and numbers.';
  }
  if (raw.contains('too-many-requests')) {
    return 'Too many failed sign-in attempts. Please wait a minute and try again.';
  }
  if (raw.contains('network-request-failed')) {
    return 'Network error while contacting authentication server. Check your internet connection.';
  }
  return raw.replaceFirst(RegExp(r'^\[firebase_auth/[^\]]+\]\s*'), '');
}

class AuthNotifier extends StateNotifier<AsyncValue<void>> {
  final Ref _ref;
  AuthNotifier(this._ref) : super(const AsyncData(null));

  Future<void> _applyWebPersistence(bool rememberMe) async {
    if (!kIsWeb || !isFirebaseConfigured) return;
    try {
      await FirebaseAuth.instance.setPersistence(
        rememberMe ? Persistence.LOCAL : Persistence.SESSION,
      );
    } catch (_) {
      // Non-fatal on platforms without web persistence
    }
  }

  Future<void> signInWithEmail(
    String email,
    String password, {
    bool rememberMe = true,
    Role sandboxRole = Role.userAdmin,
  }) async {
    final cleanEmail = email.trim();
    if (!isFirebaseConfigured) {
      final displayName = cleanEmail.contains('@')
          ? cleanEmail.split('@').first
          : 'Workspace Admin';
      _PersistedSandboxSession.save(
        email: cleanEmail,
        name: displayName,
        role: sandboxRole,
        rememberMe: rememberMe,
      );
      _ref.read(mockUserEmailProvider.notifier).state = cleanEmail;
      _ref.read(mockUserNameProvider.notifier).state = displayName;
      _ref.read(mockUserRoleProvider.notifier).state = sandboxRole;
      _ref.read(isMockLoggedInProvider.notifier).state = true;
      if (cleanEmail.isNotEmpty) {
        _ref.read(userProfileProvider.notifier).updateProfile(
          email: cleanEmail,
          fullName: displayName,
        );
      }
      state = const AsyncData(null);
      return;
    }
    state = const AsyncLoading();
    try {
      await _applyWebPersistence(rememberMe);
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      state = const AsyncData(null);
    } catch (e, st) {
      state = AsyncError(formatAuthError(e), st);
    }
  }

  Future<void> signUpWithEmail(
    String email,
    String password, {
    String? fullName,
    String? companyName,
    bool rememberMe = true,
    Role sandboxRole = Role.userAdmin,
  }) async {
    final cleanEmail = email.trim();
    final cleanName = (fullName ?? '').trim().isNotEmpty
        ? fullName!.trim()
        : (cleanEmail.contains('@')
              ? cleanEmail.split('@').first
              : 'Workspace Admin');
    final cleanCompany = (companyName ?? '').trim();

    if (!isFirebaseConfigured) {
      _PersistedSandboxSession.save(
        email: cleanEmail,
        name: cleanName,
        role: sandboxRole,
        rememberMe: rememberMe,
      );
      _ref.read(mockUserEmailProvider.notifier).state = cleanEmail;
      _ref.read(mockUserNameProvider.notifier).state = cleanName;
      _ref.read(mockUserRoleProvider.notifier).state = sandboxRole;
      _ref.read(isMockLoggedInProvider.notifier).state = true;
      _ref.read(userProfileProvider.notifier).updateProfile(
        email: cleanEmail,
        fullName: cleanName,
        companyName: cleanCompany.isNotEmpty ? cleanCompany : null,
      );
      state = const AsyncData(null);
      return;
    }
    state = const AsyncLoading();
    try {
      await _applyWebPersistence(rememberMe);
      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );
      if (cleanName.isNotEmpty) {
        await cred.user?.updateDisplayName(cleanName);
      }
      _ref.read(userProfileProvider.notifier).updateProfile(
        email: cleanEmail,
        fullName: cleanName,
        companyName: cleanCompany.isNotEmpty ? cleanCompany : null,
      );
      state = const AsyncData(null);
    } catch (e, st) {
      state = AsyncError(formatAuthError(e), st);
    }
  }

  Future<String?> signInWithGoogle({bool rememberMe = true}) async {
    if (!isFirebaseConfigured) {
      return 'Google SSO activates automatically once Firebase Auth keys are configured via --dart-define.';
    }
    state = const AsyncLoading();
    try {
      await _applyWebPersistence(rememberMe);
      await FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider());
      state = const AsyncData(null);
      return null;
    } catch (e, st) {
      final msg = formatAuthError(e);
      state = AsyncError(msg, st);
      return msg;
    }
  }

  Future<String?> signInWithMicrosoft({bool rememberMe = true}) async {
    if (!isFirebaseConfigured) {
      return 'Microsoft SSO activates automatically once Firebase Auth & Azure AD are configured.';
    }
    state = const AsyncLoading();
    try {
      await _applyWebPersistence(rememberMe);
      await FirebaseAuth.instance.signInWithPopup(
        OAuthProvider('microsoft.com'),
      );
      state = const AsyncData(null);
      return null;
    } catch (e, st) {
      final msg = formatAuthError(e);
      state = AsyncError(msg, st);
      return msg;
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
      return 'Could not send reset email: ${formatAuthError(e)}';
    }
  }

  Future<void> signOut() async {
    state = const AsyncLoading();
    if (isFirebaseConfigured) {
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {}
    }
    _PersistedSandboxSession.clear();
    // Wipe unscoped workspace keys from localStorage to prevent cross-tenant leakage on shared devices
    const keysToClear = [
      'fintools_indas116_lease_portfolio_v1',
      'fintools_leases_v2',
      'fintools_audit_log_v1',
      'fintools_workspace_users_v1',
      'fintools_security_controls_v1',
      'fintools_period_lock_until',
      'fintools_user_profile_v1',
      'fintools_notifications_v1',
    ];
    for (final k in keysToClear) {
      removeLocalStorage(k);
    }
    _ref.read(isMockLoggedInProvider.notifier).state = false;
    _ref.read(mockUserEmailProvider.notifier).state = '';
    _ref.read(mockUserNameProvider.notifier).state = '';
    _ref.read(mockUserRoleProvider.notifier).state = Role.userAdmin;
    state = const AsyncData(null);
  }
}

final authProvider = StateNotifierProvider<AuthNotifier, AsyncValue<void>>((
  ref,
) {
  return AuthNotifier(ref);
});
