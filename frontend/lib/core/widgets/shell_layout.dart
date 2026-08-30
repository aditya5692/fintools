import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/user_provider.dart';
import '../providers/notifications_provider.dart';
import '../../features/subscription/providers/subscription_provider.dart';
import '../../features/users/providers/user_management_provider.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/domain/user_profile.dart';
import 'search_overlay.dart';
import 'notifications_overlay.dart';

class ShellLayout extends ConsumerWidget {
  final Widget child;
  final String currentPath;

  const ShellLayout({
    super.key,
    required this.child,
    required this.currentPath,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Row(
        children: [
          _buildSidebar(context, ref),
          Expanded(
            child: Column(
              children: [
                _buildTopbar(context, ref),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(BuildContext context, WidgetRef ref) {
    return Container(
      width: 260,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Branding
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF4F46E5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.auto_graph,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                const Text(
                  'Fintools',
                  style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Consumer(
                    builder: (context, ref, child) {
                      final subTier = ref
                          .watch(subscriptionProvider)
                          .valueOrNull
                          ?.currentPlan
                          .name
                          .toUpperCase();
                      if (subTier == null) return const SizedBox.shrink();
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withAlpha(30),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: const Color(0xFFF59E0B).withAlpha(100),
                          ),
                        ),
                        child: Text(
                          subTier,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFD97706),
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          const SizedBox(height: 16),

          // ANALYTICS
          _sectionLabel('ANALYTICS'),
          _SidebarItem(
            icon: Icons.dashboard_outlined,
            label: 'Dashboard',
            route: '/dashboard',
            currentPath: currentPath,
          ),

          const SizedBox(height: 16),
          _sectionLabel('LEASING'),
          _SidebarItem(
            icon: Icons.description_outlined,
            label: 'Lease Contracts',
            route: '/contracts',
            currentPath: currentPath,
          ),
          _SidebarItem(
            icon: Icons.table_chart_outlined,
            label: 'Amortisation',
            route: '/amortisation',
            currentPath: currentPath,
          ),
          _SidebarItem(
            icon: Icons.assessment_outlined,
            label: 'Reportings',
            route: '/reporting',
            currentPath: currentPath,
          ),
          _SidebarItem(
            icon: Icons.swap_horiz_outlined,
            label: 'IndAS/IFRS Transitions',
            route: '/transitions',
            currentPath: currentPath,
          ),

          const SizedBox(height: 16),
          _sectionLabel('MANAGEMENT'),
          Consumer(
            builder: (context, ref, child) {
              final authProfile = ref.watch(authProfileProvider).value;
              final isSuperAdmin = authProfile?.role == Role.superAdmin;
              final isUserAdmin = authProfile?.role == Role.userAdmin;

              return Column(
                children: [
                  if (isSuperAdmin)
                    _SidebarItem(
                      icon: Icons.business_outlined,
                      label: 'Tenants & MRR',
                      route: '/admin',
                      currentPath: currentPath,
                    ),
                  if (isSuperAdmin || isUserAdmin) ...[
                    _SidebarItem(
                      icon: Icons.people_outline,
                      label: 'Users',
                      route: '/users',
                      currentPath: currentPath,
                    ),
                    _SidebarItem(
                      icon: Icons.credit_card_outlined,
                      label: 'Subscription',
                      route: '/subscription',
                      currentPath: currentPath,
                    ),
                  ],
                  _SidebarItem(
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    route: '/settings',
                    currentPath: currentPath,
                  ),
                ],
              );
            },
          ),

          const Spacer(),

          // Bottom user area
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: const Color(0xFF4F46E5),
                  child: Text(
                    ref.watch(userProfileProvider).fullName.isNotEmpty
                        ? ref
                              .watch(userProfileProvider)
                              .fullName
                              .substring(0, 1)
                        : 'U',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ref.watch(userProfileProvider).fullName,
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      Consumer(
                        builder: (context, ref, child) {
                          final authProfile = ref
                              .watch(authProfileProvider)
                              .value;
                          return Text(
                            authProfile?.role.displayName ?? 'Loading...',
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 12,
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 2),
                      Consumer(
                        builder: (context, ref, child) {
                          final users =
                              ref.watch(usersStreamProvider).value?.length ?? 0;
                          final limit =
                              ref
                                  .watch(subscriptionProvider)
                                  .valueOrNull
                                  ?.usersLimit ??
                              9999;
                          final displayLimit = limit >= 9999 ? '∞' : '$limit';
                          return Text(
                            '$users / $displayLimit seats used',
                            style: const TextStyle(
                              color: Color(0xFF10B981),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () {
                    ref.read(authProvider.notifier).signOut();
                    context.go('/login');
                  },
                  icon: const Icon(
                    Icons.logout,
                    color: Color(0xFF94A3B8),
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFF94A3B8),
          fontSize: 11,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _buildTopbar(BuildContext context, WidgetRef ref) {
    String pageTitle;
    switch (currentPath) {
      case '/dashboard':
        pageTitle = 'Dashboard';
        break;
      case '/contracts':
        pageTitle = 'Lease Contracts';
        break;
      case '/amortisation':
        pageTitle = 'Lease Amortisation';
        break;
      case '/reporting':
        pageTitle = 'Reportings';
        break;
      case '/transitions':
        pageTitle = 'IndAS / IFRS Transitions';
        break;
      case '/wizard':
        pageTitle = 'Lease Initialization (Legacy)';
        break;
      case '/admin':
        pageTitle = 'Admin Panel';
        break;
      case '/users':
        pageTitle = 'User Management';
        break;
      case '/subscription':
        pageTitle = 'Subscription';
        break;
      case '/settings':
        pageTitle = 'Settings';
        break;
      default:
        pageTitle = 'Fintools';
    }

    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 32),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          Text(
            pageTitle,
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontSize: 18,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          IconButton(
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => const SearchOverlay(),
              );
            },
            icon: const Icon(Icons.search, color: Color(0xFF64748B), size: 22),
          ),
          Consumer(
            builder: (context, ref, child) {
              final unreadCount = ref
                  .watch(notificationsProvider)
                  .where((n) => !n.isRead)
                  .length;

              return Stack(
                children: [
                  IconButton(
                    onPressed: () {
                      showDialog(
                        context: context,
                        barrierColor: Colors.transparent, // Clean overlay look
                        builder: (_) => const NotificationsOverlay(),
                      );
                    },
                    icon: const Icon(
                      Icons.notifications_none,
                      color: Color(0xFF64748B),
                      size: 22,
                    ),
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF4444),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          unreadCount.toString(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String route;
  final String currentPath;

  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.route,
    required this.currentPath,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = currentPath == route;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: InkWell(
        onTap: () => context.go(route),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isActive ? const Color(0xFFEEF2FF) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                color: isActive
                    ? const Color(0xFF4F46E5)
                    : const Color(0xFF64748B),
                size: 20,
              ),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  color: isActive
                      ? const Color(0xFF4F46E5)
                      : const Color(0xFF334155),
                  fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
