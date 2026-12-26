import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../main.dart';

import '../../features/lease_contracts/presentation/pages/lease_contracts_page.dart';
import '../../features/lease_amortisation/presentation/pages/amortisation_page.dart';
import '../../features/reporting/presentation/pages/reporting_page.dart';
import '../../features/transitions/presentation/pages/transitions_page.dart';
import '../../features/advanced_leases/presentation/pages/advanced_leases_page.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/dashboard/presentation/pages/dashboard_page.dart';
import '../../features/dashboard/presentation/pages/admin_page.dart';
import '../../features/website/presentation/pages/about_page.dart';
import '../../features/website/presentation/pages/contact_page.dart';
import '../../features/website/presentation/pages/landing_page.dart';
import '../../features/website/presentation/pages/pricing_page.dart';
import '../../features/website/presentation/pages/privacy_page.dart';
import '../../features/website/presentation/pages/terms_page.dart';
import '../../features/subscription/presentation/pages/subscription_page.dart';
import '../../features/users/presentation/pages/user_management_page.dart';
import '../../features/settings/presentation/pages/settings_page.dart';
import '../../features/auth/domain/user_profile.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../widgets/shell_layout.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);
final GlobalKey<NavigatorState> _shellNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'shell',
);

/// Notifier that triggers GoRouter redirects without destroying & recreating the GoRouter tree.
class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();

  ref.listen(authStateChangesProvider, (_, _) => refreshNotifier.refresh());
  ref.listen(isMockLoggedInProvider, (_, _) => refreshNotifier.refresh());
  ref.listen(authProfileProvider, (_, _) => refreshNotifier.refresh());
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authStateChangesProvider);
      final isMock = ref.read(isMockLoggedInProvider);
      final hasSyncFirebaseUser =
          isFirebaseConfigured && FirebaseAuth.instance.currentUser != null;
      final isLoggedIn =
          authState.valueOrNull != null || hasSyncFirebaseUser || isMock;
      final isLoggingIn = state.matchedLocation == '/login';
      final isPublic =
          state.matchedLocation == '/' ||
          state.matchedLocation == '/pricing' ||
          state.matchedLocation == '/about' ||
          state.matchedLocation == '/terms' ||
          state.matchedLocation == '/privacy' ||
          state.matchedLocation == '/contact';

      if (!isMock && authState.isLoading) return null;

      if (!isLoggedIn && !isPublic && !isLoggingIn) {
        final next = Uri.encodeComponent(state.uri.toString());
        return '/login?next=$next';
      }

      if (isLoggedIn && (isLoggingIn || state.matchedLocation == '/')) {
        final nextParam = state.uri.queryParameters['next'];
        if (nextParam != null &&
            nextParam.startsWith('/') &&
            !nextParam.startsWith('/login')) {
          return nextParam;
        }
        return '/dashboard';
      }

      // RBAC route guards for sensitive administration panels
      final profile = ref.read(authProfileProvider).valueOrNull;
      if (isLoggedIn && profile != null) {
        if (state.matchedLocation == '/admin' &&
            profile.role != Role.superAdmin) {
          return '/dashboard';
        }
        if ((state.matchedLocation == '/users' ||
                state.matchedLocation == '/subscription') &&
            profile.role != Role.superAdmin &&
            profile.role != Role.userAdmin) {
          return '/dashboard';
        }
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => LandingPage(
          initialSection: state.uri.queryParameters['section'],
        ),
      ),
      GoRoute(
        path: '/pricing',
        builder: (context, state) => const PricingPage(),
      ),
      GoRoute(path: '/about', builder: (context, state) => const AboutPage()),
      GoRoute(path: '/terms', builder: (context, state) => const TermsPage()),
      GoRoute(
        path: '/privacy',
        builder: (context, state) => const PrivacyPage(),
      ),
      GoRoute(
        path: '/contact',
        builder: (context, state) => const ContactPage(),
      ),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),
      ShellRoute(
        navigatorKey: _shellNavigatorKey,
        builder: (context, state, child) {
          return ShellLayout(
            currentPath: state.matchedLocation,
            currentUri: state.uri.toString(),
            child: child,
          );
        },
        routes: [
          GoRoute(
            path: '/dashboard',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: DashboardPage()),
          ),
          GoRoute(
            path: '/contracts',
            pageBuilder: (context, state) => NoTransitionPage(
              child: LeaseContractsPage(
                initialLeaseId: state.uri.queryParameters['leaseId'],
              ),
            ),
          ),
          GoRoute(
            path: '/amortisation',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: AmortisationPage()),
          ),
          GoRoute(
            path: '/reporting',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: ReportingPage()),
          ),
          GoRoute(
            path: '/transitions',
            pageBuilder: (context, state) => NoTransitionPage(
              child: TransitionsPage(
                initialApproach: state.uri.queryParameters['approach'],
              ),
            ),
          ),
          GoRoute(
            path: '/advanced-leases',
            pageBuilder: (context, state) => NoTransitionPage(
              child: AdvancedLeasesPage(
                initialTab: state.uri.queryParameters['tab'],
              ),
            ),
          ),
          GoRoute(
            path: '/admin',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: AdminPage()),
          ),
          GoRoute(
            path: '/subscription',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: SubscriptionPage()),
          ),
          GoRoute(
            path: '/users',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: UserManagementPage()),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => NoTransitionPage(
              child: SettingsPage(
                initialTab: state.uri.queryParameters['tab'],
              ),
            ),
          ),
        ],
      ),
    ],
  );
});
