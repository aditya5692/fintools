import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../../core/utils/formatters.dart';
import '../../data/lease_api_service.dart';
import '../../data/lease_contract_model.dart';
import '../../providers/lease_contracts_provider.dart';

class UnifiedAmendmentScreen extends ConsumerStatefulWidget {
  final LeaseContractModel contract;

  const UnifiedAmendmentScreen({super.key, required this.contract});

  @override
  ConsumerState<UnifiedAmendmentScreen> createState() =>
      _UnifiedAmendmentScreenState();
}

enum _ChangeScenario {
  rentChange,
  termChange,
  spaceReduction,
  indexReset,
  multipleChanges,
}

class _UnifiedAmendmentScreenState
    extends ConsumerState<UnifiedAmendmentScreen> {
  late DateTime _effectiveDate;
  _ChangeScenario _scenario = _ChangeScenario.rentChange;

  late final TextEditingController _termCtrl;
  late final TextEditingController _rentCtrl;
  late final TextEditingController _ibrCtrl;
  final _spacePctCtrl = TextEditingController(text: '0');

  bool _isLoading = false;
  Map<String, dynamic>? _simulationResult;
  LeaseModificationRecord? _pendingModRecord;
  List<Map<String, dynamic>>? _pendingSchedule;

  final _inrFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  @override
  void initState() {
    super.initState();
    final start = widget.contract.commencementDate ?? DateTime.now();
    final now = DateTime.now();
    final approxEnd = DateTime(
      start.year,
      start.month + widget.contract.termMonths - 1,
      start.day,
    );
    final minDate = DateTime(start.year, start.month + 1, start.day);
    if (now.isBefore(minDate)) {
      _effectiveDate = minDate;
    } else if (now.isAfter(approxEnd) && approxEnd.isAfter(minDate)) {
      _effectiveDate = approxEnd;
    } else {
      _effectiveDate = now;
    }
    _termCtrl = TextEditingController(
      text: widget.contract.termMonths.toString(),
    );
    _rentCtrl = TextEditingController(
      text: widget.contract.monthlyPayment.toStringAsFixed(0),
    );
    _ibrCtrl = TextEditingController(
      text: widget.contract.discountRate.toString(),
    );
  }

  @override
  void dispose() {
    _termCtrl.dispose();
    _rentCtrl.dispose();
    _ibrCtrl.dispose();
    _spacePctCtrl.dispose();
    super.dispose();
  }

  int _calculateEffectivePeriod() {
    if (widget.contract.commencementDate == null) return 2;
    final months =
        (_effectiveDate.year - widget.contract.commencementDate!.year) * 12 +
        _effectiveDate.month -
        widget.contract.commencementDate!.month;

    final int divisor = widget.contract.paymentFrequency == 'ANNUAL'
        ? 12
        : widget.contract.paymentFrequency == 'SEMI_ANNUAL'
        ? 6
        : widget.contract.paymentFrequency == 'QUARTERLY'
        ? 3
        : 1;

    final int period = (months / divisor).floor() + 1;
    final maxPeriod = widget.contract.schedule.length;
    if (maxPeriod >= 2) {
      return period.clamp(2, maxPeriod);
    }
    return period <= 1 ? 2 : period;
  }

  Future<void> _pickDate() async {
    final firstDate = widget.contract.commencementDate ?? DateTime(2000);
    final safeInitial =
        _effectiveDate.isBefore(firstDate) ? firstDate : _effectiveDate;
    final date = await showDatePicker(
      context: context,
      initialDate: safeInitial,
      firstDate: firstDate,
      lastDate: DateTime(2050),
    );
    if (date != null) {
      setState(() {
        _effectiveDate = date;
        _simulationResult = null;
      });
    }
  }

  String _buildPlainEnglishReason(
    double newRent,
    int newTerm,
    double newIbr,
    double spacePct,
  ) {
    final parts = <String>[];
    if ((newRent - widget.contract.monthlyPayment).abs() >= 1) {
      parts.add(
        'Rent ${_inrFmt.format(widget.contract.monthlyPayment)} → ${_inrFmt.format(newRent)}',
      );
    }
    if (newTerm != widget.contract.termMonths) {
      parts.add('Term ${widget.contract.termMonths}m → ${newTerm}m');
    }
    if (spacePct > 0) {
      parts.add('Space reduced by ${spacePct.toStringAsFixed(0)}%');
    }
    if ((newIbr - widget.contract.discountRate).abs() >= 0.01 &&
        _scenario != _ChangeScenario.indexReset) {
      parts.add('IBR ${widget.contract.discountRate}% → $newIbr%');
    }
    if (parts.isEmpty) {
      return _scenario == _ChangeScenario.indexReset
          ? 'CPI / Index Rent Reset'
          : 'Lease Amendment';
    }
    return parts.join(' | ');
  }

  Future<void> _simulate() async {
    setState(() => _isLoading = true);
    try {
      final effPeriod = _calculateEffectivePeriod();
      final int mpp = widget.contract.paymentFrequency == 'ANNUAL'
          ? 12
          : widget.contract.paymentFrequency == 'SEMI_ANNUAL'
          ? 6
          : widget.contract.paymentFrequency == 'QUARTERLY'
          ? 3
          : 1;

      final newTerm = int.tryParse(_termCtrl.text.trim()) ??
          widget.contract.termMonths;
      final newRent = tryParseInr(_rentCtrl.text.trim()) ??
          widget.contract.monthlyPayment;
      final newIbr = double.tryParse(_ibrCtrl.text.trim()) ??
          widget.contract.discountRate;
      final spacePctInput = _scenario == _ChangeScenario.spaceReduction ||
              _scenario == _ChangeScenario.multipleChanges
          ? (double.tryParse(_spacePctCtrl.text.trim()) ?? 0.0)
          : 0.0;

      final oldRemainingPeriods =
          (widget.contract.termMonths / mpp).round() - effPeriod + 1;
      int newRemainingPeriods = (newTerm / mpp).round() - effPeriod + 1;
      if (newRemainingPeriods < 1) newRemainingPeriods = 1;

      final double spacePct = (spacePctInput / 100.0).clamp(0.0, 0.99);
      double timeLostPct = 0.0;
      if (newRemainingPeriods < oldRemainingPeriods &&
          oldRemainingPeriods > 0) {
        timeLostPct =
            ((oldRemainingPeriods - newRemainingPeriods) / oldRemainingPeriods)
                .clamp(0.0, 0.99);
      }
      final double computedDecreasePct =
          (1.0 - (1.0 - spacePct) * (1.0 - timeLostPct)).clamp(0.0, 0.99);

      final String modificationType = _scenario == _ChangeScenario.indexReset
          ? 'REMEASUREMENT_UNCHANGED_IBR'
          : 'MODIFICATION_REVISED_IBR';

      final double rateToSend = _scenario == _ChangeScenario.indexReset
          ? widget.contract.discountRate
          : newIbr;

      // Preserve future rent slabs / escalations from the existing schedule when rent wasn't changed
      final existingRemaining = widget.contract.schedule
          .where((row) => ((row['period'] as num?)?.toInt() ?? 0) >= effPeriod)
          .toList();
      final rentWasChanged =
          (_scenario == _ChangeScenario.rentChange ||
              _scenario == _ChangeScenario.indexReset ||
              _scenario == _ChangeScenario.spaceReduction ||
              _scenario == _ChangeScenario.multipleChanges) &&
          (newRent - widget.contract.monthlyPayment).abs() >= 0.01;
      final List<double> newCashFlows;
      if (!rentWasChanged && existingRemaining.isNotEmpty) {
        final fallbackLast =
            ((existingRemaining.last['payment'] as num?)?.toDouble() ?? newRent);
        newCashFlows = List<double>.generate(newRemainingPeriods, (idx) {
          if (idx < existingRemaining.length) {
            return ((existingRemaining[idx]['payment'] as num?)?.toDouble() ??
                newRent);
          }
          return fallbackLast;
        });
      } else {
        newCashFlows = List<double>.filled(newRemainingPeriods, newRent);
      }

      final res = await LeaseApiService.modifyLease(
        effectivePeriod: effPeriod,
        currentSchedule: widget.contract.schedule,
        newRemainingCashFlows: newCashFlows,
        revisedDiscountRate: rateToSend,
        originalDiscountRate: widget.contract.discountRate,
        modificationType: modificationType,
        paymentFrequency: widget.contract.paymentFrequency,
        paymentTiming: widget.contract.paymentTiming,
        paymentDayOfMonth: widget.contract.paymentDayOfMonth,
        ibrType: widget.contract.ibrType,
        decreaseInScopePercentage: computedDecreasePct,
      );

      final modData = res['data'] as Map<String, dynamic>;
      final reason = _buildPlainEnglishReason(
        newRent,
        newTerm,
        rateToSend,
        spacePctInput,
      );

      final modRecord = LeaseModificationRecord(
        effectiveDate: _effectiveDate,
        effectivePeriod: effPeriod,
        previousLiability: (modData['preModificationLiability'] as num)
            .toDouble(),
        newLiability: (modData['newLiability'] as num).toDouble(),
        rouAdjustment: (modData['rouAdjustment'] as num).toDouble(),
        previousIBR: widget.contract.discountRate,
        newIBR: rateToSend,
        gainLoss: ((modData['totalGainLossPnl'] as num?) ?? 0).toDouble(),
        reason: reason,
      );

      final prospectiveSchedule = (modData['newProspectiveSchedule'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (prospectiveSchedule.isNotEmpty) {
        prospectiveSchedule.first['isModificationPoint'] = true;
      }

      final frozenSchedule =
          (modData['frozenHistoricalSchedule'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          widget.contract.schedule
              .where(
                (row) => ((row['period'] as num?)?.toInt() ?? 0) < effPeriod,
              )
              .toList();

      if (mounted) {
        setState(() {
          _simulationResult = modData;
          _pendingModRecord = modRecord;
          _pendingSchedule = [...frozenSchedule, ...prospectiveSchedule];
        });
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not preview amendment: $e'),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _confirm() {
    if (_pendingModRecord == null || _simulationResult == null) return;
    final newTerm = int.tryParse(_termCtrl.text.trim()) ??
        widget.contract.termMonths;
    final newRent = tryParseInr(_rentCtrl.text.trim()) ??
        widget.contract.monthlyPayment;
    final newIbr = _scenario == _ChangeScenario.indexReset
        ? widget.contract.discountRate
        : (double.tryParse(_ibrCtrl.text.trim()) ??
            widget.contract.discountRate);

    ref
        .read(leaseContractsProvider.notifier)
        .addModification(
          widget.contract.id,
          _pendingModRecord!,
          newSchedule: _pendingSchedule,
          newLiability: (_simulationResult!['newLiability'] as num).toDouble(),
          newROU: (_simulationResult!['newRou'] as num).toDouble(),
          newTermMonths: newTerm,
          newRent: newRent,
          newIBR: newIbr,
        );

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Saved amendment for "${widget.contract.title}" (${_pendingModRecord!.reason}). Export Excel to see highlighted changes!',
        ),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.contract;
    final effPeriod = _calculateEffectivePeriod();

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Amend: ${c.title}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const Text(
              'Changes apply ONLY to this lease · Past periods stay locked',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ],
        ),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 1,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Current Terms Snapshot Banner (so user never forgets old values)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Wrap(
                spacing: 20,
                runSpacing: 8,
                children: [
                  _snapMetric('Current Rent', _inrFmt.format(c.monthlyPayment)),
                  _snapMetric('Current Term', '${c.termMonths} months'),
                  _snapMetric('Current IBR', '${c.discountRate}%'),
                  _snapMetric(
                    'Started',
                    c.commencementDate != null
                        ? formatDateDdMmYyyy(c.commencementDate)
                        : '—',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // Step 1: Natural Real-World Question
            const Text(
              'Step 1 · What changed in this lease?',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _scenarioCard(
                  _ChangeScenario.rentChange,
                  Icons.currency_rupee,
                  'Rent Changed',
                  'Landlord increased or reduced rent',
                ),
                _scenarioCard(
                  _ChangeScenario.termChange,
                  Icons.calendar_month_outlined,
                  'Extended / Shortened',
                  'More months or earlier exit',
                ),
                _scenarioCard(
                  _ChangeScenario.spaceReduction,
                  Icons.crop_free,
                  'Reduced Space',
                  'Gave back part of office/floor',
                ),
                _scenarioCard(
                  _ChangeScenario.indexReset,
                  Icons.trending_up,
                  'Inflation / CPI Hike',
                  'Keeps your original IBR rate',
                ),
                _scenarioCard(
                  _ChangeScenario.multipleChanges,
                  Icons.tune,
                  'Multiple Changes',
                  'Rent, term & rate changed together',
                ),
              ],
            ),
            const SizedBox(height: 22),

            // Step 2: Only Relevant Inputs
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Step 2 · Enter the date & new numbers',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 14),
                  InkWell(
                    onTap: _pickDate,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFCBD5E1)),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Effective Date of Change',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${formatDateDdMmYyyy(_effectiveDate)}  (Applies from Period #$effPeriod onwards)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                          const Icon(
                            Icons.calendar_today,
                            size: 18,
                            color: Color(0xFF4F46E5),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  if (_scenario == _ChangeScenario.rentChange ||
                      _scenario == _ChangeScenario.indexReset ||
                      _scenario == _ChangeScenario.spaceReduction ||
                      _scenario == _ChangeScenario.multipleChanges) ...[
                    _numInput(
                      'New Rent per Period (₹)',
                      _rentCtrl,
                      helper:
                          'Previously ${_inrFmt.format(c.monthlyPayment)} — type the new rent',
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (_scenario == _ChangeScenario.termChange ||
                      _scenario == _ChangeScenario.multipleChanges) ...[
                    _numInput(
                      'New Total Lease Term (Months)',
                      _termCtrl,
                      helper:
                          'Previously ${c.termMonths} months (e.g. enter ${c.termMonths + 12} to add 1 year)',
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (_scenario == _ChangeScenario.spaceReduction ||
                      _scenario == _ChangeScenario.multipleChanges) ...[
                    _numInput(
                      'How much space did you give back? (%)',
                      _spacePctCtrl,
                      helper:
                          'e.g. enter 50 if you vacated half the office (triggers partial gain/loss)',
                    ),
                    const SizedBox(height: 12),
                  ],

                  if (_scenario != _ChangeScenario.indexReset) ...[
                    _numInput(
                      'Revised Borrowing Rate / IBR (%)',
                      _ibrCtrl,
                      helper:
                          'Previously ${c.discountRate}% — leave unchanged if your borrowing rate is the same',
                    ),
                    const SizedBox(height: 14),
                  ],

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _isLoading ? null : _simulate,
                      icon: _isLoading
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.visibility_outlined, size: 18),
                      label: Text(
                        _isLoading
                            ? 'Calculating Impact...'
                            : 'Preview Before vs. After Impact',
                      ),
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Step 3: Highlighted Diff & Confirm
            if (_simulationResult != null) ...[
              const SizedBox(height: 20),
              _buildHighlightedImpactCard(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHighlightedImpactCard() {
    final r = _simulationResult!;
    final prevLiab = (r['preModificationLiability'] as num).toDouble();
    final newLiab = (r['newLiability'] as num).toDouble();
    final deltaLiab = newLiab - prevLiab;
    final rouAdj = (r['rouAdjustment'] as num).toDouble();
    final gainLoss = ((r['totalGainLossPnl'] as num?) ??
            (r['gainLossOnTermination'] as num?) ??
            0)
        .toDouble();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF59E0B), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.compare_arrows, color: Color(0xFFB45309)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Step 3 · What Will Change (${_pendingModRecord?.reason ?? ''})',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _diffPill(
                'Lease Liability',
                '${_inrFmt.format(prevLiab)} → ${_inrFmt.format(newLiab)}',
                '${deltaLiab >= 0 ? '+' : ''}${_inrFmt.format(deltaLiab)}',
              ),
              _diffPill(
                'ROU Asset Adjustment',
                rouAdj >= 0 ? 'ROU increases by' : 'ROU decreases by',
                '${rouAdj >= 0 ? '+' : ''}${_inrFmt.format(rouAdj)}',
              ),
              if (gainLoss.abs() >= 1)
                _diffPill(
                  'P&L Impact',
                  gainLoss >= 0 ? 'Gain in P&L' : 'Loss in P&L',
                  _inrFmt.format(gainLoss.abs()),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Accounting Entry to Pass on Effective Date:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 6),
                if (rouAdj > 0)
                  Text(
                    'Dr  Right-of-Use (ROU) Asset        ${_inrFmt.format(rouAdj.abs())}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                if (deltaLiab < 0)
                  Text(
                    'Dr  Lease Liability                 ${_inrFmt.format(deltaLiab.abs())}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                if (gainLoss < -0.5)
                  Text(
                    'Dr  Loss on Lease Modification      ${_inrFmt.format(gainLoss.abs())}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                if (rouAdj < 0)
                  Text(
                    'Cr  Right-of-Use (ROU) Asset        ${_inrFmt.format(rouAdj.abs())}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                if (deltaLiab > 0)
                  Text(
                    'Cr  Lease Liability                 ${_inrFmt.format(deltaLiab.abs())}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
                if (gainLoss > 0.5)
                  Text(
                    'Cr  Gain on Lease Modification      ${_inrFmt.format(gainLoss.abs())}',
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => setState(() => _simulationResult = null),
                child: const Text('Edit Numbers'),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: _confirm,
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: const Text('Save Amendment to This Lease'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _snapMetric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ],
    );
  }

  Widget _scenarioCard(
    _ChangeScenario sc,
    IconData icon,
    String title,
    String subtitle,
  ) {
    final selected = _scenario == sc;
    return InkWell(
      onTap: () => setState(() {
        _scenario = sc;
        _simulationResult = null;
      }),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 215,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEEF2FF) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? const Color(0xFF4F46E5)
                : const Color(0xFFE2E8F0),
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: selected
                      ? const Color(0xFF4F46E5)
                      : const Color(0xFF64748B),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: selected
                          ? const Color(0xFF4F46E5)
                          : const Color(0xFF0F172A),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _numInput(
    String label,
    TextEditingController ctrl, {
    String? helper,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: Color(0xFF334155),
          ),
        ),
        const SizedBox(height: 5),
        TextFormField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) {
            if (_simulationResult != null) {
              setState(() => _simulationResult = null);
            }
          },
          decoration: InputDecoration(
            isDense: true,
            helperText: helper,
            helperStyle: const TextStyle(fontSize: 11.5),
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    );
  }

  Widget _diffPill(String label, String detail, String delta) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            delta,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: Color(0xFFB45309),
            ),
          ),
          Text(
            detail,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
          ),
        ],
      ),
    );
  }
}
