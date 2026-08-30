import 'package:flutter/material.dart';
import '../../data/lease_api_service.dart';
import '../../data/lease_contract_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/lease_contracts_provider.dart';

class UnifiedAmendmentScreen extends ConsumerStatefulWidget {
  final LeaseContractModel contract;

  const UnifiedAmendmentScreen({super.key, required this.contract});

  @override
  ConsumerState<UnifiedAmendmentScreen> createState() =>
      _UnifiedAmendmentScreenState();
}

class _UnifiedAmendmentScreenState
    extends ConsumerState<UnifiedAmendmentScreen> {
  DateTime? _effectiveDate;
  int _newTermMonths = 0;
  double _revisedRent = 0;
  double _revisedIbr = 0;
  double _spaceDecreasePct = 0;
  bool _isLoading = false;
  String _amendmentMode =
      'Single Change'; // 'Single Change', 'Multiple Changes'
  String _amendmentType =
      'Term Extension'; // 'Term Extension', 'Rent Change', 'IBR Update', 'Space Surrender'

  Map<String, dynamic>? _simulationResult;
  LeaseModificationRecord? _pendingModRecord;
  List<Map<String, dynamic>>? _pendingSchedule;

  @override
  void initState() {
    super.initState();
    _effectiveDate = DateTime.now();
    _newTermMonths = widget.contract.termMonths;
    _revisedRent = widget.contract.monthlyPayment;
    _revisedIbr = widget.contract.discountRate;
  }

  int _calculateEffectivePeriod() {
    if (widget.contract.commencementDate == null || _effectiveDate == null) {
      return 2;
    }
    final months =
        (_effectiveDate!.year - widget.contract.commencementDate!.year) * 12 +
        _effectiveDate!.month -
        widget.contract.commencementDate!.month;

    int divisor = 1;
    switch (widget.contract.paymentFrequency) {
      case 'ANNUAL':
        divisor = 12;
        break;
      case 'SEMI_ANNUAL':
        divisor = 6;
        break;
      case 'QUARTERLY':
        divisor = 3;
        break;
      case 'MONTHLY':
      default:
        divisor = 1;
    }

    int period = (months / divisor).floor() + 1;
    return period <= 1 ? 2 : period;
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _effectiveDate ?? DateTime.now(),
      firstDate: widget.contract.commencementDate ?? DateTime(2000),
      lastDate: DateTime(2050),
    );
    if (date != null) {
      setState(() => _effectiveDate = date);
    }
  }

  Future<void> _simulate() async {
    setState(() => _isLoading = true);
    try {
      final effPeriod = _calculateEffectivePeriod();
      final oldRemainingPeriods = widget.contract.termMonths - effPeriod + 1;

      int newRemainingPeriods = _newTermMonths - effPeriod + 1;
      if (newRemainingPeriods < 0) {
        newRemainingPeriods = 0;
      }

      double computedDecreasePct = _spaceDecreasePct / 100.0;

      if (newRemainingPeriods < oldRemainingPeriods &&
          oldRemainingPeriods > 0) {
        double timeLostPct =
            (oldRemainingPeriods - newRemainingPeriods) / oldRemainingPeriods;
        computedDecreasePct = (computedDecreasePct + timeLostPct).clamp(
          0.0,
          1.0,
        );
      }

      final newCashFlows = List.filled(newRemainingPeriods, _revisedRent);

      final res = await LeaseApiService.modifyLease(
        effectivePeriod: effPeriod,
        currentSchedule: widget.contract.schedule,
        newRemainingCashFlows: newCashFlows,
        revisedDiscountRate: _revisedIbr,
        paymentFrequency: widget.contract.paymentFrequency,
        paymentTiming: widget.contract.paymentTiming,
        ibrType: widget.contract.ibrType,
        decreaseInScopePercentage: computedDecreasePct,
        impairmentAmount: 0,
      );

      final modData = res['data'] as Map<String, dynamic>;

      final modRecord = LeaseModificationRecord(
        effectiveDate: _effectiveDate ?? DateTime.now(),
        effectivePeriod: effPeriod,
        previousLiability: (modData['preModificationLiability'] as num)
            .toDouble(),
        newLiability: (modData['newLiability'] as num).toDouble(),
        rouAdjustment: (modData['rouAdjustment'] as num).toDouble(),
        previousIBR: widget.contract.discountRate,
        newIBR: _revisedIbr,
        reason: 'Smart Amendment',
      );

      final prospectiveSchedule = (modData['newProspectiveSchedule'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      final frozenSchedule =
          (modData['frozenHistoricalSchedule'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          widget.contract.schedule
              .where((row) => (row['period'] as int) < effPeriod)
              .toList();

      final newSchedule = [...frozenSchedule, ...prospectiveSchedule];

      if (mounted) {
        setState(() {
          _simulationResult = modData;
          _pendingModRecord = modRecord;
          _pendingSchedule = newSchedule;
        });
      }
    } catch (e) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('API Error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _confirm() {
    if (_pendingModRecord == null || _simulationResult == null) return;

    ref
        .read(leaseContractsProvider.notifier)
        .addModification(
          widget.contract.id,
          _pendingModRecord!,
          newSchedule: _pendingSchedule,
          newLiability: (_simulationResult!['newLiability'] as num).toDouble(),
          newROU: (_simulationResult!['newRou'] as num).toDouble(),
          newTermMonths: _newTermMonths,
          newRent: _revisedRent,
          newIBR: _revisedIbr,
        );

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Amendment Event Recorded Successfully'),
        backgroundColor: Color(0xFF10B981),
      ),
    );
    Navigator.pop(context, true);
  }

  Widget _buildComparisonView() {
    if (_simulationResult == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.only(top: 32),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Side-by-Side Comparison',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildComparisonCol(
                  'Original Contract',
                  'Monthly Rent: ₹${widget.contract.monthlyPayment.toStringAsFixed(0)}\n'
                      'Term: ${widget.contract.termMonths} mo\n'
                      'Pre-mod Liability: ₹${(_simulationResult!['preModificationLiability'] as num).toStringAsFixed(2)}',
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Icon(
                  Icons.arrow_forward_ios,
                  color: Color(0xFF94A3B8),
                  size: 20,
                ),
              ),
              Expanded(
                child: _buildComparisonCol(
                  'Revised Contract',
                  'Monthly Rent: ₹${_revisedRent.toStringAsFixed(0)}\n'
                      'Total Term (inc. history): $_newTermMonths mo\n'
                      'New Liability: ₹${(_simulationResult!['newLiability'] as num).toStringAsFixed(2)}\n'
                      'New ROU Asset: ₹${(_simulationResult!['newRou'] as num).toStringAsFixed(2)}',
                  highlight: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'ROU Adjustment: ₹${(_simulationResult!['rouAdjustment'] as num).toStringAsFixed(2)}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF4F46E5),
                ),
              ),
              if ((_simulationResult!['gainLossOnTermination'] as num) != 0)
                Text(
                  'Gain/Loss on Termination: ₹${(_simulationResult!['gainLossOnTermination'] as num).toStringAsFixed(2)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFEF4444),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => setState(() => _simulationResult = null),
                child: const Text('Edit Inputs'),
              ),
              const SizedBox(width: 16),
              ElevatedButton.icon(
                icon: const Icon(Icons.check, size: 18),
                label: const Text('Confirm & Record Event'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 16,
                  ),
                ),
                onPressed: _confirm,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildComparisonCol(
    String title,
    String body, {
    bool highlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: highlight ? const Color(0xFFEFF6FF) : Colors.white,
        border: Border.all(
          color: highlight ? const Color(0xFFBFDBFE) : const Color(0xFFE2E8F0),
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: highlight
                  ? const Color(0xFF1E40AF)
                  : const Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: const TextStyle(
              height: 1.6,
              fontSize: 13,
              color: Color(0xFF334155),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeChip(String label) {
    bool isSelected = _amendmentMode == label;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (val) {
        if (val) setState(() => _amendmentMode = label);
      },
      selectedColor: const Color(0xFFE0E7FF),
      labelStyle: TextStyle(
        color: isSelected ? const Color(0xFF4F46E5) : const Color(0xFF475569),
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
      ),
    );
  }

  Widget _buildTypeChip(String label) {
    bool isSelected = _amendmentType == label;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (val) {
        if (val) setState(() => _amendmentType = label);
      },
      selectedColor: const Color(0xFFE0E7FF),
      labelStyle: TextStyle(
        color: isSelected ? const Color(0xFF4F46E5) : const Color(0xFF475569),
      ),
    );
  }

  Widget _buildField(
    String label,
    String initial,
    Function(String) onChanged, {
    String? hint,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          initialValue: initial,
          decoration: InputDecoration(
            hintText: hint,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: onChanged,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text('Amend Lease: ${widget.contract.title}'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 1,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 800),
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Unified Amendment Details',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Enter the new parameters for this lease from the effective date forward. The Smart Engine will automatically detect term extensions, scope reductions, and early terminations to apply the correct Day 2 accounting treatment (ROU adjustments vs Gain/Loss).',
                  style: TextStyle(
                    color: Color(0xFF64748B),
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),

                const SizedBox(height: 32),

                const Text(
                  'Effective Date of Modification',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 6),
                InkWell(
                  onTap: _pickDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey.shade400),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _effectiveDate != null
                              ? _effectiveDate!.toIso8601String().split('T')[0]
                              : 'Select Date',
                          style: const TextStyle(fontSize: 15),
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

                const SizedBox(height: 32),
                const Text(
                  'Amendment Mode',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _buildModeChip('Single Change'),
                    const SizedBox(width: 12),
                    _buildModeChip('Multiple Changes'),
                  ],
                ),
                if (_amendmentMode == 'Single Change') ...[
                  const SizedBox(height: 16),
                  const Text(
                    'Select Change Type',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _buildTypeChip('Term Extension'),
                      _buildTypeChip('Rent Change'),
                      _buildTypeChip('IBR Update'),
                      _buildTypeChip('Space Surrender'),
                    ],
                  ),
                ],

                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 24),

                if (_amendmentMode == 'Multiple Changes' ||
                    _amendmentType == 'Term Extension') ...[
                  _buildField(
                    'New Total Term (Months)',
                    _newTermMonths.toString(),
                    (v) => _newTermMonths = int.tryParse(v) ?? _newTermMonths,
                    hint: 'E.g., enter 60 to extend a 36mo lease',
                  ),
                  const SizedBox(height: 24),
                ],
                if (_amendmentMode == 'Multiple Changes' ||
                    _amendmentType == 'Rent Change') ...[
                  _buildField(
                    'Revised Monthly Rent (₹)',
                    _revisedRent.toString(),
                    (v) => _revisedRent = double.tryParse(v) ?? _revisedRent,
                  ),
                  const SizedBox(height: 24),
                ],
                if (_amendmentMode == 'Multiple Changes' ||
                    (_amendmentMode == 'Single Change' &&
                        _amendmentType != 'IBR Update')) ...[
                  // IBR typically changes in most mod scenarios but we can keep it optional if they just change space
                  _buildField(
                    'Revised IBR (%) (Required for any modification)',
                    _revisedIbr.toString(),
                    (v) => _revisedIbr = double.tryParse(v) ?? _revisedIbr,
                    hint: 'New discount rate as of effective date',
                  ),
                  const SizedBox(height: 24),
                ] else if (_amendmentType == 'IBR Update') ...[
                  _buildField(
                    'Revised IBR (%)',
                    _revisedIbr.toString(),
                    (v) => _revisedIbr = double.tryParse(v) ?? _revisedIbr,
                    hint: 'New discount rate as of effective date',
                  ),
                  const SizedBox(height: 24),
                ],
                if (_amendmentMode == 'Multiple Changes' ||
                    _amendmentType == 'Space Surrender') ...[
                  _buildField(
                    'Loss of Space (%) (Optional)',
                    _spaceDecreasePct.toString(),
                    (v) => _spaceDecreasePct = double.tryParse(v) ?? 0,
                    hint: 'If square footage was surrendered',
                  ),
                  const SizedBox(height: 24),
                ],

                if (_simulationResult != null)
                  _buildComparisonView()
                else ...[
                  const SizedBox(height: 48),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 16,
                          ),
                        ),
                        child: const Text(
                          'Cancel',
                          style: TextStyle(
                            fontSize: 16,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      ElevatedButton(
                        onPressed: _isLoading ? null : _simulate,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4F46E5),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 20,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                width: 24,
                                height: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Text(
                                'Simulate Amendment',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
