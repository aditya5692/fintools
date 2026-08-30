import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/lease_contracts/presentation/pages/lease_contracts_page.dart';
import '../../features/lease_amortisation/presentation/pages/amortisation_page.dart';
import '../../features/reporting/presentation/pages/reporting_page.dart';
import '../../features/transitions/presentation/pages/transitions_page.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/dashboard/presentation/pages/dashboard_page.dart';
import '../../features/dashboard/presentation/pages/admin_page.dart';
import '../../features/website/presentation/pages/landing_page.dart';
import '../../features/website/presentation/pages/pricing_page.dart';
import '../../features/website/presentation/pages/about_page.dart';
import '../../features/subscription/presentation/pages/subscription_page.dart';
import '../../features/users/presentation/pages/user_management_page.dart';
import '../../features/settings/presentation/pages/settings_page.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../widgets/shell_layout.dart';

final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);
final GlobalKey<NavigatorState> _shellNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'shell',
);

final appRouterProvider = Provider<GoRouter>((ref) {
  final authState = ref.watch(authStateChangesProvider);
  final isMock = ref.watch(isMockLoggedInProvider);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/',
    redirect: (context, state) {
      final isLoggedIn = authState.value != null || isMock;
      final isLoggingIn = state.matchedLocation == '/login';
      final isPublic =
          state.matchedLocation == '/' ||
          state.matchedLocation == '/pricing' ||
          state.matchedLocation == '/about';

      if (!isMock && authState.isLoading) return null;

      if (!isLoggedIn && !isPublic && !isLoggingIn) {
        return '/login';
      }

      if (isLoggedIn && (isLoggingIn || state.matchedLocation == '/')) {
        return '/dashboard';
      }

      return null;
    },
    routes: [
      // Public website routes (no shell)
      GoRoute(path: '/', builder: (context, state) => const LandingPage()),
      GoRoute(
        path: '/pricing',
        builder: (context, state) => const PricingPage(),
      ),
      GoRoute(path: '/about', builder: (context, state) => const AboutPage()),
      GoRoute(path: '/login', builder: (context, state) => const LoginPage()),

      // Authenticated app routes (with shell)
      ShellRoute(
        navigatorKey: _shellNavigatorKey,
        builder: (context, state, child) {
          return ShellLayout(currentPath: state.matchedLocation, child: child);
        },
        routes: [
          GoRoute(
            path: '/dashboard',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: DashboardPage()),
          ),
          // ─── Leasing Module (4 tabs) ───────────────
          GoRoute(
            path: '/contracts',
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: LeaseContractsPage()),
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
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: TransitionsPage()),
          ),
          // ─── Management ────────────────────────────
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
            pageBuilder: (context, state) =>
                const NoTransitionPage(child: SettingsPage()),
          ),
        ],
      ),
    ],
  );
});
