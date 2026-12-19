import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/user_provider.dart';
import '../providers/live_notifications_provider.dart';
import '../../features/subscription/providers/subscription_provider.dart';
import '../../features/users/providers/user_management_provider.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/domain/user_profile.dart';
import '../../features/onboarding/onboarding_provider.dart';
import '../../features/website/presentation/pages/website_shared.dart';
import 'search_overlay.dart';
import 'notifications_overlay.dart';

class ShellLayout extends ConsumerWidget {
  final Widget child;
  final String currentPath;
  final String currentUri;

  const ShellLayout({
    super.key,
    required this.child,
    required this.currentPath,
    this.currentUri = '',
  });

  static const double _desktopBreakpoint = 1024;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final isDesktop = screenWidth >= _desktopBreakpoint;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      drawer: isDesktop
          ? null
          : Drawer(
              width: 260,
              backgroundColor: Colors.white,
              child: SafeArea(
                child: _buildSidebar(context, ref, closeDrawerOnTap: true),
              ),
            ),
      body: Row(
        children: [
          if (isDesktop) _buildSidebar(context, ref, closeDrawerOnTap: false),
          Expanded(
            child: Column(
              children: [
                _buildTopbar(context, ref, showMenuButton: !isDesktop),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(
    BuildContext context,
    WidgetRef ref, {
    required bool closeDrawerOnTap,
  }) {
    return Container(
      width: 256,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Branding
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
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
                const SizedBox(width: 10),
                const Text(
                  'Fintools',
                  style: TextStyle(
                    color: Color(0xFF0F172A),
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 6),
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

          // Scrollable navigation list so short browser heights NEVER overflow!
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionLabel('OVERVIEW'),
                  _SidebarItem(
                    icon: Icons.dashboard_outlined,
                    label: 'Dashboard',
                    route: '/dashboard',
                    currentPath: currentPath,
                    closeDrawer: closeDrawerOnTap,
                  ),
                  const SizedBox(height: 12),
                  _sectionLabel('LEASE ACCOUNTING'),
                  _SidebarItem(
                    icon: Icons.description_outlined,
                    label: 'Lease Contracts',
                    route: '/contracts',
                    currentPath: currentPath,
                    closeDrawer: closeDrawerOnTap,
                  ),
                  _SidebarItem(
                    icon: Icons.table_chart_outlined,
                    label: 'Amortisation Schedules',
                    route: '/amortisation',
                    currentPath: currentPath,
                    closeDrawer: closeDrawerOnTap,
                  ),
                  _SidebarItem(
                    icon: Icons.assessment_outlined,
                    label: 'Disclosures & Reports',
                    route: '/reporting',
                    currentPath: currentPath,
                    closeDrawer: closeDrawerOnTap,
                  ),
                  _SidebarSubmenuGroup(
                    icon: Icons.swap_horiz_outlined,
                    label: 'Transition Tools',
                    basePath: '/transitions',
                    queryKey: 'approach',
                    defaultSubKey: 'c8b2',
                    currentPath: currentPath,
                    currentUri: currentUri,
                    closeDrawer: closeDrawerOnTap,
                    subItems: const [
                      (
                        'c8b2',
                        Icons.auto_fix_high,
                        'First-Time Simple (C8(b)(ii))',
                      ),
                      (
                        'c8b1',
                        Icons.layers_outlined,
                        'Retrospective ROU (C8(b)(i))',
                      ),
                      ('full', Icons.history, 'Full Retrospective (C3)'),
                      (
                        'cutover',
                        Icons.drive_file_move_outline,
                        'Migrate from Excel / Software',
                      ),
                    ],
                  ),
                  _SidebarSubmenuGroup(
                    icon: Icons.account_balance_outlined,
                    label: 'Special Leases',
                    basePath: '/advanced-leases',
                    queryKey: 'tab',
                    defaultSubKey: 'sublease',
                    currentPath: currentPath,
                    currentUri: currentUri,
                    closeDrawer: closeDrawerOnTap,
                    subItems: const [
                      ('sublease', Icons.call_split_rounded, 'Sublease'),
                      ('slb', Icons.swap_horiz_rounded, 'Sale & Leaseback'),
                      (
                        'lessor',
                        Icons.business_center_outlined,
                        'Lessor (Renting Out)',
                      ),
                      (
                        'fx',
                        Icons.currency_exchange_rounded,
                        'Leases FX Conversion',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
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
                              label: 'Platform Admin',
                              route: '/admin',
                              currentPath: currentPath,
                              closeDrawer: closeDrawerOnTap,
                            ),
                          if (isSuperAdmin || isUserAdmin) ...[
                            _SidebarItem(
                              icon: Icons.people_outline,
                              label: 'Users',
                              route: '/users',
                              currentPath: currentPath,
                              closeDrawer: closeDrawerOnTap,
                            ),
                            _SidebarItem(
                              icon: Icons.credit_card_outlined,
                              label: 'Subscription',
                              route: '/subscription',
                              currentPath: currentPath,
                              closeDrawer: closeDrawerOnTap,
                            ),
                          ],
                          _SidebarItem(
                            icon: Icons.settings_outlined,
                            label: 'Settings',
                            route: '/settings',
                            currentPath: currentPath,
                            closeDrawer: closeDrawerOnTap,
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // Bottom user area
          const Divider(color: Color(0xFFE2E8F0), height: 1),
          Padding(
            padding: const EdgeInsets.all(14.0),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 17,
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
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ref.watch(userProfileProvider).fullName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF0F172A),
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Consumer(
                        builder: (context, ref, child) {
                          final authProfile = ref
                              .watch(authProfileProvider)
                              .value;
                          return Text(
                            authProfile?.role.displayName ?? 'Workspace Admin',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 11,
                            ),
                          );
                        },
                      ),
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
                  tooltip: 'Sign Out',
                  onPressed: () {
                    ref.read(authProvider.notifier).signOut();
                    context.go('/login');
                  },
                  icon: const Icon(
                    Icons.logout,
                    color: Color(0xFF94A3B8),
                    size: 19,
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
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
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

  Widget _buildTopbar(
    BuildContext context,
    WidgetRef ref, {
    required bool showMenuButton,
  }) {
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
        pageTitle = 'Disclosures & Reports';
        break;
      case '/transitions':
        if (currentUri.contains('approach=c8b1')) {
          pageTitle = 'Transition — Retrospective ROU (C8(b)(i))';
        } else if (currentUri.contains('approach=full')) {
          pageTitle = 'Transition — Full Retrospective (C3)';
        } else if (currentUri.contains('approach=cutover')) {
          pageTitle = 'Transition — Migrate from Excel / Software';
        } else {
          pageTitle = 'Transition — First-Time Simple (C8(b)(ii))';
        }
        break;
      case '/advanced-leases':
        if (currentUri.contains('tab=slb')) {
          pageTitle = 'Special Leases — Sale & Leaseback';
        } else if (currentUri.contains('tab=lessor')) {
          pageTitle = 'Special Leases — Lessor (Renting Out)';
        } else if (currentUri.contains('tab=fx')) {
          pageTitle = 'Special Leases — Leases FX Conversion';
        } else {
          pageTitle = 'Special Leases — Sublease';
        }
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
      height: 60,
      padding: EdgeInsets.symmetric(horizontal: showMenuButton ? 12 : 28),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        children: [
          if (showMenuButton)
            Builder(
              builder: (ctx) => IconButton(
                tooltip: 'Open Navigation',
                icon: const Icon(Icons.menu, color: Color(0xFF0F172A)),
                onPressed: () => Scaffold.of(ctx).openDrawer(),
              ),
            ),
          Expanded(
            child: Text(
              pageTitle,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Consumer(
            builder: (context, ref, _) {
              final onboarding = ref.watch(onboardingStatusProvider);
              if (onboarding.allComplete) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ActionChip(
                  avatar: const Icon(
                    Icons.rocket_launch_outlined,
                    size: 15,
                    color: Color(0xFF4F46E5),
                  ),
                  label: Text(
                    'Setup ${onboarding.completedCount}/${onboarding.totalCount}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF4338CA),
                    ),
                  ),
                  backgroundColor: const Color(0xFFEEF2FF),
                  side: const BorderSide(color: Color(0xFFC7D2FE)),
                  onPressed: () {
                    ref.read(onboardingProgressProvider.notifier).reopen();
                    context.go('/dashboard');
                  },
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Quick guide & help',
            onPressed: () => _showQuickGuide(context, ref),
            icon: const Icon(
              Icons.help_outline,
              color: Color(0xFF64748B),
              size: 22,
            ),
          ),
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
              final unreadCount = ref.watch(unreadNotificationCountProvider);
              final badgeLabel = unreadCount > 99 ? '99+' : '$unreadCount';

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    tooltip: unreadCount > 0
                        ? 'Notifications ($unreadCount unread)'
                        : 'Notifications',
                    onPressed: () {
                      showDialog(
                        context: context,
                        barrierColor: Colors.transparent,
                        builder: (_) => const NotificationsOverlay(),
                      );
                    },
                    icon: Icon(
                      unreadCount > 0
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_none,
                      color: unreadCount > 0
                          ? const Color(0xFF4F46E5)
                          : const Color(0xFF64748B),
                      size: 22,
                    ),
                  ),
                  if (unreadCount > 0)
                    Positioned(
                      right: 4,
                      top: 5,
                      child: IgnorePointer(
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 18,
                            minHeight: 18,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEF4444),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white, width: 1.5),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            badgeLabel,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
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

  void _showQuickGuide(BuildContext context, WidgetRef ref) {
    const items = [
      (
        Icons.dashboard_outlined,
        'Dashboard',
        '/dashboard',
        'Year-to-date lease expense, cash rent, interest and depreciation, plus upcoming expiries and escalations.',
      ),
      (
        Icons.description_outlined,
        'Lease Contracts',
        '/contracts',
        'Add or import leases. Each lease gets its schedule, Excel working paper, GL journals and maker-checker approval.',
      ),
      (
        Icons.table_chart_outlined,
        'Amortisation Schedules',
        '/amortisation',
        'Period-by-period liability, interest, ROU and depreciation for any lease.',
      ),
      (
        Icons.assessment_outlined,
        'Disclosures & Reports',
        '/reporting',
        'Schedule III ROU roll-forward, liability reconciliation, maturity analysis, deferred tax and period-close locks.',
      ),
      (
        Icons.swap_horiz_outlined,
        'Transition Tools',
        '/transitions',
        'Opening balances when adopting Ind AS 116 / IFRS 16 or migrating from spreadsheets mid-way.',
      ),
      (
        Icons.account_balance_outlined,
        'Special Leases',
        '/advanced-leases?tab=sublease',
        'Subleases, Sale & Leaseback (incl. 2024 amendment), Lessor (renting out), and Leases FX conversion.',
      ),
    ];

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quick guide — where to do what'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Typical monthly close: add new leases → approve them → review schedules → export GL journals → lock the period.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF475569), height: 1.45),
                ),
                const SizedBox(height: 14),
                ...items.map(
                  (i) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Icon(i.$1, color: const Color(0xFF4F46E5)),
                    title: Text(
                      i.$2,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(i.$4),
                    onTap: () {
                      Navigator.pop(ctx);
                      context.go(i.$3);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(onboardingProgressProvider.notifier).reopen();
              Navigator.pop(ctx);
              context.go('/dashboard');
            },
            child: const Text('Show setup checklist'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              showDemoRequestDialog(context, source: 'in_app_help');
            },
            child: const Text('Talk to an expert'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }
}

class _SidebarSubmenuGroup extends StatefulWidget {
  final IconData icon;
  final String label;
  final String basePath;
  final String queryKey;
  final String defaultSubKey;
  final String currentPath;
  final String currentUri;
  final bool closeDrawer;
  final List<(String, IconData, String)> subItems;

  const _SidebarSubmenuGroup({
    required this.icon,
    required this.label,
    required this.basePath,
    required this.queryKey,
    required this.defaultSubKey,
    required this.currentPath,
    required this.currentUri,
    required this.subItems,
    this.closeDrawer = false,
  });

  @override
  State<_SidebarSubmenuGroup> createState() => _SidebarSubmenuGroupState();
}

class _SidebarSubmenuGroupState extends State<_SidebarSubmenuGroup> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.currentPath == widget.basePath;
  }

  @override
  void didUpdateWidget(covariant _SidebarSubmenuGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentPath == widget.basePath && !_expanded) {
      _expanded = true;
    }
  }

  String _activeSubKey() {
    if (widget.currentPath != widget.basePath) return '';
    final uri = Uri.tryParse(widget.currentUri);
    final param = uri?.queryParameters[widget.queryKey];
    if (param != null && widget.subItems.any((e) => e.$1 == param)) {
      return param;
    }
    return widget.defaultSubKey;
  }

  @override
  Widget build(BuildContext context) {
    final isGroupActive = widget.currentPath == widget.basePath;
    final activeKey = _activeSubKey();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          child: InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isGroupActive
                    ? const Color(0xFFEEF2FF)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    widget.icon,
                    color: isGroupActive
                        ? const Color(0xFF4F46E5)
                        : const Color(0xFF64748B),
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isGroupActive
                            ? const Color(0xFF4F46E5)
                            : const Color(0xFF334155),
                        fontWeight: isGroupActive
                            ? FontWeight.w600
                            : FontWeight.w500,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 18,
                    color: isGroupActive
                        ? const Color(0xFF4F46E5)
                        : const Color(0xFF94A3B8),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(left: 22, right: 10, bottom: 4),
            child: Container(
              decoration: const BoxDecoration(
                border: Border(
                  left: BorderSide(color: Color(0xFFE2E8F0), width: 1.5),
                ),
              ),
              child: Column(
                children: widget.subItems.map((item) {
                  final isSubActive = isGroupActive && activeKey == item.$1;
                  return Padding(
                    padding: const EdgeInsets.only(left: 8, top: 2, bottom: 2),
                    child: InkWell(
                      onTap: () {
                        if (widget.closeDrawer) Navigator.of(context).pop();
                        context.go(
                          '${widget.basePath}?${widget.queryKey}=${item.$1}',
                        );
                      },
                      borderRadius: BorderRadius.circular(7),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isSubActive
                              ? const Color(0xFFEEF2FF)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              item.$2,
                              size: 15,
                              color: isSubActive
                                  ? const Color(0xFF4F46E5)
                                  : const Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                item.$3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: isSubActive
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: isSubActive
                                      ? const Color(0xFF4F46E5)
                                      : const Color(0xFF475569),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
      ],
    );
  }
}

class _SidebarItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String route;
  final String currentPath;
  final bool closeDrawer;

  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.route,
    required this.currentPath,
    this.closeDrawer = false,
  });

  @override
  Widget build(BuildContext context) {
    final isActive = currentPath == route;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: InkWell(
        onTap: () {
          if (closeDrawer) Navigator.of(context).pop();
          context.go(route);
        },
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
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isActive
                        ? const Color(0xFF4F46E5)
                        : const Color(0xFF334155),
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
