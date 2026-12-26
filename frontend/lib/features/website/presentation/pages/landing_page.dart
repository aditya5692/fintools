import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../widgets/user_journey_section.dart';
import 'website_shared.dart';

class LandingPage extends StatefulWidget {
  final String? initialSection;
  const LandingPage({super.key, this.initialSection});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  final GlobalKey _userJourneyKey = GlobalKey();
  // Interactive Hero Ind AS 116 / IFRS 16 Quick Calculator State
  double _monthlyRent = 250000; // ₹2.5L/month
  int _termYears = 5;
  double _ibrPercent = 9.5;
  bool _payAtBeginning = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialSection == 'journey') {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToUserJourney());
    }
  }

  void _scrollToUserJourney() {
    final ctx = _userJourneyKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeOutCubic,
      );
    }
  }

  final _inrFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  Map<String, double> _computeQuickIndAs116() {
    final months = _termYears * 12;
    // Exact monthly effective rate: (1 + IBR)^(1/12) - 1
    final r = math.pow(1 + (_ibrPercent / 100.0), 1 / 12.0) - 1.0;

    // Para 26: Beginning-of-period Month-1 payment is paid at commencement
    // (excluded from initial lease liability, added to initial ROU asset)
    double pvLiability = 0.0;
    for (int m = 1; m <= months; m++) {
      if (_payAtBeginning && m == 1) continue;
      final discountExponent = _payAtBeginning ? (m - 1) : m;
      pvLiability += _monthlyRent / math.pow(1 + r, discountExponent);
    }

    final commencementPayment = _payAtBeginning ? _monthlyRent : 0.0;
    final initialRou = pvLiability + commencementPayment;

    // Year-1 simulation (12 months)
    double bal = pvLiability;
    double year1Interest = 0.0;
    for (int m = 1; m <= 12 && m <= months; m++) {
      if (_payAtBeginning) {
        if (m > 1) {
          final interest = bal * r;
          year1Interest += interest;
          bal = math.max(0.0, bal + interest - _monthlyRent);
        }
      } else {
        final interest = bal * r;
        year1Interest += interest;
        bal = math.max(0.0, bal + interest - _monthlyRent);
      }
    }
    final year1Dep = initialRou / _termYears;
    final year1CashRent = _monthlyRent * 12;

    return {
      'liability': pvLiability,
      'rou': initialRou,
      'day1Cash': commencementPayment,
      'year1Interest': year1Interest,
      'year1Dep': year1Dep,
      'year1TotalExpense': year1Interest + year1Dep,
      'ebitdaUplift': year1CashRent,
    };
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 600 ? 18.0 : (width < 1100 ? 32.0 : 64.0);

    return Scaffold(
      backgroundColor: Colors.white,
      body: SingleChildScrollView(
        child: Column(
          children: [
            WebsiteNavBar(
              activeRoute: '/',
              onUserJourneyTap: _scrollToUserJourney,
            ),
            _buildHeroSection(context, width, hPad),
            _buildStandardsStrip(hPad),
            _buildIndAs118CampaignSection(context, width, hPad),
            _buildHowItWorks(hPad),
            UserJourneySection(key: _userJourneyKey),
            _buildCapabilitiesSection(hPad),
            _buildComparisonSection(hPad),
            _buildAudienceSection(hPad),
            _buildScaleSection(context, hPad),
            _buildTrustSection(hPad),
            _buildBottomCTA(context, hPad),
            const WebsiteFooter(),
          ],
        ),
      ),
    );
  }

  // ── 1. HERO + LIVE INTERACTIVE IND AS 116 CALCULATOR ───────────────────────

  Widget _buildHeroSection(BuildContext context, double width, double hPad) {
    final isWide = width >= 980;
    final calc = _computeQuickIndAs116();

    final leftCopy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFFEEF2FF),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFC7D2FE)),
          ),
          child: const Text(
            'IND AS 116 · IFRS 16 · IND AS 118 / IFRS 18 READY · SCHEDULE III',
            style: TextStyle(
              color: Color(0xFF4338CA),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'Replace Fragile Lease Spreadsheets With an Audit-Grade Ind AS 116 Engine.',
          style: TextStyle(
            fontSize: width < 600 ? 30 : 44,
            fontWeight: FontWeight.w800,
            color: const Color(0xFF0F172A),
            height: 1.12,
            letterSpacing: -1.0,
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Compute exact ROU assets, compound-IBR schedules, lease modifications, Schedule III asset-class roll-forwards, Ind AS 12 Gross DTA/DTL, and balanced Tally/SAP/Zoho journal vouchers with GST & TDS 194-I — in minutes, not weeks.',
          style: TextStyle(
            fontSize: 16.5,
            color: Color(0xFF475569),
            height: 1.6,
          ),
        ),
        const SizedBox(height: 28),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            ElevatedButton.icon(
              onPressed: () => context.go('/login'),
              icon: const Icon(Icons.rocket_launch_outlined, size: 18),
              label: const Text('Launch Interactive Workspace'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () =>
                  showDemoRequestDialog(context, source: 'hero_cta'),
              icon: const Icon(Icons.calendar_today_outlined, size: 16),
              label: const Text('Book 15-Min CA Walkthrough'),
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 16,
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: _scrollToUserJourney,
              icon: const Icon(Icons.menu_book_outlined, size: 17),
              label: const Text('Read User Journey Guide'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF4F46E5),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 16,
                ),
                textStyle: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            _HeroCheck('Compound monthly IBR math'),
            _HeroCheck('Formula-linked Excel working papers'),
            _HeroCheck('Maker-Checker ICFR period locks'),
          ],
        ),
        const SizedBox(height: 14),
        const Text(
          '14-day free trial on every plan · No credit card · First lease in under 10 minutes',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF4F46E5),
          ),
        ),
      ],
    );

    final rightCalculator = Container(
      padding: EdgeInsets.all(width < 600 ? 18 : 24),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4F46E5).withAlpha(32),
            blurRadius: 36,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.calculate_outlined,
                        color: Color(0xFF818CF8), size: 18),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'TRY IT LIVE · 10-SECOND IND AS 116 SIMULATOR',
                        style: TextStyle(
                          color: Color(0xFFA5B4FC),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.6,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withAlpha(35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'LIVE MATH',
                  style: TextStyle(
                    color: Color(0xFF34D399),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Quick Rent Presets
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [100000.0, 250000.0, 500000.0, 1000000.0].map((rent) {
              final selected = (_monthlyRent - rent).abs() < 1;
              final label = rent >= 1000000
                  ? '₹10L/mo'
                  : '₹${(rent / 100000).toStringAsFixed(rent == 250000 ? 1 : 0)}L/mo';
              return InkWell(
                onTap: () => setState(() => _monthlyRent = rent),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFF4F46E5)
                        : Colors.white.withAlpha(14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected
                          ? const Color(0xFF818CF8)
                          : Colors.white.withAlpha(24),
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: selected ? Colors.white : const Color(0xFFCBD5E1),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // Sliders: Term & IBR
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lease Term: $_termYears yrs (${_termYears * 12} mos)',
                      style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontSize: 12,
                      ),
                    ),
                    Slider(
                      value: _termYears.toDouble(),
                      min: 1,
                      max: 10,
                      divisions: 9,
                      activeColor: const Color(0xFF818CF8),
                      onChanged: (v) =>
                          setState(() => _termYears = v.round()),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Annual IBR: ${_ibrPercent.toStringAsFixed(1)}%',
                      style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontSize: 12,
                      ),
                    ),
                    Slider(
                      value: _ibrPercent,
                      min: 6.0,
                      max: 15.0,
                      divisions: 18,
                      activeColor: const Color(0xFF34D399),
                      onChanged: (v) => setState(() => _ibrPercent = v),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Payment Timing Toggle
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Payment Timing (Para 26):',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
              ),
              ChoiceChip(
                label: const Text('Beginning', style: TextStyle(fontSize: 11)),
                selected: _payAtBeginning,
                onSelected: (_) => setState(() => _payAtBeginning = true),
                visualDensity: VisualDensity.compact,
              ),
              ChoiceChip(
                label: const Text('End', style: TextStyle(fontSize: 11)),
                selected: !_payAtBeginning,
                onSelected: (_) => setState(() => _payAtBeginning = false),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Computed KPI Grid
          ResponsiveGrid(
            minItemWidth: 145,
            spacing: 10,
            runSpacing: 10,
            children: [
              _calcTile(
                'Initial ROU Asset',
                _inrFmt.format(calc['rou']),
                const Color(0xFF818CF8),
              ),
              _calcTile(
                'Initial Lease Liability',
                _inrFmt.format(calc['liability']),
                const Color(0xFF38BDF8),
              ),
              _calcTile(
                'Year-1 P&L (Dep + Int)',
                '${_inrFmt.format(calc['year1Dep'])} + ${_inrFmt.format(calc['year1Interest'])}',
                const Color(0xFFFBBF24),
              ),
              _calcTile(
                'Year-1 EBITDA Uplift',
                '+${_inrFmt.format(calc['ebitdaUplift'])}',
                const Color(0xFF34D399),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Live Balanced Day-1 Journal Voucher
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withAlpha(10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withAlpha(20)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'AUTO-BALANCED DAY-1 COMMENCEMENT JOURNAL',
                  style: TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 8),
                _jeRow('Dr  Right-of-Use (ROU) Asset', _inrFmt.format(calc['rou']), true),
                _jeRow(
                  'Cr  Lease Liability (PV of Future Rent)',
                  _inrFmt.format(calc['liability']),
                  false,
                ),
                if ((calc['day1Cash'] ?? 0) > 0)
                  _jeRow(
                    'Cr  Bank / Cash (Month-1 Advance, Para 26)',
                    _inrFmt.format(calc['day1Cash']),
                    false,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => context.go('/login'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF4F46E5),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
              child: const Text(
                'Generate Full Schedule & Excel Working Paper →',
              ),
            ),
          ),
        ],
      ),
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: width < 600 ? 36 : 64),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFF8FAFC), Colors.white],
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 11, child: leftCopy),
                    const SizedBox(width: 44),
                    Expanded(flex: 10, child: rightCalculator),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    leftCopy,
                    const SizedBox(height: 32),
                    rightCalculator,
                  ],
                ),
        ),
      ),
    );
  }

  Widget _calcTile(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withAlpha(20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: accent,
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _jeRow(String account, String amount, bool isDebit) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              account,
              style: TextStyle(
                color: isDebit
                    ? const Color(0xFFE2E8F0)
                    : const Color(0xFF94A3B8),
                fontSize: 12,
                fontFamily: 'monospace',
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            amount,
            style: TextStyle(
              color: isDebit ? const Color(0xFF34D399) : const Color(0xFFCBD5E1),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
            ),
          ),
        ],
      ),
    );
  }

  // ── 2. VERIFIABLE TECHNICAL STANDARDS STRIP ────────────────────────────────

  Widget _buildStandardsStrip(double hPad) {
    const badges = [
      'Ind AS 116 & IFRS 16',
      'Ind AS 118 & IFRS 18 Ready',
      'Audited MPM EBITDA Bridge',
      'Schedule III Asset-Class ROU',
      'Ind AS 7.44A Liability Recon',
      'Ind AS 12 Gross DTA / DTL',
      'Ind AS 109 Security Deposits',
      'Ind AS 37 Restoration ARO',
      '2024 Para 102A SLB Amendment',
      'Ind AS 21 Multi-Currency FX',
      'GST & TDS Section 194-I JEs',
    ];

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: BrandColors.surface,
        border: Border(
          top: BorderSide(color: BrandColors.border),
          bottom: BorderSide(color: BrandColors.border),
        ),
      ),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            children: [
              const Text(
                'ENGINEERED AROUND VERIFIABLE INDIAN & GLOBAL ACCOUNTING STANDARDS',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: BrandColors.textMuted,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: badges
                    .map(
                      (b) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: BrandColors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: BrandColors.border),
                        ),
                        child: Text(
                          b,
                          style: const TextStyle(
                            color: BrandColors.textBody,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 2B. IND AS 118 / IFRS 18 READINESS CAMPAIGN BANNER ────────────────────

  Widget _buildIndAs118CampaignSection(
    BuildContext context,
    double width,
    double hPad,
  ) {
    const pillars = [
      (
        Icons.category_outlined,
        'Operating vs. Financing P&L Tagging',
        'Automatically maps ROU depreciation, exempt rent, and mod/term P&L to Operating while isolating Lease Liability interest & FX in Financing — ready for retrospective FY 2026–27 comparatives.',
      ),
      (
        Icons.analytics_outlined,
        'Audited MPM / Pre-Ind AS 116 EBITDA Bridge',
        'Generates the single mandatory Para 121–125 footnote reconciling Operating Profit to Pre-Ind AS 116 EBITDA with exact Para 123(c) income tax effects.',
      ),
      (
        Icons.account_balance_wallet_outlined,
        'Amended Ind AS 7 & Sublease Mismatch Guard',
        'Enforces Operating Profit cash-flow starts, mandatory Financing classification for Lease Interest Paid, and warns intermediate lessors on B58 sublease presentation mismatches.',
      ),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 56),
      decoration: const BoxDecoration(
        gradient: BrandColors.heroDarkGradient,
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: BrandColors.indigo.withAlpha(65),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: BrandColors.indigoLight.withAlpha(130),
                      ),
                    ),
                    child: const Text(
                      'NEW · IFRS 18 (JAN 2027) & IND AS 118 (APR 2027 · FY 26–27 COMPARATIVES)',
                      style: TextStyle(
                        color: Color(0xFFC7D2FE),
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/contact'),
                    icon: const Icon(
                      Icons.arrow_forward,
                      size: 16,
                      color: BrandColors.emeraldMint,
                    ),
                    label: const Text(
                      'Book Ind AS 118 Readiness Walkthrough',
                      style: TextStyle(
                        color: BrandColors.emeraldMint,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Already Built for Ind AS 118 & IFRS 18 — So FY 2026–27 Comparatives Are Audit-Ready Today.',
                style: TextStyle(
                  fontSize: width < 600 ? 24 : 30,
                  fontWeight: FontWeight.w800,
                  color: BrandColors.white,
                  height: 1.2,
                  letterSpacing: -0.5,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Ind AS 118 replaces Ind AS 1 from April 1, 2027 and requires retrospective restatement of FY 2026–27. Fintools ships native Ind AS 118 / IFRS 18 category mapping, MPM EBITDA reconciliations, and dedicated Excel working tabs out of the box.',
                style: TextStyle(
                  color: BrandColors.textOnDarkMuted,
                  fontSize: 14.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 24),
              ResponsiveGrid(
                minItemWidth: 300,
                spacing: 16,
                runSpacing: 16,
                children: pillars
                    .map(
                      (p) => Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: BrandColors.white.withAlpha(14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: BrandColors.indigoLight.withAlpha(65),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(p.$1, color: BrandColors.indigoLight, size: 22),
                            const SizedBox(height: 12),
                            Text(
                              p.$2,
                              style: const TextStyle(
                                color: BrandColors.white,
                                fontSize: 15.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              p.$3,
                              style: const TextStyle(
                                color: BrandColors.textOnDarkMuted,
                                fontSize: 13,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 3. CORE PLATFORM CAPABILITIES ──────────────────────────────────────────

  Widget _buildCapabilitiesSection(double hPad) {
    final features = [
      (
        Icons.table_chart_outlined,
        'Exact Compound-IBR Schedules',
        'Supports Beginning/End/Mid-month timings (Para 26), rent-free periods, periodic escalations, short-term/low-value exemptions (Para 5–8), and calendar-month cutover accruals.',
      ),
      (
        Icons.edit_calendar_outlined,
        'Modifications & Terminations',
        'Handles separate leases, index/rate remeasurements (unchanged IBR), scope reductions with partial termination gain/loss, ROU floor protection, and impairments (Ind AS 36).',
      ),
      (
        Icons.summarize_outlined,
        'Schedule III & Statutory Disclosures',
        'Generates asset-class ROU roll-forwards, Ind AS 7.44A liability reconciliations, Current vs Non-Current splits, undiscounted maturity tables, and Gross DTA/DTL under Ind AS 12.',
      ),
      (
        Icons.science_outlined,
        'Advanced Workbench (B58, 102A & Lessor)',
        'Guided calculators for Subleases (B58), Sale & Leaseback including the 2024 Para 102A amendment for variable payments, and Finance vs Operating Lessor accounting.',
      ),
      (
        Icons.account_balance_outlined,
        'Ind AS 109 Deposits, ARO & Indian Tax',
        'Automatically unwinds refundable security deposits (Ind AS 109) and restoration obligations (Ind AS 37), and exports Tally, SAP & Zoho GL CSVs with 18% GST & TDS 194-I.',
      ),
      (
        Icons.verified_user_outlined,
        'ICFR Controls & Audit Trail',
        'Maker-Checker contract approval workflow, immutable audit logs, period-close locks to prevent retroactive edits, and formula-linked Excel working papers for statutory auditors.',
      ),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 72),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            children: [
              const Text(
                'COMPLETE STATUTORY CAPABILITY',
                style: TextStyle(
                  color: Color(0xFF4F46E5),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Everything Statutory Auditors Ask For — Built In',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Purpose-built for Indian listed entities, Ind AS adopters, and CA practices — not a stripped-down US calculator.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 44),
              ResponsiveGrid(
                minItemWidth: 320,
                spacing: 20,
                runSpacing: 20,
                children: features
                    .map(
                      (f) => Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEEF2FF),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                f.$1,
                                color: const Color(0xFF4F46E5),
                                size: 22,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              f.$2,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              f.$3,
                              style: const TextStyle(
                                fontSize: 13.8,
                                color: Color(0xFF475569),
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 4. EXCEL VS FINTOOLS COMPARISON ────────────────────────────────────────

  Widget _buildComparisonSection(double hPad) {
    const rows = [
      (
        'Mid-term Rent Escalations & Modifications',
        'Manual copy-paste formulas that silently break',
        'Event-sourced remeasurement with Para 46A/46B JEs',
      ),
      (
        'Schedule III & Ind AS 7.44A Disclosures',
        '2–4 days of manual pivot tables before board meeting',
        '1-click live Schedule III roll-forward & maturity ladder',
      ),
      (
        'Ind AS 109 Security Deposits & Ind AS 37 ARO',
        'Often missed or maintained in disconnected workbooks',
        'Integrated PV discounting & monthly unwinding schedules',
      ),
      (
        'Statutory Audit Trail & ICFR',
        'No period locks; anyone can overwrite prior-quarter cells',
        'Maker-Checker approvals, period close locks & audit log',
      ),
      (
        'Monthly ERP Journal Vouchers',
        'Manual Tally/SAP entry with separate GST & TDS 194-I',
        'Auto-balanced GL CSV exports ready for Tally, SAP & Zoho',
      ),
    ];

    return Container(
      width: double.infinity,
      color: const Color(0xFFF8FAFC),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 64),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            children: [
              const Text(
                'Why Finance Teams Move Off Spreadsheets',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Keep Excel for review — let a deterministic engine own the math and audit controls.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF64748B), fontSize: 15),
              ),
              const SizedBox(height: 32),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: ScrollableDataTable(
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(
                      const Color(0xFF0F172A),
                    ),
                    headingTextStyle: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                    ),
                    dataRowMinHeight: 56,
                    dataRowMaxHeight: 72,
                    columns: const [
                      DataColumn(label: Text('Accounting Workflow')),
                      DataColumn(label: Text('Manual Excel Workbooks')),
                      DataColumn(label: Text('Fintools Ind AS 116 Engine')),
                    ],
                    rows: rows
                        .map(
                          (r) => DataRow(
                            cells: [
                              DataCell(
                                Text(
                                  r.$1,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                              DataCell(
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.close,
                                      size: 16,
                                      color: Color(0xFFDC2626),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      r.$2,
                                      style: const TextStyle(
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              DataCell(
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.check_circle,
                                      size: 16,
                                      color: Color(0xFF10B981),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      r.$3,
                                      style: const TextStyle(
                                        color: Color(0xFF0F172A),
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 5. WHO IT IS BUILT FOR ─────────────────────────────────────────────────

  Widget _buildAudienceSection(double hPad) {
    const cards = [
      (
        'CFOs & Financial Controllers',
        'Close monthly and quarterly Ind AS 116 books in hours with zero formula errors and instant Schedule III note packs.',
        Icons.business_center_outlined,
      ),
      (
        'CA Firms & Statutory Auditors',
        'Verify client lease schedules, test modifications, and deliver advisory working papers across multiple client portfolios.',
        Icons.fact_check_outlined,
      ),
      (
        'Multi-Entity Retail, Logistics & IT',
        'Manage 50 to 5,000+ store, warehouse, vehicle, and data-centre leases with period close locks, compact enterprise Excel packs, and Tally/SAP journal automation.',
        Icons.hub_outlined,
      ),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 64),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            children: [
              const Text(
                'Built For Real Finance & Audit Workflows',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 32),
              ResponsiveGrid(
                minItemWidth: 280,
                spacing: 20,
                runSpacing: 20,
                children: cards
                    .map(
                      (c) => Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(c.$3, color: const Color(0xFF4F46E5), size: 28),
                            const SizedBox(height: 14),
                            Text(
                              c.$1,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              c.$2,
                              style: const TextStyle(
                                fontSize: 14,
                                color: Color(0xFF475569),
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── HOW IT WORKS (3 STEPS) ─────────────────────────────────────────────────

  Widget _buildHowItWorks(double hPad) {
    const steps = [
      (
        '1',
        Icons.upload_file_outlined,
        'Add or import your leases',
        'Enter 5 required fields, upload your existing Excel/CSV tracker, or load 3 sample leases in one click to test immediately.',
      ),
      (
        '2',
        Icons.fact_check_outlined,
        'Review & approve',
        'Get instant schedules for liability, interest, ROU and depreciation. A reviewer approves each contract (maker-checker) before close.',
      ),
      (
        '3',
        Icons.ios_share_outlined,
        'Close the month & hand over to audit',
        'Export GL journals for Tally, SAP or Zoho, generate Schedule III disclosures, lock the period, and share formula-linked Excel with auditors.',
      ),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 64),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            children: [
              const Text(
                'HOW IT WORKS',
                style: TextStyle(
                  color: Color(0xFF4F46E5),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'From lease agreement to audit-ready books in 3 steps',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'No months-long ERP implementation project. No training course. If you can read a lease agreement, you can use Fintools.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 36),
              ResponsiveGrid(
                minItemWidth: 300,
                spacing: 20,
                runSpacing: 20,
                children: steps
                    .map(
                      (s) => Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor: const Color(0xFF4F46E5),
                                  child: Text(
                                    s.$1,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Icon(s.$2, color: const Color(0xFF4F46E5)),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Text(
                              s.$3,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              s.$4,
                              style: const TextStyle(
                                fontSize: 14,
                                color: Color(0xFF475569),
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── BUILT FOR EVERY SIZE (SMB → ENTERPRISE) ────────────────────────────────

  Widget _buildScaleSection(BuildContext context, double hPad) {
    final tiers = [
      (
        'Small & growing companies',
        '1 – 25 leases',
        'From ₹2,499/mo',
        const [
          'Live in an afternoon — no consultants needed',
          '5-field quick lease entry + CSV tracker import',
          'Formula-linked Excel working papers for auditors',
          '1-click sample portfolio & plain-English guidance',
        ],
        'Start free trial',
        false,
      ),
      (
        'Mid-market & listed entities',
        '25 – 150 leases',
        'From ₹7,999/mo',
        const [
          'Schedule III, Ind AS 7.44A & Gross DTA/DTL packs',
          'Modifications, terminations & scope reductions',
          'Maker-checker approvals & period-close locks',
          'Tally / SAP / Zoho journals with GST & TDS 194-I',
        ],
        'Start free trial',
        true,
      ),
      (
        'Enterprise & multi-entity groups',
        '150+ leases, multiple legal entities',
        'Custom annual PO pricing',
        const [
          'Unlimited leases, SLB 102A, subleases, lessor & FX',
          'Google / Microsoft SSO, RBAC & full audit trail',
          'REST API, assisted cutover & auditor walkthroughs',
          'Private-cloud deployment option & named CA support',
        ],
        'Talk to sales',
        false,
      ),
    ];

    return Container(
      width: double.infinity,
      color: const Color(0xFFF8FAFC),
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 64),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            children: [
              const Text(
                'Right-sized for your company — today and as you scale',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'The same audit-grade engine for a 5-lease startup and a 5,000-lease listed group. You only pay for the scale and controls you need.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 32),
              ResponsiveGrid(
                minItemWidth: 300,
                spacing: 20,
                runSpacing: 20,
                children: tiers
                    .map(
                      (t) => Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: t.$6
                                ? const Color(0xFF4F46E5)
                                : const Color(0xFFE2E8F0),
                            width: t.$6 ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.$1,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              t.$2,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              t.$3,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                            const Divider(height: 26),
                            ...t.$4.map(
                              (f) => Padding(
                                padding: const EdgeInsets.only(bottom: 9),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(
                                      Icons.check_circle,
                                      size: 16,
                                      color: Color(0xFF10B981),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        f,
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          color: Color(0xFF334155),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: t.$5 == 'Talk to sales'
                                  ? OutlinedButton(
                                      onPressed: () => showDemoRequestDialog(
                                        context,
                                        source: 'scale_enterprise',
                                      ),
                                      child: Text(t.$5),
                                    )
                                  : ElevatedButton(
                                      onPressed: () => context.go('/login'),
                                      child: Text(t.$5),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 18),
              TextButton(
                onPressed: () => context.go('/pricing'),
                child: const Text('Compare all plans & features →'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── TRUST: DATA, CONTROL & NO LOCK-IN ──────────────────────────────────────

  Widget _buildTrustSection(double hPad) {
    const points = [
      (
        Icons.lock_outline,
        'Strict workspace isolation',
        'Every database query is scoped to your organisation tenant. Other customers can never access your leases.',
      ),
      (
        Icons.how_to_reg_outlined,
        'Roles & maker-checker',
        'Preparer, reviewer, auditor and admin roles with approval gates before figures enter statutory reports.',
      ),
      (
        Icons.history_outlined,
        'Immutable audit trail',
        'Logs who created, modified, approved or locked every lease and period — ready for ICFR walkthroughs.',
      ),
      (
        Icons.file_download_outlined,
        'Zero vendor lock-in',
        'Export every schedule, disclosure and journal to Excel/CSV anytime. Your financial data stays yours.',
      ),
    ];

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 64),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            children: [
              const Text(
                'Built for finance-grade trust',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 32),
              ResponsiveGrid(
                minItemWidth: 250,
                spacing: 18,
                runSpacing: 18,
                children: points
                    .map(
                      (p) => Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(p.$1, color: const Color(0xFF4F46E5)),
                            const SizedBox(height: 12),
                            Text(
                              p.$2,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15.5,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              p.$3,
                              style: const TextStyle(
                                fontSize: 13.5,
                                color: Color(0xFF475569),
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── 6. BOTTOM CTA ──────────────────────────────────────────────────────────

  Widget _buildBottomCTA(BuildContext context, double hPad) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 64),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF4F46E5), Color(0xFF3730A3)],
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            children: [
              const Text(
                'Test Fintools With One of Your Real Lease Agreements',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Launch the interactive workspace right now, or book a 15-minute live walkthrough where we model your lease and export an audit-ready Excel working paper together.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFFE0E7FF),
                  fontSize: 15.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 28),
              Wrap(
                spacing: 14,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton(
                    onPressed: () => context.go('/login'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF3730A3),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 26,
                        vertical: 16,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    child: const Text('Launch Interactive Workspace'),
                  ),
                  OutlinedButton(
                    onPressed: () =>
                        showDemoRequestDialog(context, source: 'bottom_cta'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white70),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 26,
                        vertical: 16,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Request Founding Partner Pilot'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCheck extends StatelessWidget {
  final String text;
  const _HeroCheck(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.check_circle, color: Color(0xFF10B981), size: 16),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: Color(0xFF334155),
          ),
        ),
      ],
    );
  }
}
