import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../lease_contracts/data/lease_contract_model.dart';
import '../lease_contracts/providers/lease_contracts_provider.dart';
import '../../core/providers/notifications_provider.dart';
import '../website/presentation/pages/website_shared.dart';
import 'onboarding_provider.dart';
import 'sample_portfolio.dart';

/// Live-synced onboarding checklist that automatically checks off steps
/// as the user completes real work anywhere in the platform.
class GettingStartedCard extends ConsumerStatefulWidget {
  const GettingStartedCard({super.key});

  @override
  ConsumerState<GettingStartedCard> createState() => _GettingStartedCardState();
}

class _GettingStartedCardState extends ConsumerState<GettingStartedCard> {
  bool _loadingSample = false;

  Future<void> _loadSample() async {
    setState(() => _loadingSample = true);
    String msg;
    bool ok = true;
    try {
      msg = await loadSamplePortfolio(ref);
    } catch (_) {
      ok = false;
      msg =
          'Calculation engine is not reachable. Start the backend API and try again.';
    }
    if (!mounted) return;
    setState(() => _loadingSample = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: ok ? const Color(0xFF10B981) : const Color(0xFFDC2626),
      ),
    );
  }

  void _removeSample() {
    final n = removeSamplePortfolio(ref);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Removed $n sample lease(s). Your real leases are untouched.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(onboardingStatusProvider);
    final notifier = ref.read(onboardingProgressProvider.notifier);

    if (status.dismissed) return const SizedBox.shrink();

    // Celebratory audit-ready banner once all 5 milestones are genuinely completed.
    if (status.allComplete) {
      if (status.completionAcknowledged) return const SizedBox.shrink();
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 24),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFA7F3D0)),
        ),
        child: Row(
          children: [
            const Icon(Icons.verified, color: Color(0xFF059669), size: 26),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Workspace setup complete (5/5) — Audit-Ready!',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF065F46),
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Your entity details, lease register, schedules, disclosures, and review controls are active.',
                    style: TextStyle(fontSize: 13, color: Color(0xFF047857)),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: notifier.acknowledgeCompletion,
              child: const Text('Dismiss'),
            ),
          ],
        ),
      );
    }

    final isNarrow = MediaQuery.sizeOf(context).width < 700;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 24),
      padding: EdgeInsets.all(isNarrow ? 16 : 22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFEEF2FF), Color(0xFFF8FAFC)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFC7D2FE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.rocket_launch_outlined,
                color: Color(0xFF4F46E5),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Get audit-ready in 5 steps',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${status.completedCount} of ${status.totalCount} complete · Updates automatically as you work across any page.',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Hide checklist (re-open anytime from top bar)',
                onPressed: notifier.dismiss,
                icon: const Icon(
                  Icons.close,
                  size: 18,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: status.progress,
              minHeight: 6,
              backgroundColor: Colors.white,
              color: const Color(0xFF4F46E5),
            ),
          ),
          const SizedBox(height: 14),
          ...status.steps.map(
            (s) => InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => context.go(s.route),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                child: Row(
                  children: [
                    Icon(
                      s.done
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      size: 20,
                      color: s.done
                          ? const Color(0xFF10B981)
                          : const Color(0xFF94A3B8),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                s.title,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: s.done
                                      ? const Color(0xFF64748B)
                                      : const Color(0xFF0F172A),
                                  decoration: s.done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              if (s.statusHint != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: s.done
                                        ? const Color(0xFFD1FAE5)
                                        : const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    s.statusHint!,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: s.done
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFF92400E),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (!isNarrow || !s.done)
                            Text(
                              s.subtitle,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (s.id == 'icfr' && !s.done)
                      TextButton(
                        onPressed: notifier.markTeamSkipped,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Solo team?',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    const Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: Color(0xFF94A3B8),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (!status.hasSamples)
                ElevatedButton.icon(
                  onPressed: _loadingSample ? null : _loadSample,
                  icon: _loadingSample
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.auto_awesome, size: 16),
                  label: Text(
                    _loadingSample
                        ? 'Computing sample leases...'
                        : 'Try with sample data (3 leases)',
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: _removeSample,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 16),
                  label: const Text('Remove sample data'),
                ),
              OutlinedButton.icon(
                onPressed: () =>
                    showDemoRequestDialog(context, source: 'in_app_onboarding'),
                icon: const Icon(Icons.support_agent, size: 16),
                label: const Text('Book free onboarding call'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Upcoming expiries and rent escalations — the reminders finance teams usually
/// track in a separate calendar or spreadsheet.
class UpcomingLeaseEventsCard extends ConsumerWidget {
  final int? horizonDays;
  const UpcomingLeaseEventsCard({super.key, this.horizonDays});

  static DateTime _addMonths(DateTime d, int months) {
    final y = d.year + ((d.month - 1 + months) ~/ 12);
    final m = ((d.month - 1 + months) % 12) + 1;
    final lastDay = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > lastDay ? lastDay : d.day);
  }

  List<_LeaseEvent> _events(List<LeaseContractModel> portfolio, int effectiveHorizon) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final horizon = today.add(Duration(days: effectiveHorizon));
    final out = <_LeaseEvent>[];

    for (final c in portfolio) {
      if (c.status == 'DRAFT' || c.status == 'TERMINATED') continue;
      final start = c.commencementDate;
      if (start == null) continue;

      final end = _addMonths(start, c.termMonths);
      if (!end.isBefore(today) && !end.isAfter(horizon)) {
        out.add(_LeaseEvent(
          date: end,
          title: c.title,
          label: 'Lease expires — decide renewal / extension',
          icon: Icons.event_busy_outlined,
          color: const Color(0xFFDC2626),
        ));
      }

      final freq = c.escalationFrequencyMonths;
      if (c.escalationRate > 0 && freq > 0) {
        for (var k = 1; k * freq < c.termMonths; k++) {
          final d = _addMonths(start, k * freq);
          if (d.isAfter(horizon)) break;
          if (!d.isBefore(today)) {
            out.add(_LeaseEvent(
              date: d,
              title: c.title,
              label:
                  'Rent escalation +${c.escalationRate.toStringAsFixed(c.escalationRate % 1 == 0 ? 0 : 1)}% — update vendor payments',
              icon: Icons.trending_up,
              color: const Color(0xFFF59E0B),
            ));
            break;
          }
        }
      }
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portfolio = ref.watch(leaseContractsProvider);
    final prefs = ref.watch(notificationPreferencesProvider);
    final effectiveHorizon = horizonDays ?? prefs.upcomingHorizonDays;
    if (portfolio.where((c) => c.status != 'DRAFT').isEmpty) {
      return const SizedBox.shrink();
    }
    final events = _events(portfolio, effectiveHorizon);
    final fmt = DateFormat('dd MMM yyyy');

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.notifications_active_outlined,
                size: 18,
                color: Color(0xFF4F46E5),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Upcoming lease events (next $effectiveHorizon days)',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (events.isEmpty)
            const Text(
              'No expiries or rent escalations due in this window.',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
            )
          else
            ...events.take(6).map(
              (e) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(e.icon, size: 18, color: e.color),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 92,
                      child: Text(
                        fmt.format(e.date),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '${e.title} · ${e.label}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LeaseEvent {
  final DateTime date;
  final String title;
  final String label;
  final IconData icon;
  final Color color;
  const _LeaseEvent({
    required this.date,
    required this.title,
    required this.label,
    required this.icon,
    required this.color,
  });
}
