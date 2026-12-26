import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import '../../../../core/storage/web_storage.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../data/lease_contract_model.dart';
import '../../providers/lease_contracts_provider.dart';
import '../../data/lease_api_service.dart';
import 'unified_amendment_screen.dart';
import '../../../subscription/providers/subscription_provider.dart';
import '../../../audit/data/audit_service.dart';
import '../../../auth/providers/auth_provider.dart';
import '../../../onboarding/onboarding_provider.dart';
import '../../../onboarding/sample_portfolio.dart';

class _RentSlabRowState {
  final TextEditingController fromCtrl;
  final TextEditingController monthsCtrl;
  final TextEditingController toCtrl;
  final TextEditingController amountCtrl;
  final TextEditingController labelCtrl;

  _RentSlabRowState({
    String from = '',
    String months = '',
    String to = '',
    String amount = '',
    String label = '',
  }) : fromCtrl = TextEditingController(text: from),
       monthsCtrl = TextEditingController(
         text: months.isNotEmpty ? months : _deriveMonths(from, to),
       ),
       toCtrl = TextEditingController(text: to),
       amountCtrl = TextEditingController(text: amount),
       labelCtrl = TextEditingController(text: label);

  static String _deriveMonths(String from, String to) {
    final s = parseFlexibleDate(from);
    final e = parseFlexibleDate(to);
    if (s == null || e == null || e.isBefore(s)) return '';
    final t = computeTenureSummary(s, e);
    return t.months > 0 ? t.months.toString() : '';
  }

  void dispose() {
    fromCtrl.dispose();
    monthsCtrl.dispose();
    toCtrl.dispose();
    amountCtrl.dispose();
    labelCtrl.dispose();
  }
}

class LeaseContractsPage extends ConsumerStatefulWidget {
  final String? initialLeaseId;
  const LeaseContractsPage({super.key, this.initialLeaseId});

  @override
  ConsumerState<LeaseContractsPage> createState() => _LeaseContractsPageState();
}

class _LeaseContractsPageState extends ConsumerState<LeaseContractsPage> {
  bool _showCreateForm = false;
  String _activeFilter = 'All'; // All, Active, Modified, Terminated, Drafts
  String? _expandedContractId;
  String? _editingContractId;

  // Controllers for creation form
  final _titleCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _vendorCtrl = TextEditingController();
  final _termCtrl = TextEditingController();
  final _rentCtrl = TextEditingController();
  final _rateCtrl = TextEditingController();
  final _commencementCtrl = TextEditingController();
  final _endDateCtrl = TextEditingController();
  final _possessionDateCtrl = TextEditingController();
  final _advanceAdjustedPeriodsCtrl = TextEditingController();
  final _depositCtrl = TextEditingController();
  final _directCostsCtrl = TextEditingController();
  final _incentivesCtrl = TextEditingController();
  final _restorationCtrl = TextEditingController();
  final _extensionCtrl = TextEditingController();

  // Ind AS 116 / 109 / 37 Advanced Controllers
  final _prepaidRentCtrl = TextEditingController();
  final _rentFreeCtrl = TextEditingController();
  final _escalationRateCtrl = TextEditingController();
  final _escalationFreqCtrl = TextEditingController(text: '12');
  final _nonLeaseCamCtrl = TextEditingController();
  final _blockedGstCtrl = TextEditingController();
  final _recoverableGstCtrl = TextEditingController(text: '18');
  final _tds194ICtrl = TextEditingController(text: '10');
  final _depositRateCtrl = TextEditingController();
  final _restorationRateCtrl = TextEditingController();
  final _purchaseOptionCtrl = TextEditingController();
  final _usefulLifeCtrl = TextEditingController();
  final _rvgCtrl = TextEditingController();

  bool _combineNonLease = false;
  bool _extensionCertain = false;
  bool _purchaseOptionCertain = false;
  bool _ownershipTransfers = false;
  bool _applyShortTermExemption = false;
  bool _applyLowValueExemption = false;
  bool _hasEarlierPossession = false;
  bool _isSyncingTenure = false;
  bool _isSyncingSlab = false;
  String _rentScheduleMode = 'FIXED'; // FIXED, PERCENT_ESCALATION, CUSTOM_SLABS
  final List<_RentSlabRowState> _slabRows = [];
  List<Map<String, dynamic>> _savedTemplates = [];
  static const String _kTemplatesStorageKey = 'fintools_lease_templates_v1';

  // Asset Specific Detail Controllers
  final _propAreaCtrl = TextEditingController();
  final _propRateCtrl = TextEditingController();

  final _vehMakeCtrl = TextEditingController();
  final _vehModelCtrl = TextEditingController();
  final _vehRegCtrl = TextEditingController();

  final _eqSerialCtrl = TextEditingController();
  final _eqMakeCtrl = TextEditingController();

  String _selectedScope = 'PROPERTY';
  String _selectedFrequency = 'MONTHLY';
  String _selectedPaymentTiming = 'END';
  String _selectedIbrType = 'ANNUALISED';
  int? _customPaymentDay;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _termCtrl.addListener(_updateEndDate);
    _loadSavedTemplates();
    if (widget.initialLeaseId != null && widget.initialLeaseId!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openLeaseById(widget.initialLeaseId!);
      });
    }
  }

  @override
  void didUpdateWidget(covariant LeaseContractsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialLeaseId != oldWidget.initialLeaseId &&
        widget.initialLeaseId != null &&
        widget.initialLeaseId!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openLeaseById(widget.initialLeaseId!);
      });
    }
  }

  void _showContractDetailDialog(LeaseContractModel c) {
    showDialog(
      context: context,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (MediaQuery.sizeOf(dialogContext).width * 0.94).clamp(
              320.0,
              860.0,
            ),
            maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.9,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: _buildContractDetail(c, dialogContext: dialogContext),
          ),
        ),
      ),
    );
  }

  void _openLeaseById(String leaseId) {
    if (!mounted) return;
    final list = ref.read(leaseContractsProvider);
    final match = list.where((c) => c.id == leaseId).firstOrNull;
    if (match != null) {
      setState(() => _expandedContractId = match.id);
      _showContractDetailDialog(match);
    }
  }

  void _loadSavedTemplates() {
    try {
      final raw = readLocalStorage(_kTemplatesStorageKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List;
        _savedTemplates = decoded
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      }
    } catch (_) {
      _savedTemplates = [];
    }
  }

  void _persistTemplates() {
    try {
      writeLocalStorage(_kTemplatesStorageKey, jsonEncode(_savedTemplates));
    } catch (_) {}
  }

  Future<void> _showSaveTemplateDialog() async {
    final nameCtrl = TextEditingController(
      text: _titleCtrl.text.trim().isNotEmpty
          ? '${_titleCtrl.text.trim()} Template'
          : 'Standard Branch Lease Template',
    );
    final savedName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Reusable Lease Template'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Reuse frequency, payment timing, discount rate, escalation/slab rules, deposit, and tax defaults across 200+ similar leases.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Template Name',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
            child: const Text('Save Template'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (savedName == null || savedName.isEmpty) return;

    final tpl = <String, dynamic>{
      'name': savedName,
      'scope': _selectedScope,
      'frequency': _selectedFrequency,
      'timing': _selectedPaymentTiming,
      'ibrType': _selectedIbrType,
      'termMonths': _termCtrl.text.trim(),
      'rate': _rateCtrl.text.trim(),
      'rentScheduleMode': _rentScheduleMode,
      'rentFree': _rentFreeCtrl.text.trim(),
      'escalationRate': _escalationRateCtrl.text.trim(),
      'escalationFreq': _escalationFreqCtrl.text.trim(),
      'advanceAdjustedPeriods': _advanceAdjustedPeriodsCtrl.text.trim(),
      'blockedGst': _blockedGstCtrl.text.trim(),
      'recoverableGst': _recoverableGstCtrl.text.trim(),
      'tds194I': _tds194ICtrl.text.trim(),
      'combineNonLease': _combineNonLease,
    };

    setState(() {
      _savedTemplates.removeWhere((t) => t['name'] == savedName);
      _savedTemplates.insert(0, tpl);
    });
    _persistTemplates();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved template "$savedName"'),
        backgroundColor: const Color(0xFF10B981),
      ),
    );
  }

  void _applySavedTemplate(Map<String, dynamic> tpl) {
    _isSyncingTenure = true;
    setState(() {
      _selectedScope = tpl['scope']?.toString() ?? 'PROPERTY';
      _selectedFrequency = tpl['frequency']?.toString() ?? 'MONTHLY';
      _selectedPaymentTiming = tpl['timing']?.toString() ?? 'END';
      _selectedIbrType = tpl['ibrType']?.toString() ?? 'ANNUALISED';
      if ((tpl['termMonths']?.toString() ?? '').isNotEmpty) {
        _termCtrl.text = tpl['termMonths'].toString();
      }
      if ((tpl['rate']?.toString() ?? '').isNotEmpty) {
        _rateCtrl.text = tpl['rate'].toString();
      }
      _rentScheduleMode = tpl['rentScheduleMode']?.toString() ?? 'FIXED';
      _rentFreeCtrl.text = tpl['rentFree']?.toString() ?? '';
      _escalationRateCtrl.text = tpl['escalationRate']?.toString() ?? '';
      _escalationFreqCtrl.text = (tpl['escalationFreq']?.toString() ?? '').isNotEmpty
          ? tpl['escalationFreq'].toString()
          : '12';
      _advanceAdjustedPeriodsCtrl.text =
          tpl['advanceAdjustedPeriods']?.toString() ?? '';
      _blockedGstCtrl.text = tpl['blockedGst']?.toString() ?? '';
      _recoverableGstCtrl.text = (tpl['recoverableGst']?.toString() ?? '').isNotEmpty
          ? tpl['recoverableGst'].toString()
          : '18';
      _tds194ICtrl.text = (tpl['tds194I']?.toString() ?? '').isNotEmpty
          ? tpl['tds194I'].toString()
          : '10';
      _combineNonLease = tpl['combineNonLease'] == true;
      final start = parseFlexibleDate(_commencementCtrl.text);
      final term = int.tryParse(_termCtrl.text.trim());
      if (start != null && term != null && term > 0) {
        _endDateCtrl.text = formatDateDdMmYyyy(computeInclusiveEndDate(start, term));
      }
    });
    _isSyncingTenure = false;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Applied template "${tpl['name']}" — enter Title, Start Date & Rent'),
        backgroundColor: const Color(0xFF4F46E5),
      ),
    );
  }

  void _cloneContractToForm(LeaseContractModel c) {
    _isSyncingTenure = true;
    for (final s in _slabRows) {
      s.dispose();
    }
    _slabRows.clear();
    setState(() {
      _editingContractId = null;
      _showCreateForm = true;
      _titleCtrl.text = '${c.title} (Copy)';
      _refCtrl.text = c.contractReference.isNotEmpty ? '${c.contractReference}-COPY' : '';
      _vendorCtrl.text = c.vendor ?? '';
      _termCtrl.text = c.termMonths.toString();
      _rentCtrl.text = formatInr(c.monthlyPayment);
      _rateCtrl.text = c.discountRate.toString();
      _commencementCtrl.text = formatDateDdMmYyyy(c.commencementDate);
      _endDateCtrl.text = formatDateDdMmYyyy(
        c.endDate ??
            (c.commencementDate != null && c.termMonths > 0
                ? computeInclusiveEndDate(c.commencementDate!, c.termMonths)
                : null),
      );
      _hasEarlierPossession = c.possessionDate != null;
      _possessionDateCtrl.text = formatDateDdMmYyyy(c.possessionDate);
      _advanceAdjustedPeriodsCtrl.text =
          c.advanceAdjustedPeriods > 0 ? c.advanceAdjustedPeriods.toString() : '';
      _rentScheduleMode =
          c.rentSlabs.isNotEmpty ? 'CUSTOM_SLABS' : c.rentScheduleMode;
      for (final s in c.rentSlabs) {
        _slabRows.add(
          _RentSlabRowState(
            from: formatDateStrDdMmYyyy(s.fromDate),
            to: formatDateStrDdMmYyyy(s.toDate),
            amount: formatInr(s.amount),
            label: s.label,
          ),
        );
      }
      _depositCtrl.text = c.securityDeposit > 0 ? formatInr(c.securityDeposit) : '';
      _depositRateCtrl.text = c.securityDepositRate?.toString() ?? '';
      _directCostsCtrl.text = c.initialDirectCosts > 0 ? formatInr(c.initialDirectCosts) : '';
      _incentivesCtrl.text = c.leaseIncentives > 0 ? formatInr(c.leaseIncentives) : '';
      _restorationCtrl.text = c.restorationCosts > 0 ? formatInr(c.restorationCosts) : '';
      _restorationRateCtrl.text = c.restorationDiscountRate?.toString() ?? '';
      _extensionCtrl.text = c.extensionMonths > 0 ? c.extensionMonths.toString() : '';
      _extensionCertain = c.extensionReasonablyCertain;
      _rentFreeCtrl.text = c.rentFreePeriods > 0 ? c.rentFreePeriods.toString() : '';
      _escalationRateCtrl.text = c.escalationRate > 0 ? c.escalationRate.toString() : '';
      _escalationFreqCtrl.text = c.escalationFrequencyMonths.toString();
      _nonLeaseCamCtrl.text = c.nonLeaseComponent > 0 ? formatInr(c.nonLeaseComponent) : '';
      _combineNonLease = c.combineNonLeaseComponents;
      _blockedGstCtrl.text = c.nonRecoverableGstRate > 0 ? c.nonRecoverableGstRate.toString() : '';
      _selectedScope = c.scope;
      _selectedFrequency = c.paymentFrequency;
      _selectedPaymentTiming = c.paymentTiming;
      _customPaymentDay = c.paymentDayOfMonth;
      _selectedIbrType = c.ibrType;
    });
    _isSyncingTenure = false;
  }

  @override
  void dispose() {
    _termCtrl.removeListener(_updateEndDate);
    for (final s in _slabRows) {
      s.dispose();
    }
    super.dispose();
  }

  void _updateEndDate() {
    if (_isSyncingTenure) return;
    final startDate = parseFlexibleDate(_commencementCtrl.text);
    final term = int.tryParse(_termCtrl.text.trim());
    if (startDate != null && term != null && term > 0) {
      _isSyncingTenure = true;
      final endDate = computeInclusiveEndDate(startDate, term);
      _endDateCtrl.text = formatDateDdMmYyyy(endDate);
      _syncSlabBoundaries(startDate, endDate);
      _isSyncingTenure = false;
      if (mounted) setState(() {});
    } else if (_termCtrl.text.trim().isEmpty && _commencementCtrl.text.trim().isNotEmpty) {
      _isSyncingTenure = true;
      _endDateCtrl.text = '';
      _isSyncingTenure = false;
      if (mounted) setState(() {});
    }
  }

  void _onStartDateChanged(DateTime? picked) {
    if (_isSyncingTenure) return;
    _isSyncingTenure = true;
    if (picked != null) {
      _commencementCtrl.text = formatDateDdMmYyyy(picked);
    }
    final start = picked ?? parseFlexibleDate(_commencementCtrl.text);
    final end = parseFlexibleDate(_endDateCtrl.text);
    final term = int.tryParse(_termCtrl.text.trim());
    if (start != null && end != null && !end.isBefore(start)) {
      final summary = computeTenureSummary(start, end);
      if (summary.months > 0) {
        _termCtrl.text = summary.months.toString();
      }
      _syncSlabBoundaries(start, end);
    } else if (start != null && term != null && term > 0) {
      final newEnd = computeInclusiveEndDate(start, term);
      _endDateCtrl.text = formatDateDdMmYyyy(newEnd);
      _syncSlabBoundaries(start, newEnd);
    }
    _isSyncingTenure = false;
    setState(() {});
  }

  void _onEndDateChanged(DateTime? picked) {
    if (_isSyncingTenure) return;
    _isSyncingTenure = true;
    if (picked != null) {
      _endDateCtrl.text = formatDateDdMmYyyy(picked);
    }
    final start = parseFlexibleDate(_commencementCtrl.text);
    final end = picked ?? parseFlexibleDate(_endDateCtrl.text);
    if (start != null && end != null && !end.isBefore(start)) {
      final summary = computeTenureSummary(start, end);
      if (summary.months > 0) {
        _termCtrl.text = summary.months.toString();
      }
      _syncSlabBoundaries(start, end);
    }
    _isSyncingTenure = false;
    setState(() {});
  }

  void _syncSlabBoundaries(DateTime start, DateTime end) {
    if (_slabRows.isEmpty) return;
    _isSyncingSlab = true;
    _slabRows.first.fromCtrl.text = formatDateDdMmYyyy(start);
    _slabRows.last.toCtrl.text = formatDateDdMmYyyy(end);
    _refreshSlabMonths(0);
    _refreshSlabMonths(_slabRows.length - 1);
    _isSyncingSlab = false;
  }

  void _refreshSlabMonths(int index) {
    if (index < 0 || index >= _slabRows.length) return;
    final s = parseFlexibleDate(_slabRows[index].fromCtrl.text);
    final e = parseFlexibleDate(_slabRows[index].toCtrl.text);
    if (s != null && e != null && !e.isBefore(s)) {
      final t = computeTenureSummary(s, e);
      _slabRows[index].monthsCtrl.text = t.months > 0 ? t.months.toString() : '';
    }
  }

  void _onSlabFromChanged(int index, DateTime? picked) {
    if (_isSyncingSlab) return;
    _isSyncingSlab = true;
    if (picked != null) {
      _slabRows[index].fromCtrl.text = formatDateDdMmYyyy(picked);
    }
    final d = picked ?? parseFlexibleDate(_slabRows[index].fromCtrl.text);
    if (d != null) {
      if (index > 0) {
        final prevEnd = DateTime(d.year, d.month, d.day - 1);
        _slabRows[index - 1].toCtrl.text = formatDateDdMmYyyy(prevEnd);
        _refreshSlabMonths(index - 1);
      }
      _refreshSlabMonths(index);
    }
    _isSyncingSlab = false;
    setState(() {});
  }

  void _onSlabMonthsChanged(int index, String raw) {
    if (_isSyncingSlab) return;
    final mos = int.tryParse(raw.trim());
    final start = parseFlexibleDate(_slabRows[index].fromCtrl.text);
    if (mos == null || mos <= 0 || start == null) return;
    _isSyncingSlab = true;
    final newEnd = computeInclusiveEndDate(start, mos);
    _slabRows[index].toCtrl.text = formatDateDdMmYyyy(newEnd);
    if (index + 1 < _slabRows.length) {
      final nextStart = DateTime(newEnd.year, newEnd.month, newEnd.day + 1);
      _slabRows[index + 1].fromCtrl.text = formatDateDdMmYyyy(nextStart);
      _refreshSlabMonths(index + 1);
    } else {
      // Last slab months changed -> also sync Lease End Date & Tenure!
      _isSyncingTenure = true;
      _endDateCtrl.text = formatDateDdMmYyyy(newEnd);
      final leaseStart = parseFlexibleDate(_commencementCtrl.text);
      if (leaseStart != null && !newEnd.isBefore(leaseStart)) {
        _termCtrl.text = computeTenureSummary(leaseStart, newEnd).months.toString();
      }
      _isSyncingTenure = false;
    }
    _isSyncingSlab = false;
    setState(() {});
  }

  void _onSlabToChanged(int index, DateTime? picked) {
    if (_isSyncingSlab) return;
    _isSyncingSlab = true;
    if (picked != null) {
      _slabRows[index].toCtrl.text = formatDateDdMmYyyy(picked);
    }
    final d = picked ?? parseFlexibleDate(_slabRows[index].toCtrl.text);
    if (d != null) {
      _refreshSlabMonths(index);
      if (index + 1 < _slabRows.length) {
        final nextStart = DateTime(d.year, d.month, d.day + 1);
        _slabRows[index + 1].fromCtrl.text = formatDateDdMmYyyy(nextStart);
        _refreshSlabMonths(index + 1);
      }
    }
    _isSyncingSlab = false;
    setState(() {});
  }

  Future<void> _showPasteSlabsDialog() async {
    final pasteCtrl = TextEditingController();
    final rawText = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paste Rent Schedule from Excel'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Copy rows directly from Excel and paste below (Tab or Comma separated).\n'
                'Formats accepted:\n'
                '• From Date | To Date | Rent (₹) | Remark\n'
                '• From Date | Rent (₹)  (To Dates auto-chain to the next slab & Lease End Date)',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF475569), height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pasteCtrl,
                maxLines: 8,
                decoration: const InputDecoration(
                  hintText:
                      '01-04-2019\t31-10-2021\t1,39,475\tBase Rent\n'
                      '01-11-2021\t31-10-2023\t1,60,396\t1st Escalation\n'
                      '01-11-2023\t31-10-2025\t1,84,456\t2nd Escalation\n'
                      '01-11-2025\t31-12-2027\t2,12,124\tFinal Slab',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, pasteCtrl.text),
            icon: const Icon(Icons.paste, size: 16),
            label: const Text('Apply Slabs'),
          ),
        ],
      ),
    );
    pasteCtrl.dispose();
    if (rawText == null || rawText.trim().isEmpty) return;

    final parsedRows = <({DateTime from, DateTime? to, double amount, String label})>[];
    for (final rawLine in rawText.split(RegExp(r'\r?\n'))) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final cols = line.contains('\t')
          ? line.split('\t').map((e) => e.trim()).toList()
          : line.split(',').map((e) => e.trim()).toList();
      if (cols.length < 2) continue;

      final from = parseFlexibleDate(cols[0]);
      if (from == null) continue; // skip header row automatically

      final secondAsDate = parseFlexibleDate(cols[1]);
      if (secondAsDate != null && cols.length >= 3) {
        final amt = parseInrOrZero(cols[2]);
        final label = cols.length >= 4 ? cols[3] : '';
        parsedRows.add((from: from, to: secondAsDate, amount: amt, label: label));
      } else {
        final amt = parseInrOrZero(cols[1]);
        final label = cols.length >= 3 ? cols[2] : '';
        parsedRows.add((from: from, to: null, amount: amt, label: label));
      }
    }

    if (parsedRows.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not detect any valid date + rent rows. Use DD-MM-YYYY dates.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    parsedRows.sort((a, b) => a.from.compareTo(b.from));
    final leaseEnd = parseFlexibleDate(_endDateCtrl.text);

    _isSyncingTenure = true;
    for (final s in _slabRows) {
      s.dispose();
    }
    _slabRows.clear();

    for (int i = 0; i < parsedRows.length; i++) {
      final cur = parsedRows[i];
      DateTime? effectiveTo = cur.to;
      if (effectiveTo == null) {
        if (i + 1 < parsedRows.length) {
          final nxt = parsedRows[i + 1].from;
          effectiveTo = DateTime(nxt.year, nxt.month, nxt.day - 1);
        } else {
          effectiveTo = leaseEnd;
        }
      }
      _slabRows.add(
        _RentSlabRowState(
          from: formatDateDdMmYyyy(cur.from),
          to: formatDateDdMmYyyy(effectiveTo),
          amount: formatInr(cur.amount),
          label: cur.label.isNotEmpty
              ? cur.label
              : (cur.amount == 0 ? 'Rent-Free Holiday' : (i == 0 ? 'Base Rent' : 'Escalation $i')),
        ),
      );
    }

    // Sync lease start/end/tenure if blank or from pasted schedule
    _commencementCtrl.text = formatDateDdMmYyyy(parsedRows.first.from);
    final lastTo = parseFlexibleDate(_slabRows.last.toCtrl.text);
    if (lastTo != null) {
      _endDateCtrl.text = formatDateDdMmYyyy(lastTo);
      _termCtrl.text = computeTenureSummary(parsedRows.first.from, lastTo).months.toString();
    }
    _rentCtrl.text = formatInr(parsedRows.first.amount);
    _rentScheduleMode = 'CUSTOM_SLABS';
    _isSyncingTenure = false;
    setState(() {});
  }

  void _ensureInitialSlabs() {
    final start = parseFlexibleDate(_commencementCtrl.text) ?? DateTime.now();
    final term = int.tryParse(_termCtrl.text.trim()) ?? 36;
    final end = parseFlexibleDate(_endDateCtrl.text) ??
        computeInclusiveEndDate(start, term);
    final baseRent = tryParseInr(_rentCtrl.text);
    final rentStr = baseRent != null && baseRent > 0 ? formatInr(baseRent) : '';
    if (_slabRows.isEmpty) {
      _slabRows.add(
        _RentSlabRowState(
          from: formatDateDdMmYyyy(start),
          to: formatDateDdMmYyyy(end),
          amount: rentStr,
          label: 'Base Rent',
        ),
      );
      return;
    }
    // If there is only a single unedited starter slab, keep its dates/rent in sync with the header inputs
    if (_slabRows.length == 1) {
      _isSyncingSlab = true;
      _slabRows.first.fromCtrl.text = formatDateDdMmYyyy(start);
      _slabRows.first.toCtrl.text = formatDateDdMmYyyy(end);
      if (_slabRows.first.amountCtrl.text.trim().isEmpty && rentStr.isNotEmpty) {
        _slabRows.first.amountCtrl.text = rentStr;
      }
      _refreshSlabMonths(0);
      _isSyncingSlab = false;
    }
  }

  void _addSlabRow({bool isRentFree = false}) {
    final end = parseFlexibleDate(_endDateCtrl.text);
    final start = parseFlexibleDate(_commencementCtrl.text) ?? DateTime.now();
    DateTime newFrom = start;
    String newTo = end != null ? formatDateDdMmYyyy(end) : '';
    String defaultAmt = isRentFree ? '0' : '';

    if (_slabRows.isNotEmpty) {
      final prevRow = _slabRows.last;
      final prevFrom = parseFlexibleDate(prevRow.fromCtrl.text) ?? start;
      final candidateFrom = addMonthsClamped(prevFrom, 12);
      if (end != null && candidateFrom.isBefore(end)) {
        newFrom = candidateFrom;
      } else {
        newFrom = DateTime(prevFrom.year, prevFrom.month + 1, prevFrom.day);
      }
      final prevEnd = DateTime(newFrom.year, newFrom.month, newFrom.day - 1);
      if (!prevEnd.isBefore(prevFrom)) {
        prevRow.toCtrl.text = formatDateDdMmYyyy(prevEnd);
      }
      if (!isRentFree) {
        final prevAmt = parseInrOrZero(prevRow.amountCtrl.text);
        if (prevAmt > 0) {
          defaultAmt = formatInr(prevAmt);
        }
      }
    }

    setState(() {
      _slabRows.add(
        _RentSlabRowState(
          from: formatDateDdMmYyyy(newFrom),
          to: newTo,
          amount: defaultAmt,
          label: isRentFree
              ? 'Rent-Free Holiday'
              : 'Escalation ${_slabRows.length}',
        ),
      );
      if (_slabRows.length >= 2) {
        _refreshSlabMonths(_slabRows.length - 2);
      }
      _refreshSlabMonths(_slabRows.length - 1);
    });
  }

  void _applyQuickEscalation(int index, double pct) {
    double prevAmt = 0;
    for (int i = index - 1; i >= 0; i--) {
      final amt = parseInrOrZero(_slabRows[i].amountCtrl.text);
      if (amt > 0) {
        prevAmt = amt;
        break;
      }
    }
    if (prevAmt <= 0) return;
    final stepped = (prevAmt * (1 + pct / 100)).round();
    setState(() {
      _slabRows[index].amountCtrl.text = formatInr(stepped);
      if (_slabRows[index].labelCtrl.text.trim().isEmpty ||
          _slabRows[index].labelCtrl.text.contains('Holiday')) {
        _slabRows[index].labelCtrl.text = '+${pct.toStringAsFixed(0)}% Escalation';
      }
    });
  }

  void _removeSlabRow(int index) {
    if (_slabRows.length <= 1) return;
    setState(() {
      final removed = _slabRows.removeAt(index);
      removed.dispose();
      // Keep adjacent dates contiguous & refresh auto-months
      if (index > 0 && index < _slabRows.length) {
        final nextStart = parseFlexibleDate(_slabRows[index].fromCtrl.text);
        if (nextStart != null) {
          _slabRows[index - 1].toCtrl.text = formatDateDdMmYyyy(
            DateTime(nextStart.year, nextStart.month, nextStart.day - 1),
          );
          _refreshSlabMonths(index - 1);
        }
      } else if (index == _slabRows.length && _endDateCtrl.text.isNotEmpty) {
        _slabRows.last.toCtrl.text = _endDateCtrl.text;
        _refreshSlabMonths(_slabRows.length - 1);
      } else if (index == 0 && _commencementCtrl.text.isNotEmpty) {
        _slabRows.first.fromCtrl.text = _commencementCtrl.text;
        _refreshSlabMonths(0);
      }
    });
  }

  void _generateSlabsFromFormula() {
    final start = parseFlexibleDate(_commencementCtrl.text);
    final term = int.tryParse(_termCtrl.text.trim()) ?? 36;
    final end = parseFlexibleDate(_endDateCtrl.text) ??
        (start != null ? computeInclusiveEndDate(start, term) : null);
    final baseRent = parseInrOrZero(_rentCtrl.text);
    final escPct = double.tryParse(_escalationRateCtrl.text.trim()) ?? 0;
    final freqMonths = int.tryParse(_escalationFreqCtrl.text.trim()) ?? 12;

    if (start == null || end == null || baseRent <= 0 || freqMonths <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter Start Date, End Date/Term, Base Rent, and Escalation Frequency first.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    for (final s in _slabRows) {
      s.dispose();
    }
    _slabRows.clear();

    DateTime cursor = start;
    double currentRent = baseRent;
    int step = 0;
    while (!cursor.isAfter(end)) {
      final nextBoundary = addMonthsClamped(cursor, freqMonths);
      final slabEndCandidate = DateTime(
        nextBoundary.year,
        nextBoundary.month,
        nextBoundary.day - 1,
      );
      final slabEnd = slabEndCandidate.isAfter(end) ? end : slabEndCandidate;
      _slabRows.add(
        _RentSlabRowState(
          from: formatDateDdMmYyyy(cursor),
          to: formatDateDdMmYyyy(slabEnd),
          amount: formatInr(currentRent.round()),
          label: step == 0
              ? 'Base Rent'
              : 'Escalation $step (+${escPct.toStringAsFixed(escPct % 1 == 0 ? 0 : 1)}%)',
        ),
      );
      cursor = DateTime(slabEnd.year, slabEnd.month, slabEnd.day + 1);
      currentRent = currentRent * (1 + escPct / 100);
      step += 1;
      if (step > 40) break;
    }

    setState(() {
      _rentScheduleMode = 'CUSTOM_SLABS';
    });
  }

  void _loadMultiSlabExample() {
    _isSyncingTenure = true;
    for (final s in _slabRows) {
      s.dispose();
    }
    _slabRows.clear();
    setState(() {
      _titleCtrl.text = 'Office Lease — Multi-Slab Example (2019–2027)';
      _refCtrl.text = 'DEED-2019-01';
      _vendorCtrl.text = 'Sample Commercial Landlord Pvt Ltd';
      _selectedScope = 'PROPERTY';
      _selectedFrequency = 'MONTHLY';
      _selectedPaymentTiming = 'BEGINNING';
      _selectedIbrType = 'ANNUALISED';
      _commencementCtrl.text = '01-04-2019';
      _endDateCtrl.text = '31-12-2027';
      _termCtrl.text = '105';
      _rentCtrl.text = '1,39,475';
      _rateCtrl.text = '8';
      _rentScheduleMode = 'CUSTOM_SLABS';
      _slabRows.addAll([
        _RentSlabRowState(
          from: '01-04-2019',
          to: '31-10-2021',
          amount: '1,39,475',
          label: 'Base Rent',
        ),
        _RentSlabRowState(
          from: '01-11-2021',
          to: '31-10-2023',
          amount: '1,60,396',
          label: '1st Escalation (+15%)',
        ),
        _RentSlabRowState(
          from: '01-11-2023',
          to: '31-10-2025',
          amount: '1,84,456',
          label: '2nd Escalation (+15%)',
        ),
        _RentSlabRowState(
          from: '01-11-2025',
          to: '31-12-2027',
          amount: '2,12,124',
          label: 'Final Slab (last pay 01-12-2027)',
        ),
      ]);
    });
    _isSyncingTenure = false;
  }

  List<RentSlabModel> _collectRentSlabs() {
    if (_rentScheduleMode != 'CUSTOM_SLABS') return const [];
    final slabs = <RentSlabModel>[];
    for (final r in _slabRows) {
      final fromIso = normalizeToIsoDateOrEmpty(r.fromCtrl.text);
      if (fromIso.isEmpty) continue;
      final toIso = normalizeToIsoDateOrEmpty(r.toCtrl.text);
      slabs.add(
        RentSlabModel(
          fromDate: fromIso,
          toDate: toIso.isNotEmpty ? toIso : null,
          amount: parseInrOrZero(r.amountCtrl.text),
          label: r.labelCtrl.text.trim(),
        ),
      );
    }
    slabs.sort((a, b) => a.fromDate.compareTo(b.fromDate));
    return slabs;
  }

  String _computeLastAdvancePaymentDateLabel() {
    if (_selectedPaymentTiming != 'BEGINNING') return '';
    final start = parseFlexibleDate(_commencementCtrl.text);
    final end = parseFlexibleDate(_endDateCtrl.text);
    if (start == null || end == null || end.isBefore(start)) return '';
    final summary = computeTenureSummary(start, end);
    if (summary.months < 1) return '';
    final mpp = _selectedFrequency == 'ANNUAL'
        ? 12
        : _selectedFrequency == 'SEMI_ANNUAL'
            ? 6
            : _selectedFrequency == 'QUARTERLY'
                ? 3
                : 1;
    final totalPeriods = (summary.months / mpp).round().clamp(1, 1200);
    final lastPayDate = addMonthsClamped(start, mpp * (totalPeriods - 1));
    return formatDateDdMmYyyy(lastPayDate);
  }

  void _saveAsDraft() {
    final slabs = _collectRentSlabs();
    final baseRent = slabs.isNotEmpty
        ? slabs.first.amount
        : parseInrOrZero(_rentCtrl.text);
    final draft = LeaseContractModel(
      id: _editingContractId,
      title: _titleCtrl.text.isEmpty ? 'Untitled Draft' : _titleCtrl.text,
      contractReference: _refCtrl.text,
      vendor: _vendorCtrl.text,
      termMonths: int.tryParse(_termCtrl.text.trim()) ?? 0,
      monthlyPayment: baseRent,
      discountRate: double.tryParse(_rateCtrl.text.trim()) ?? 0,
      initialLiability: 0,
      initialROU: 0,
      scope: _selectedScope,
      paymentFrequency: _selectedFrequency,
      paymentTiming: _selectedPaymentTiming,
      paymentDayOfMonth: _customPaymentDay,
      ibrType: _selectedIbrType,
      commencementDate: parseFlexibleDate(_commencementCtrl.text),
      endDate: parseFlexibleDate(_endDateCtrl.text),
      possessionDate: _hasEarlierPossession
          ? parseFlexibleDate(_possessionDateCtrl.text)
          : null,
      rentScheduleMode: _rentScheduleMode,
      rentSlabs: slabs,
      advanceAdjustedPeriods:
          int.tryParse(_advanceAdjustedPeriodsCtrl.text.trim()) ?? 0,
      securityDeposit: parseInrOrZero(_depositCtrl.text),
      initialDirectCosts: parseInrOrZero(_directCostsCtrl.text),
      leaseIncentives: parseInrOrZero(_incentivesCtrl.text),
      restorationCosts: parseInrOrZero(_restorationCtrl.text),
      extensionMonths: int.tryParse(_extensionCtrl.text.trim()) ?? 0,
      status: 'DRAFT',
      schedule: [],
      assetDetails: _buildAssetDetails(), // New feature
    );

    if (_editingContractId != null) {
      ref.read(leaseContractsProvider.notifier).updateContract(draft.id, draft);
    } else {
      ref.read(leaseContractsProvider.notifier).addContract(draft);
    }

    _resetForm();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Saved as draft'),
        backgroundColor: Colors.blue,
      ),
    );
  }

  Map<String, dynamic> _buildAssetDetails() {
    if (_selectedScope == 'PROPERTY') {
      return {'area': _propAreaCtrl.text, 'ratePerUnit': _propRateCtrl.text};
    } else if (_selectedScope == 'VEHICLE') {
      return {
        'make': _vehMakeCtrl.text,
        'model': _vehModelCtrl.text,
        'registration': _vehRegCtrl.text,
      };
    } else if (_selectedScope == 'EQUIPMENT') {
      return {'make': _eqMakeCtrl.text, 'serial': _eqSerialCtrl.text};
    }
    return {};
  }

  Future<void> _computeAndAdd() async {
    final subData = ref.read(subscriptionProvider).value;
    if (subData == null) return;
    final portfolio = ref.read(leaseContractsProvider);
    final maxLimit = subData.currentPlan.maxLeases;

    if (portfolio.length >= maxLimit) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Contract limit reached for your plan. Please upgrade to add more.',
          ),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    final slabs = _collectRentSlabs();
    final parsedStart = parseFlexibleDate(_commencementCtrl.text);
    final parsedEnd = parseFlexibleDate(_endDateCtrl.text);
    final parsedPossession = _hasEarlierPossession
        ? parseFlexibleDate(_possessionDateCtrl.text)
        : null;
    final parsedTerm = int.tryParse(_termCtrl.text.trim()) ??
        (parsedStart != null && parsedEnd != null
            ? computeTenureSummary(parsedStart, parsedEnd).months
            : 0);
    final baseRent = _rentScheduleMode == 'CUSTOM_SLABS'
        ? (slabs.isNotEmpty ? slabs.first.amount : 0.0)
        : (tryParseInr(_rentCtrl.text) ?? 0.0);
    final parsedRate = double.tryParse(_rateCtrl.text.trim());

    if (_titleCtrl.text.trim().isEmpty ||
        parsedStart == null ||
        parsedTerm <= 0 ||
        parsedRate == null ||
        (_rentScheduleMode == 'CUSTOM_SLABS' && slabs.isEmpty) ||
        (_rentScheduleMode != 'CUSTOM_SLABS' &&
            tryParseInr(_rentCtrl.text) == null)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please fill Title, Lease Start Date (DD-MM-YYYY), End Date or Tenure, Rent Amount, and Annual Discount Rate.',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final advAdjPeriods =
          int.tryParse(_advanceAdjustedPeriodsCtrl.text.trim()) ?? 0;
      final data = LeaseFormData(
        title: _titleCtrl.text.trim(),
        contractReference: _refCtrl.text.trim(),
        vendor: _vendorCtrl.text.trim(),
        scope: _selectedScope,
        leaseTermMonths: parsedTerm,
        monthlyPayment: baseRent,
        initialDiscountRate: parsedRate,
        commencementDate: parsedStart,
        endDate: parsedEnd,
        possessionDate: parsedPossession,
        rentSlabs: slabs.isNotEmpty ? slabs.map((s) => s.toJson()).toList() : null,
        advanceAdjustedPeriods: advAdjPeriods,
        initialDirectCosts: parseInrOrZero(_directCostsCtrl.text),
        prepaidLeasePayments: parseInrOrZero(_prepaidRentCtrl.text),
        leaseIncentives: parseInrOrZero(_incentivesCtrl.text),
        restorationCosts: parseInrOrZero(_restorationCtrl.text),
        restorationDiscountRate: double.tryParse(_restorationRateCtrl.text),
        securityDeposit: parseInrOrZero(_depositCtrl.text),
        securityDepositRate: double.tryParse(_depositRateCtrl.text),
        paymentFrequency: _selectedFrequency,
        paymentTiming: _selectedPaymentTiming,
        paymentDayOfMonth: _customPaymentDay,
        ibrType: _selectedIbrType,
        rentFreePeriods: _rentScheduleMode == 'CUSTOM_SLABS'
            ? 0
            : (int.tryParse(_rentFreeCtrl.text.trim()) ?? 0),
        escalationRate: _rentScheduleMode == 'PERCENT_ESCALATION'
            ? (double.tryParse(_escalationRateCtrl.text.trim()) ?? 0)
            : 0,
        escalationFrequencyMonths:
            int.tryParse(_escalationFreqCtrl.text.trim()) ?? 12,
        nonLeaseComponent: parseInrOrZero(_nonLeaseCamCtrl.text),
        combineNonLeaseComponents: _combineNonLease,
        nonRecoverableGstRate: double.tryParse(_blockedGstCtrl.text) ?? 0,
        recoverableGstRate: double.tryParse(_recoverableGstCtrl.text) ?? 0,
        tdsRate194I: double.tryParse(_tds194ICtrl.text) ?? 0,
        extensionMonths: int.tryParse(_extensionCtrl.text.trim()) ?? 0,
        extensionReasonablyCertain: _extensionCertain,
        purchaseOptionPrice: parseInrOrZero(_purchaseOptionCtrl.text),
        purchaseOptionReasonablyCertain: _purchaseOptionCertain,
        ownershipTransfers: _ownershipTransfers,
        underlyingAssetUsefulLifeMonths: int.tryParse(_usefulLifeCtrl.text),
        residualValueGuarantee: parseInrOrZero(_rvgCtrl.text),
        applyShortTermExemption: _applyShortTermExemption,
        applyLowValueExemption: _applyLowValueExemption,
        includeJournals: true,
      );

      final result = await LeaseApiService.calculateLease(data);
      // New leases are synced by the provider (single write). Drafts being
      // promoted via edit are written here because updateContract() is local-only.
      if (_editingContractId != null) {
        LeaseApiService.persistLeaseToBackend(data);
      }

      final summary = result['summary'] as Map<String, dynamic>;
      final contract = LeaseContractModel(
        id: _editingContractId,
        title: data.title,
        contractReference: _refCtrl.text,
        vendor: _vendorCtrl.text,
        termMonths: (summary['effectiveTermMonths'] as num?)?.toInt() ??
            data.leaseTermMonths,
        monthlyPayment: data.monthlyPayment,
        discountRate: data.initialDiscountRate,
        initialLiability: (summary['initialLiability'] as num).toDouble(),
        initialROU: (summary['initialROU'] as num).toDouble(),
        schedule: (result['schedule'] as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        securityDepositSchedule:
            ((result['securityDepositSchedule'] as List?) ?? [])
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList(),
        restorationSchedule: ((result['restorationSchedule'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        journals: result['journals'] is Map
            ? Map<String, dynamic>.from(result['journals'] as Map)
            : null,
        commencementDate: data.commencementDate,
        endDate: parsedEnd ??
            (summary['endDate'] != null
                ? parseFlexibleDate(summary['endDate'].toString())
                : null),
        possessionDate: parsedPossession,
        rentScheduleMode: _rentScheduleMode,
        rentSlabs: slabs,
        advanceAdjustedPeriods: advAdjPeriods,
        scope: _selectedScope,
        paymentFrequency: _selectedFrequency,
        paymentTiming: _selectedPaymentTiming,
        paymentDayOfMonth: _customPaymentDay,
        ibrType: _selectedIbrType,
        securityDeposit: data.securityDeposit,
        securityDepositRate: data.securityDepositRate,
        initialDirectCosts: data.initialDirectCosts,
        prepaidLeasePayments: data.prepaidLeasePayments,
        leaseIncentives: data.leaseIncentives,
        restorationCosts: data.restorationCosts,
        restorationDiscountRate: data.restorationDiscountRate,
        extensionMonths: data.extensionMonths,
        extensionReasonablyCertain: data.extensionReasonablyCertain,
        rentFreePeriods: data.rentFreePeriods,
        escalationRate: data.escalationRate,
        escalationFrequencyMonths: data.escalationFrequencyMonths,
        nonLeaseComponent: data.nonLeaseComponent,
        combineNonLeaseComponents: data.combineNonLeaseComponents,
        nonRecoverableGstRate: data.nonRecoverableGstRate,
        recoverableGstRate: data.recoverableGstRate,
        tdsRate194I: data.tdsRate194I,
        purchaseOptionPrice: data.purchaseOptionPrice,
        purchaseOptionReasonablyCertain: data.purchaseOptionReasonablyCertain,
        ownershipTransfers: data.ownershipTransfers,
        usefulLifeMonths: data.underlyingAssetUsefulLifeMonths,
        residualValueGuarantee: data.residualValueGuarantee,
        applyShortTermExemption: data.applyShortTermExemption,
        applyLowValueExemption: data.applyLowValueExemption,
        isExempt: summary['isExempt'] == true,
        exemptionType: summary['exemptionType']?.toString() ?? 'NONE',
        status: 'ACTIVE',
        approvalStatus: 'PENDING_REVIEW',
        assetDetails: _buildAssetDetails(),
      );

      if (_editingContractId != null) {
        ref
            .read(leaseContractsProvider.notifier)
            .updateContract(contract.id, contract);
      } else {
        ref.read(leaseContractsProvider.notifier).addContract(contract);
      }

      final profile = ref.read(authProfileProvider).value;
      ref.read(auditServiceProvider).logEvent(
            action: 'LEASE_CREATED',
            details:
                'Created ${contract.title} (PV ₹${contract.initialLiability.toStringAsFixed(2)}, ROU ₹${contract.initialROU.toStringAsFixed(2)})',
            userId: profile?.uid ?? 'dev',
            userName: profile?.name ?? 'User',
            tenantId: profile?.tenantId ?? 'default',
          );

      if (!mounted) return;
      _resetForm();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lease generated successfully'),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _downloadBulkTemplate() async {
    try {
      await LeaseApiService.downloadBulkExcelTemplate();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Downloaded Excel template (Leases + Rent_Slabs + Instructions)'),
          backgroundColor: Color(0xFF10B981),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not download Excel template: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _uploadCSV() async {
    final subData = ref.read(subscriptionProvider).value;
    if (subData == null) return;

    if (subData.currentPlan.hasBulkImport != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Bulk upload requires the Professional or Enterprise plan. Please upgrade your subscription.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'xls', 'csv'],
        withData: true,
      );
      if (result == null || result.files.single.bytes == null) return;

      setState(() => _isLoading = true);
      final file = result.files.single;
      final isCsv = file.name.toLowerCase().endsWith('.csv');
      final parsed = await LeaseApiService.parseBulkWorkbook(
        fileName: file.name,
        fileBase64: isCsv ? null : base64Encode(file.bytes!),
        csvText: isCsv ? utf8.decode(file.bytes!, allowMalformed: true) : null,
      );

      final leases = ((parsed['leases'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      final warnings = ((parsed['warnings'] as List?) ?? [])
          .map((e) => e.toString())
          .toList();
      final slabCount = ((parsed['slabCount'] as num?) ?? 0).toInt();

      final portfolio = ref.read(leaseContractsProvider);
      final existingRefs = portfolio
          .map((c) => c.contractReference.trim().toUpperCase())
          .where((s) => s.isNotEmpty)
          .toSet();
      final existingTitles = portfolio
          .map((c) => c.title.trim().toLowerCase())
          .toSet();
      for (final l in leases) {
        final refCode = (l['contractReference'] ?? l['leaseId'] ?? '').toString().trim().toUpperCase();
        final t = (l['title'] ?? '').toString().trim().toLowerCase();
        if (refCode.isNotEmpty && existingRefs.contains(refCode)) {
          warnings.add('Duplicate Contract Reference "$refCode" (${l['title']}) already exists in your portfolio.');
        } else if (t.isNotEmpty && existingTitles.contains(t)) {
          warnings.add('Duplicate Lease Title "${l['title']}" already exists in your portfolio.');
        }
      }
      final maxLimit = subData.currentPlan.maxLeases;
      if (portfolio.length + leases.length > maxLimit) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Importing ${leases.length} leases would exceed your plan limit ($maxLimit).',
            ),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      // Show Validation Preview Dialog before computing all leases
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Preview Bulk Import — ${file.name}'),
          content: SizedBox(
            width: 720,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _chip('Leases Found', '${leases.length}', const Color(0xFF4F46E5)),
                      _chip('Custom Rent Slabs', '$slabCount', const Color(0xFF10B981)),
                      if (warnings.isNotEmpty)
                        _chip('Warnings', '${warnings.length}', const Color(0xFFF59E0B)),
                    ],
                  ),
                  if (warnings.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: warnings
                            .take(6)
                            .map(
                              (w) => Text(
                                '• $w',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      headingRowHeight: 36,
                      dataRowMinHeight: 34,
                      dataRowMaxHeight: 40,
                      columns: const [
                        DataColumn(label: Text('Lease')),
                        DataColumn(label: Text('Start → End')),
                        DataColumn(label: Text('Timing')),
                        DataColumn(label: Text('Base Rent / Slabs')),
                        DataColumn(label: Text('Rate')),
                      ],
                      rows: leases.take(15).map((l) {
                        final slabs = (l['rentSlabs'] as List?) ?? const [];
                        return DataRow(
                          cells: [
                            DataCell(Text(l['title']?.toString() ?? 'Untitled')),
                            DataCell(
                              Text(
                                '${formatDateStrDdMmYyyy(l['commencementDate'])} → ${l['endDate'] != null ? formatDateStrDdMmYyyy(l['endDate']) : '${l['leaseTermMonths'] ?? 36}m'}',
                              ),
                            ),
                            DataCell(Text(l['paymentTiming']?.toString() ?? 'END')),
                            DataCell(
                              Text(
                                slabs.isNotEmpty
                                    ? '₹${formatInr((l['monthlyPayment'] as num?) ?? 0)} (${slabs.length} slabs)'
                                    : '₹${formatInr((l['monthlyPayment'] as num?) ?? 0)}',
                              ),
                            ),
                            DataCell(Text('${l['initialDiscountRate'] ?? 8.5}%')),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                  if (leases.length > 15)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '...and ${leases.length - 15} more leases ready to compute.',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.calculate, size: 16),
              label: Text('Compute & Import ${leases.length} Leases'),
            ),
          ],
        ),
      );

      if (confirmed != true) return;

      setState(() => _isLoading = true);
      final apiResults = await LeaseApiService.bulkCalculate(leases);

      final newContracts = <LeaseContractModel>[];
      final failedRows = <String>[];
      for (var i = 0; i < apiResults.length; i++) {
        final res = apiResults[i];
        if (res['status'] == 'success') {
          final raw = leases[i];
          String status = 'ACTIVE';
          final modHistory = <LeaseModificationRecord>[];

          if (res['modificationHistory'] != null &&
              (res['modificationHistory'] as List).isNotEmpty) {
            status = 'MODIFIED';
            for (final m in (res['modificationHistory'] as List)) {
              final map = m as Map<String, dynamic>;
              modHistory.add(
                LeaseModificationRecord(
                  effectiveDate: DateTime.now(),
                  effectivePeriod: (map['effectivePeriod'] as num).toInt(),
                  previousLiability:
                      ((map['previousLiability'] as num?) ?? 0).toDouble(),
                  newLiability:
                      ((map['newLiability'] as num?) ?? 0).toDouble(),
                  rouAdjustment:
                      ((map['rouAdjustment'] as num?) ?? 0).toDouble(),
                  previousIBR: ((map['previousIBR'] as num?) ?? 0).toDouble(),
                  newIBR: ((map['newIBR'] as num?) ?? 0).toDouble(),
                  reason: map['reason']?.toString() ?? 'Bulk Import Modification',
                ),
              );
            }
          }

          final rawSlabs = (res['rentSlabs'] as List?) ?? (raw['rentSlabs'] as List?) ?? const [];
          final slabModels = rawSlabs
              .map((s) => RentSlabModel.fromJson(Map<String, dynamic>.from(s as Map)))
              .toList();

          final parsedEscRate = ((res['escalationRate'] ?? raw['escalationRate']) as num?)?.toDouble() ?? 0.0;
          final rawMode = (res['rentScheduleMode'] ?? raw['rentScheduleMode'])?.toString().toUpperCase();
          final resolvedMode = slabModels.isNotEmpty
              ? 'CUSTOM_SLABS'
              : (rawMode != null && rawMode.isNotEmpty
                  ? rawMode
                  : (parsedEscRate > 0 ? 'PERCENT_ESCALATION' : 'FIXED'));

          newContracts.add(
            LeaseContractModel(
              title: res['title']?.toString() ?? 'Imported Lease',
              contractReference: res['contractReference']?.toString() ?? '',
              vendor: res['vendor']?.toString() ?? raw['vendor']?.toString() ?? '',
              lessee: (res['lessee'] ?? raw['lessee'])?.toString(),
              currency: (res['currency'] ?? raw['currency'] ?? 'INR').toString().toUpperCase(),
              termMonths: ((res['termMonths'] as num?) ?? 36).toInt(),
              monthlyPayment: ((res['monthlyPayment'] as num?) ?? 0).toDouble(),
              discountRate: ((res['discountRate'] as num?) ?? 0).toDouble(),
              initialLiability: ((res['initialLiability'] as num?) ?? 0).toDouble(),
              initialROU: ((res['initialROU'] as num?) ?? 0).toDouble(),
              schedule: (res['schedule'] as List)
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList(),
              securityDepositSchedule: ((res['securityDepositSchedule'] as List?) ?? const [])
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList(),
              restorationSchedule: ((res['restorationSchedule'] as List?) ?? const [])
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList(),
              commencementDate: parseFlexibleDate(
                (res['commencementDate'] ?? raw['commencementDate'])?.toString(),
              ) ?? DateTime.now(),
              endDate: parseFlexibleDate(
                (res['endDate'] ?? raw['endDate'])?.toString(),
              ),
              possessionDate: parseFlexibleDate(
                (res['possessionDate'] ?? raw['possessionDate'])?.toString(),
              ),
              rentScheduleMode: resolvedMode,
              rentSlabs: slabModels,
              advanceAdjustedPeriods:
                  ((res['advanceAdjustedPeriods'] ?? raw['advanceAdjustedPeriods']) as num?)?.toInt() ?? 0,
              scope: (res['scope'] ?? raw['scope'] ?? 'PROPERTY').toString().toUpperCase(),
              paymentFrequency:
                  (res['paymentFrequency'] ?? raw['paymentFrequency'] ?? 'MONTHLY')
                      .toString()
                      .toUpperCase(),
              paymentTiming:
                  (res['paymentTiming'] ?? raw['paymentTiming'] ?? 'END')
                      .toString()
                      .toUpperCase(),
              paymentDayOfMonth: ((res['paymentDayOfMonth'] ?? raw['paymentDayOfMonth']) as num?)?.toInt(),
              ibrType: (res['ibrType'] ?? raw['ibrType'] ?? 'ANNUALISED')
                  .toString()
                  .toUpperCase(),
              escalationRate: parsedEscRate,
              escalationFrequencyMonths:
                  ((res['escalationFrequencyMonths'] ?? raw['escalationFrequencyMonths']) as num?)?.toInt() ?? 12,
              rentFreePeriods:
                  ((res['rentFreePeriods'] ?? raw['rentFreePeriods']) as num?)?.toInt() ?? 0,
              securityDeposit: ((res['securityDeposit'] ?? raw['securityDeposit']) as num?)?.toDouble() ?? 0.0,
              securityDepositRate: ((res['securityDepositRate'] ?? raw['securityDepositRate']) as num?)?.toDouble(),
              prepaidLeasePayments:
                  ((res['prepaidLeasePayments'] ?? raw['prepaidLeasePayments']) as num?)?.toDouble() ?? 0.0,
              initialDirectCosts: ((res['initialDirectCosts'] ?? raw['initialDirectCosts']) as num?)?.toDouble() ?? 0.0,
              leaseIncentives: ((res['leaseIncentives'] ?? raw['leaseIncentives']) as num?)?.toDouble() ?? 0.0,
              restorationCosts: ((res['restorationCosts'] ?? raw['restorationCosts']) as num?)?.toDouble() ?? 0.0,
              restorationDiscountRate:
                  ((res['restorationDiscountRate'] ?? raw['restorationDiscountRate']) as num?)?.toDouble(),
              nonLeaseComponent:
                  ((res['nonLeaseComponent'] ?? raw['nonLeaseComponent']) as num?)?.toDouble() ?? 0.0,
              combineNonLeaseComponents:
                  (res['combineNonLeaseComponents'] ?? raw['combineNonLeaseComponents']) == true,
              nonRecoverableGstRate:
                  ((res['nonRecoverableGstRate'] ?? raw['nonRecoverableGstRate']) as num?)?.toDouble() ?? 0.0,
              recoverableGstRate:
                  ((res['recoverableGstRate'] ?? raw['recoverableGstRate']) as num?)?.toDouble() ?? 0.0,
              tdsRate194I: ((res['tdsRate194I'] ?? raw['tdsRate194I']) as num?)?.toDouble() ?? 0.0,
              extensionMonths: ((res['extensionMonths'] ?? raw['extensionMonths']) as num?)?.toInt() ?? 0,
              extensionReasonablyCertain:
                  (res['extensionReasonablyCertain'] ?? raw['extensionReasonablyCertain']) == true,
              purchaseOptionPrice:
                  ((res['purchaseOptionPrice'] ?? raw['purchaseOptionPrice']) as num?)?.toDouble() ?? 0.0,
              purchaseOptionReasonablyCertain:
                  (res['purchaseOptionReasonablyCertain'] ?? raw['purchaseOptionReasonablyCertain']) == true,
              ownershipTransfers:
                  (res['ownershipTransfers'] ?? raw['ownershipTransfers']) == true,
              usefulLifeMonths:
                  ((res['usefulLifeMonths'] ?? raw['underlyingAssetUsefulLifeMonths']) as num?)?.toInt(),
              residualValueGuarantee:
                  ((res['residualValueGuarantee'] ?? raw['residualValueGuarantee']) as num?)?.toDouble() ?? 0.0,
              applyShortTermExemption:
                  (res['applyShortTermExemption'] ?? raw['applyShortTermExemption']) == true,
              applyLowValueExemption:
                  (res['applyLowValueExemption'] ?? raw['applyLowValueExemption']) == true,
              isExempt: res['isExempt'] == true,
              exemptionType: res['exemptionType']?.toString() ?? 'NONE',
              status: status,
              modificationHistory: modHistory,
            ),
          );
        } else {
          final errTitle = res['title']?.toString() ?? 'Row ${i + 2}';
          final errMsg = res['error']?.toString() ?? 'Calculation failed';
          failedRows.add('$errTitle: $errMsg');
        }
      }

      if (newContracts.isNotEmpty) {
        ref.read(leaseContractsProvider.notifier).addContracts(newContracts);
      }
      if (!mounted) return;
      if (failedRows.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              'Import Completed with ${failedRows.length} Error(s)',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Successfully imported ${newContracts.length} lease(s). The following row(s) could not be computed:',
                      style: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    ...failedRows.map(
                      (msg) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          '• $msg',
                          style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Imported ${newContracts.length} lease(s) successfully'),
            backgroundColor: const Color(0xFF10B981),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Import error: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showModifyDialog(LeaseContractModel contract) async {
    final result = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Amendment',
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            elevation: 16,
            child: SizedBox(
              width: MediaQuery.sizeOf(context).width.clamp(320.0, 800.0),
              height: double.infinity,
              child: UnifiedAmendmentScreen(contract: contract),
            ),
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        return SlideTransition(
          position:
              Tween<Offset>(
                begin: const Offset(1.0, 0.0),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: child,
        );
      },
    );

    if (result == true) {
      setState(() => _expandedContractId = null);
    }
  }

  // ─── Termination Accounting Logic ────────────────
  void _showTerminationDialog(LeaseContractModel c) {
    final now = DateTime.now();
    // Allow any date back to year 2000 (past/retrospective or pre-commencement cancellation)
    final minSelectableDate = DateTime(2000);
    DateTime termDate = DateTime(now.year, now.month, now.day);
    String reason = 'Early Exit / Mutual Agreement';
    double penalty = 0.0;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setStateDialog) {
            final termIso =
                '${termDate.year.toString().padLeft(4, '0')}-${termDate.month.toString().padLeft(2, '0')}-${termDate.day.toString().padLeft(2, '0')}';
            final isPreCommencement =
                c.commencementDate != null &&
                termDate.isBefore(
                  DateTime(
                    c.commencementDate!.year,
                    c.commencementDate!.month,
                    c.commencementDate!.day,
                  ),
                );

            double pvLiability = isPreCommencement ? 0.0 : c.initialLiability;
            double pvRou = isPreCommencement ? 0.0 : c.initialROU;
            int keepCount = 0;

            // Match carrying amounts by exact schedule date (matches terminateContract 1:1)
            if (!isPreCommencement && c.schedule.isNotEmpty) {
              final hasDates = c.schedule.every(
                (r) => r['date'] != null && r['date'].toString().length >= 10,
              );
              if (hasDates) {
                for (var i = 0; i < c.schedule.length; i++) {
                  final rDate = c.schedule[i]['date'].toString().substring(0, 10);
                  if (rDate.compareTo(termIso) <= 0) {
                    keepCount = i + 1;
                  } else {
                    break;
                  }
                }
              } else if (c.commencementDate != null) {
                final int divisor = c.paymentFrequency == 'ANNUAL'
                    ? 12
                    : c.paymentFrequency == 'SEMI_ANNUAL'
                    ? 6
                    : c.paymentFrequency == 'QUARTERLY'
                    ? 3
                    : 1;
                final int monthsElapsed =
                    (termDate.year - c.commencementDate!.year) * 12 +
                    termDate.month -
                    c.commencementDate!.month;
                keepCount = (monthsElapsed / divisor).floor().clamp(
                  0,
                  c.schedule.length,
                );
              }

              if (keepCount > 0) {
                final lastRow = c.schedule[keepCount - 1];
                pvLiability =
                    (lastRow['closingBalance'] as num?)?.toDouble() ??
                    c.initialLiability;
                pvRou =
                    (lastRow['closingRou'] as num?)?.toDouble() ?? c.initialROU;
              } else {
                pvLiability = c.initialLiability;
                pvRou = c.initialROU;
              }
            }

            final double liabRouDiff = pvLiability - pvRou;
            final double gainLoss = liabRouDiff - penalty;
            final bool isGain = gainLoss >= 0;

            return AlertDialog(
              title: Text('Terminate Lease: ${c.title}'),
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 24,
                vertical: 24,
              ),
              content: SizedBox(
                width: 600,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Termination Date',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      InkWell(
                        onTap: () async {
                          final d = await showDatePicker(
                            context: dialogContext,
                            initialDate: termDate.isBefore(minSelectableDate)
                                ? minSelectableDate
                                : termDate,
                            firstDate: minSelectableDate,
                            lastDate: DateTime(2050),
                          );
                          if (d != null) setStateDialog(() => termDate = d);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(formatDateDdMmYyyy(termDate)),
                              const Icon(Icons.calendar_today, size: 16, color: Color(0xFF64748B)),
                            ],
                          ),
                        ),
                      ),
                      if (isPreCommencement) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFFF59E0B)),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.info_outline, size: 16, color: Color(0xFF92400E)),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Selected date is before lease commencement. This records a pre-commencement cancellation (₹0 Liability & ROU derecognised).',
                                  style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else if (keepCount == 0) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF93C5FD)),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.info_outline, size: 16, color: Color(0xFF1D4ED8)),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Terminating at commencement (0 elapsed periods) — derecognises Initial Liability vs Initial ROU. Choose a later date to keep prior periods in the schedule.',
                                  style: TextStyle(fontSize: 12, color: Color(0xFF1E40AF)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else ...[
                        const SizedBox(height: 6),
                        Text(
                          'Keeps $keepCount historical period(s) in schedule; derecognises remaining balances on ${formatDateDdMmYyyy(termDate)}.',
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                        ),
                      ],
                      const SizedBox(height: 16),
                      const Text(
                        'Reason',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      DropdownButton<String>(
                        isExpanded: true,
                        value: reason,
                        items:
                            [
                                  'Early Exit / Mutual Agreement',
                                  'Breach of Contract',
                                  'Purchase Option Exercised',
                                  'End of Term',
                                  'Other',
                                ]
                                .map(
                                  (r) => DropdownMenuItem(
                                    value: r,
                                    child: Text(r),
                                  ),
                                )
                                .toList(),
                        onChanged: (v) {
                          if (v != null) setStateDialog(() => reason = v);
                        },
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Settlement/Penalty Paid (₹)',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextFormField(
                        keyboardType: TextInputType.number,
                        initialValue: '0',
                        onChanged: (v) => setStateDialog(
                          () => penalty = tryParseInr(v) ?? 0,
                        ),
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),

                      const SizedBox(height: 24),
                      const Divider(),
                      const SizedBox(height: 16),

                      const Text(
                        'Derecognition & Journal Entries (Ind AS 116)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 12),

                      Container(
                        padding: const EdgeInsets.all(16),
                        color: Colors.grey.shade50,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Dr Lease Liability'),
                                Text('₹${_fmtAmt(pvLiability)}'),
                              ],
                            ),
                            if (penalty > 0) ...[
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text('Cr Cash / Bank (Settlement)'),
                                  Text(
                                    '₹${_fmtAmt(penalty)}',
                                    style: const TextStyle(color: Colors.red),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Cr Right-of-Use Asset'),
                                Text('₹${_fmtAmt(pvRou)}'),
                              ],
                            ),
                            const Divider(height: 16, color: Colors.grey),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  isGain
                                      ? 'Cr Gain on Termination (P&L)'
                                      : 'Dr Loss on Termination (P&L)',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isGain ? Colors.green : Colors.red,
                                  ),
                                ),
                                Text(
                                  '₹${_fmtAmt(gainLoss.abs())}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: isGain ? Colors.green : Colors.red,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
                  onPressed: () {
                    // Enforce ICFR Period Close Lock if configured
                    final lockedIso = readLocalStorage('fintools_period_lock_until');
                    if (lockedIso != null && lockedIso.isNotEmpty) {
                      final lockedDt = DateTime.tryParse(lockedIso);
                      if (lockedDt != null && !termDate.isAfter(lockedDt)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Period is locked up to ${formatDateDdMmYyyy(lockedDt)}. Choose a termination date after the lock date.',
                            ),
                            backgroundColor: const Color(0xFFEF4444),
                          ),
                        );
                        return;
                      }
                    }

                    // Record termination via provider
                    ref
                        .read(leaseContractsProvider.notifier)
                        .terminateContract(
                          c.id,
                          terminationDate: termDate,
                          terminationReason: reason,
                          terminationGainLoss: gainLoss,
                          terminationPenalty: penalty,
                          terminationJournalEntries: [
                            {
                              'account': 'Lease Liability',
                              'dr': pvLiability,
                              'cr': 0,
                            },
                            {
                              'account': 'Right-of-Use Asset',
                              'dr': 0,
                              'cr': pvRou,
                            },
                            if (penalty > 0)
                              {'account': 'Cash/Bank', 'dr': 0, 'cr': penalty},
                            if (isGain)
                              {
                                'account': 'Gain on Termination',
                                'dr': 0,
                                'cr': gainLoss,
                              },
                            if (!isGain)
                              {
                                'account': 'Loss on Termination',
                                'dr': gainLoss.abs(),
                                'cr': 0,
                              },
                          ],
                        );

                    setState(() => _expandedContractId = null);
                    Navigator.pop(dialogContext);

                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Lease terminated and derecognized.',
                        ),
                        backgroundColor: Color(0xFF10B981),
                      ),
                    );
                  },
                  child: const Text(
                    'Confirm Termination',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _resetForm() {
    _isSyncingTenure = true;
    for (final s in _slabRows) {
      s.dispose();
    }
    _slabRows.clear();
    setState(() {
      _showCreateForm = false;
      _editingContractId = null;
      _titleCtrl.clear();
      _refCtrl.clear();
      _vendorCtrl.clear();
      _termCtrl.clear();
      _rentCtrl.clear();
      _rateCtrl.clear();
      _commencementCtrl.clear();
      _endDateCtrl.clear();
      _possessionDateCtrl.clear();
      _advanceAdjustedPeriodsCtrl.clear();
      _depositCtrl.clear();
      _directCostsCtrl.clear();
      _incentivesCtrl.clear();
      _restorationCtrl.clear();
      _extensionCtrl.clear();
      _prepaidRentCtrl.clear();
      _rentFreeCtrl.clear();
      _escalationRateCtrl.clear();
      _escalationFreqCtrl.text = '12';
      _nonLeaseCamCtrl.clear();
      _blockedGstCtrl.clear();
      _recoverableGstCtrl.text = '18';
      _tds194ICtrl.text = '10';
      _depositRateCtrl.clear();
      _restorationRateCtrl.clear();
      _purchaseOptionCtrl.clear();
      _usefulLifeCtrl.clear();
      _rvgCtrl.clear();
      _combineNonLease = false;
      _extensionCertain = false;
      _purchaseOptionCertain = false;
      _ownershipTransfers = false;
      _applyShortTermExemption = false;
      _applyLowValueExemption = false;
      _hasEarlierPossession = false;
      _rentScheduleMode = 'FIXED';

      _propAreaCtrl.clear();
      _propRateCtrl.clear();
      _vehMakeCtrl.clear();
      _vehModelCtrl.clear();
      _vehRegCtrl.clear();
      _eqMakeCtrl.clear();
      _eqSerialCtrl.clear();

      _selectedScope = 'PROPERTY';
      _selectedFrequency = 'MONTHLY';
      _selectedPaymentTiming = 'END';
      _selectedIbrType = 'ANNUALISED';
      _customPaymentDay = null;
    });
    _isSyncingTenure = false;
  }

  @override
  Widget build(BuildContext context) {
    final portfolio = ref.watch(leaseContractsProvider);
    final displayedContracts = portfolio.where((c) {
      if (_activeFilter == 'All') return true;
      if (_activeFilter == 'Active') return c.status == 'ACTIVE';
      if (_activeFilter == 'Modified') return c.status == 'MODIFIED';
      if (_activeFilter == 'Terminated') return c.status == 'TERMINATED';
      if (_activeFilter == 'Drafts') return c.status == 'DRAFT';
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: responsivePagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Lease Portfolio Manager',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Manage ${portfolio.length} active and draft contracts across all asset classes.',
                    style: const TextStyle(
                      color: Color(0xFF64748B),
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: _downloadBulkTemplate,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('Excel Template (200+)'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _uploadCSV,
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: const Text('Import Excel / CSV'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F46E5),
                      side: const BorderSide(color: Color(0xFF4F46E5)),
                    ),
                  ),
                  if (!_showCreateForm)
                    ElevatedButton.icon(
                      onPressed: () => setState(() => _showCreateForm = true),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add Contract'),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _resetForm,
                      icon: const Icon(Icons.close, size: 18),
                      label: const Text('Cancel Addition'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFEF4444),
                        side: const BorderSide(color: Color(0xFFEF4444)),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 32),
          if (_showCreateForm)
            _buildCreateForm()
          else ...[
            _buildFilters(),
            const SizedBox(height: 16),
            if (portfolio.isEmpty)
              _buildEmptyState()
            else
              _buildContractsTable(displayedContracts),
          ],
        ],
      ),
    );
  }

  // ─── Create/Edit Form ───────────────────────────

  Widget _buildCreateForm() {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 1200),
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
            Padding(
              padding: const EdgeInsets.all(24),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                    _editingContractId != null
                        ? 'Edit Draft Contract'
                        : 'Create New Lease Contract',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_savedTemplates.isNotEmpty) ...[
                        PopupMenuButton<Map<String, dynamic>>(
                          tooltip: 'Load a saved company lease template',
                          onSelected: _applySavedTemplate,
                          itemBuilder: (_) => _savedTemplates
                              .map(
                                (t) => PopupMenuItem<Map<String, dynamic>>(
                                  value: t,
                                  child: Text(t['name']?.toString() ?? 'Template'),
                                ),
                              )
                              .toList(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: const Color(0xFFC7D2FE)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.bookmarks_outlined, size: 16, color: Color(0xFF4F46E5)),
                                SizedBox(width: 6),
                                Text(
                                  'Use Saved Template',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF4F46E5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      OutlinedButton.icon(
                        onPressed: _showSaveTemplateDialog,
                        icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                        label: const Text('Save as Template'),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: _resetForm,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Padding(
              padding: responsivePagePadding(context),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildQuickStartBanner(),
                  const SizedBox(height: 20),
                  const Text(
                    'Basic Information',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ResponsiveGrid(
                    desktopCols: 3,
                    tabletCols: 2,
                    mobileCols: 1,
                    children: [
                      _field('Contract Title *', _titleCtrl),
                      _field('Reference No.', _refCtrl),
                      _field('Vendor / Lessor Name', _vendorCtrl),
                      _dropdown(
                        'Asset Scope',
                        _selectedScope,
                        ['PROPERTY', 'VEHICLE', 'EQUIPMENT', 'OTHER'],
                        (val) => setState(() => _selectedScope = val!),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Lease Period (Auto-Linked: edit End Date or Months — the other updates automatically)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ResponsiveGrid(
                    desktopCols: 3,
                    tabletCols: 2,
                    mobileCols: 1,
                    children: [
                      _dateField(
                        'Lease Start Date (DD-MM-YYYY) *',
                        _commencementCtrl,
                        hintText: '01-04-2019',
                        onChanged: _onStartDateChanged,
                      ),
                      _dateField(
                        'Lease End Date (DD-MM-YYYY) *',
                        _endDateCtrl,
                        hintText: '31-12-2027',
                        onChanged: _onEndDateChanged,
                      ),
                      _field(
                        'Lease Tenure (Months) *',
                        _termCtrl,
                        isNumber: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildTenureSummaryBanner(),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _hasEarlierPossession,
                    onChanged: (v) => setState(() {
                      _hasEarlierPossession = v == true;
                      if (!_hasEarlierPossession) _possessionDateCtrl.clear();
                    }),
                    title: const Text(
                      'Possession / keys received earlier for rent-free fit-out? (Depreciation starts on possession date)',
                      style: TextStyle(fontSize: 13, color: Color(0xFF334155)),
                    ),
                  ),
                  if (_hasEarlierPossession) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: 340,
                      child: _dateField(
                        'Possession / Fit-Out Start Date (DD-MM-YYYY)',
                        _possessionDateCtrl,
                        hintText: '01-02-2019',
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],

                  // --- Scope specific details ---
                  if (_selectedScope != 'OTHER') ...[
                    const SizedBox(height: 28),
                    Text(
                      '$_selectedScope Details',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF334155),
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (_selectedScope == 'PROPERTY')
                      ResponsiveGrid(
                        desktopCols: 3,
                        tabletCols: 2,
                        mobileCols: 1,
                        children: [
                          _field('Area (sq ft/m²)', _propAreaCtrl),
                          _field('Rate per unit (₹)', _propRateCtrl),
                        ],
                      ),

                    if (_selectedScope == 'VEHICLE')
                      ResponsiveGrid(
                        desktopCols: 3,
                        tabletCols: 2,
                        mobileCols: 1,
                        children: [
                          _field('Make', _vehMakeCtrl),
                          _field('Model', _vehModelCtrl),
                          _field('Registration No.', _vehRegCtrl),
                        ],
                      ),

                    if (_selectedScope == 'EQUIPMENT')
                      ResponsiveGrid(
                        desktopCols: 3,
                        tabletCols: 2,
                        mobileCols: 1,
                        children: [
                          _field('Manufacturer', _eqMakeCtrl),
                          _field('Serial Number', _eqSerialCtrl),
                        ],
                      ),
                  ],

                  const SizedBox(height: 28),
                  const Text(
                    'Payment & Discount Rate',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ResponsiveGrid(
                    desktopCols: 3,
                    tabletCols: 2,
                    mobileCols: 1,
                    children: [
                      _dropdown(
                        'How often do you pay?',
                        _selectedFrequency,
                        ['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL'],
                        (val) => setState(() => _selectedFrequency = val!),
                      ),
                      _dropdown(
                        'When is rent paid?',
                        _selectedPaymentTiming,
                        ['END', 'BEGINNING', 'MID', 'CUSTOM'],
                        (val) {
                          setState(() {
                            _selectedPaymentTiming = val!;
                            if (val != 'CUSTOM') _customPaymentDay = null;
                          });
                        },
                      ),
                      if (_selectedPaymentTiming == 'CUSTOM')
                        TextFormField(
                          initialValue: _customPaymentDay?.toString() ?? '',
                          decoration: const InputDecoration(
                            labelText: 'Payment day of month (e.g. 5, 7, 10)',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) =>
                              _customPaymentDay = int.tryParse(v),
                          keyboardType: TextInputType.number,
                        ),
                      _dropdown(
                        'Discount Rate Basis',
                        _selectedIbrType,
                        ['ANNUALISED', 'PERIOD_SPECIFIC'],
                        (val) => setState(() => _selectedIbrType = val!),
                      ),
                      _field(
                        'Annual Borrowing / Discount Rate (% p.a.) *',
                        _rateCtrl,
                        isNumber: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  _buildRentScheduleBuilder(),
                  const SizedBox(height: 28),
                  const Text(
                    'Deposits, Advances & Upfront Costs (Optional)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ResponsiveGrid(
                    desktopCols: 3,
                    tabletCols: 2,
                    mobileCols: 1,
                    children: [
                      _field(
                        'Refundable Security Deposit (₹)',
                        _depositCtrl,
                        isNumber: true,
                        onChanged: (_) => setState(() {}),
                      ),
                      if (parseInrOrZero(_depositCtrl.text) > 0)
                        _field(
                          'Deposit Discount / Market Rate (% p.a.)',
                          _depositRateCtrl,
                          isNumber: true,
                          hintText: 'Defaults to borrowing rate',
                        ),
                      _field(
                        'Upfront Prepaid Rent (₹)',
                        _prepaidRentCtrl,
                        isNumber: true,
                      ),
                      _field(
                        'Advance Rent Adjusted in Final Months',
                        _advanceAdjustedPeriodsCtrl,
                        isNumber: true,
                        hintText: 'e.g. 3 (last 3 mos ₹0)',
                      ),
                      _field(
                        'Direct Costs / Brokerage / Stamp Duty (₹)',
                        _directCostsCtrl,
                        isNumber: true,
                      ),
                      _field(
                        'Landlord Incentives Received (₹)',
                        _incentivesCtrl,
                        isNumber: true,
                      ),
                      _field(
                        'End-of-Lease Restoration / De-fit Cost (₹)',
                        _restorationCtrl,
                        isNumber: true,
                        onChanged: (_) => setState(() {}),
                      ),
                      if (parseInrOrZero(_restorationCtrl.text) > 0)
                        _field(
                          'Restoration Discount Rate (% p.a.)',
                          _restorationRateCtrl,
                          isNumber: true,
                          hintText: 'Defaults to borrowing rate',
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text(
                      'Optional Clauses, CAM, Tax & Exemptions (Only if applicable)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF4F46E5),
                      ),
                    ),
                    children: [
                      const SizedBox(height: 12),
                      ResponsiveGrid(
                        desktopCols: 3,
                        tabletCols: 2,
                        mobileCols: 1,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _field(
                                'Renewal / Extension Option (Months)',
                                _extensionCtrl,
                                isNumber: true,
                                onChanged: (_) => setState(() {}),
                              ),
                              if ((int.tryParse(_extensionCtrl.text.trim()) ?? 0) > 0)
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  controlAffinity: ListTileControlAffinity.leading,
                                  value: _extensionCertain,
                                  onChanged: (v) =>
                                      setState(() => _extensionCertain = v == true),
                                  title: const Text(
                                    'Include in lease term (reasonably certain)',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _field(
                                'Non-Lease / CAM Maintenance (₹ per period)',
                                _nonLeaseCamCtrl,
                                isNumber: true,
                                onChanged: (_) => setState(() {}),
                              ),
                              if (parseInrOrZero(_nonLeaseCamCtrl.text) > 0)
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  controlAffinity: ListTileControlAffinity.leading,
                                  value: !_combineNonLease,
                                  onChanged: (v) => setState(
                                    () => _combineNonLease = !(v ?? true),
                                  ),
                                  title: const Text(
                                    'Exclude CAM from lease liability',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                          _field(
                            'Blocked / Non-Recoverable GST (%)',
                            _blockedGstCtrl,
                            isNumber: true,
                            hintText: 'Adds to Lease Liability & ROU',
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _field(
                                'Purchase / Buyout Option Price (₹)',
                                _purchaseOptionCtrl,
                                isNumber: true,
                                onChanged: (_) => setState(() {}),
                              ),
                              if (parseInrOrZero(_purchaseOptionCtrl.text) > 0)
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  dense: true,
                                  controlAffinity: ListTileControlAffinity.leading,
                                  value: _purchaseOptionCertain,
                                  onChanged: (v) => setState(
                                    () => _purchaseOptionCertain = v == true,
                                  ),
                                  title: const Text(
                                    'Reasonably certain to exercise buyout',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                          _field(
                            'Residual Value Guarantee (₹)',
                            _rvgCtrl,
                            isNumber: true,
                          ),
                          if (_purchaseOptionCertain || _ownershipTransfers)
                            _field(
                              'Asset Useful Life (Months)',
                              _usefulLifeCtrl,
                              isNumber: true,
                              hintText: 'ROU depreciates over useful life',
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          FilterChip(
                            label: const Text('Ownership Transfers at End'),
                            selected: _ownershipTransfers,
                            onSelected: (v) =>
                                setState(() => _ownershipTransfers = v),
                          ),
                          Builder(
                            builder: (_) {
                              final currentTerm =
                                  int.tryParse(_termCtrl.text.trim()) ?? 0;
                              final eligible =
                                  currentTerm == 0 || currentTerm <= 12;
                              return Tooltip(
                                message: eligible
                                    ? 'Recognise straight-line rent expense instead of ROU & Liability'
                                    : 'Only eligible when tenure is ≤ 12 months (current: $currentTerm months)',
                                child: FilterChip(
                                  label: Text(
                                    eligible
                                        ? 'Short-Term Exemption (≤ 12m)'
                                        : 'Short-Term Exemption (N/A: >12m)',
                                  ),
                                  selected: eligible && _applyShortTermExemption,
                                  onSelected: eligible
                                      ? (v) => setState(
                                          () => _applyShortTermExemption = v,
                                        )
                                      : null,
                                ),
                              );
                            },
                          ),
                          FilterChip(
                            label: const Text('Low-Value Asset (≤ ₹4.2L / \$5k)'),
                            selected: _applyLowValueExemption,
                            onSelected: (v) =>
                                setState(() => _applyLowValueExemption = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'ERP Journal Entry Tax Defaults (used for Tally / SAP / Zoho CSV — does not alter PV or ROU)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF475569),
                              ),
                            ),
                            const SizedBox(height: 10),
                            ResponsiveGrid(
                              desktopCols: 3,
                              tabletCols: 2,
                              mobileCols: 1,
                              children: [
                                _field(
                                  'Recoverable GST (%)',
                                  _recoverableGstCtrl,
                                  isNumber: true,
                                ),
                                _field(
                                  'TDS u/s 194-I (%)',
                                  _tds194ICtrl,
                                  isNumber: true,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),

                  const SizedBox(height: 48),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: _saveAsDraft,
                        child: const Text(
                          'Save Template as Draft',
                          style: TextStyle(color: Color(0xFF475569)),
                        ),
                      ),
                      const SizedBox(width: 16),
                      ElevatedButton.icon(
                        onPressed: _isLoading ? null : _computeAndAdd,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 16,
                          ),
                        ),
                        icon: _isLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.calculate, size: 18),
                        label: const Text('Compute & Create Lease'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Filter Bar ─────────────────────────────────

  Widget _buildFilters() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _filterChip('All', _activeFilter, [
            'All',
            'Active',
            'Modified',
            'Terminated',
            'Drafts',
          ], (v) => setState(() => _activeFilter = v)),
          const SizedBox(width: 24),
          _filterChip('Active', _activeFilter, [
            'All',
            'Active',
            'Modified',
            'Terminated',
            'Drafts',
          ], (v) => setState(() => _activeFilter = v)),
          const SizedBox(width: 24),
          _filterChip('Modified', _activeFilter, [
            'All',
            'Active',
            'Modified',
            'Terminated',
            'Drafts',
          ], (v) => setState(() => _activeFilter = v)),
          const SizedBox(width: 24),
          _filterChip('Terminated', _activeFilter, [
            'All',
            'Active',
            'Modified',
            'Terminated',
            'Drafts',
          ], (v) => setState(() => _activeFilter = v)),
          const SizedBox(width: 24),
          _filterChip('Drafts', _activeFilter, [
            'All',
            'Active',
            'Modified',
            'Terminated',
            'Drafts',
          ], (v) => setState(() => _activeFilter = v)),
        ],
      ),
    );
  }

  Widget _filterChip(
    String label,
    String current,
    List<String> options,
    ValueChanged<String> onChanged,
  ) {
    bool isActive = label == current;
    return InkWell(
      onTap: () => onChanged(label),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isActive ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isActive ? Colors.white : const Color(0xFF475569),
            fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  // ─── Contracts Table ────────────────────────────

  Widget _buildContractsTable(List<LeaseContractModel> contracts) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              '$_activeFilter Contracts',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
              columnSpacing: 32,
              horizontalMargin: 24,
              columns: const [
                DataColumn(label: Text('Lease Details')),
                DataColumn(label: Text('Scope')),
                DataColumn(label: Text('Vendor/Lessor')),
                DataColumn(label: Text('Start → End')),
                DataColumn(label: Text('Term')),
                DataColumn(label: Text('Payment')),
                DataColumn(label: Text('IBR')),
                DataColumn(label: Text('Initial PV')),
                DataColumn(label: Text('Initial ROU')),
                DataColumn(label: Text('Status')),
                DataColumn(label: Text('Actions')),
              ],
              rows: contracts.map((c) {
                final resolvedEnd = c.endDate ??
                    (c.commencementDate != null && c.termMonths > 0
                        ? computeInclusiveEndDate(
                            c.commencementDate!,
                            c.termMonths,
                          )
                        : null);
                final dateRangeStr = c.commencementDate != null
                    ? '${formatDateDdMmYyyy(c.commencementDate)} → ${formatDateDdMmYyyy(resolvedEnd)}'
                    : '—';
                return DataRow(
                  cells: [
                    DataCell(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            c.title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          if (c.contractReference.isNotEmpty)
                            Text(
                              c.contractReference,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                        ],
                      ),
                    ),
                    DataCell(_scopeBadge(c.scope)),
                    DataCell(
                      Text(
                        c.vendor != null && c.vendor!.isNotEmpty
                            ? c.vendor!
                            : '—',
                      ),
                    ),
                    DataCell(
                      Text(
                        dateRangeStr,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                    DataCell(Text('${c.termMonths} mo')),
                    DataCell(Text('₹${formatInr(c.monthlyPayment)}')),
                    DataCell(
                      Text(
                        '${c.discountRate}%${c.ibrType == 'PERIOD_SPECIFIC' ? ' (Per)' : ''}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    DataCell(
                      Text(
                        '₹${_fmtAmt(c.initialLiability)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(Text('₹${_fmtAmt(c.initialROU)}')),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _statusBadge(c.status),
                          if (c.approvalStatus == 'APPROVED') ...[
                            const SizedBox(width: 6),
                            const Tooltip(
                              message: 'Approved (ICFR)',
                              child: Icon(
                                Icons.verified,
                                size: 16,
                                color: Color(0xFF10B981),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (c.status == 'DRAFT')
                            IconButton(
                              tooltip: 'Edit Draft',
                              icon: const Icon(
                                Icons.edit,
                                color: Color(0xFF4F46E5),
                                size: 18,
                              ),
                              onPressed: () {
                                _isSyncingTenure = true;
                                for (final s in _slabRows) {
                                  s.dispose();
                                }
                                _slabRows.clear();
                                setState(() {
                                  _editingContractId = c.id;
                                  _showCreateForm = true;
                                  _titleCtrl.text = c.title;
                                  _refCtrl.text = c.contractReference;
                                  _vendorCtrl.text = c.vendor ?? '';
                                  _termCtrl.text = c.termMonths.toString();
                                  _rentCtrl.text = formatInr(c.monthlyPayment);
                                  _rateCtrl.text = c.discountRate.toString();
                                  _commencementCtrl.text =
                                      formatDateDdMmYyyy(c.commencementDate);
                                  _endDateCtrl.text = formatDateDdMmYyyy(
                                    c.endDate ??
                                        (c.commencementDate != null &&
                                                c.termMonths > 0
                                            ? computeInclusiveEndDate(
                                                c.commencementDate!,
                                                c.termMonths,
                                              )
                                            : null),
                                  );
                                  _hasEarlierPossession =
                                      c.possessionDate != null;
                                  _possessionDateCtrl.text =
                                      formatDateDdMmYyyy(c.possessionDate);
                                  _advanceAdjustedPeriodsCtrl.text =
                                      c.advanceAdjustedPeriods > 0
                                          ? c.advanceAdjustedPeriods.toString()
                                          : '';
                                  _rentScheduleMode = c.rentSlabs.isNotEmpty
                                      ? 'CUSTOM_SLABS'
                                      : c.rentScheduleMode;
                                  for (final s in c.rentSlabs) {
                                    _slabRows.add(
                                      _RentSlabRowState(
                                        from: formatDateStrDdMmYyyy(s.fromDate),
                                        to: formatDateStrDdMmYyyy(s.toDate),
                                        amount: formatInr(s.amount),
                                        label: s.label,
                                      ),
                                    );
                                  }
                                  _depositCtrl.text = c.securityDeposit > 0
                                      ? formatInr(c.securityDeposit)
                                      : '';
                                  _directCostsCtrl.text = c.initialDirectCosts > 0
                                      ? formatInr(c.initialDirectCosts)
                                      : '';
                                  _incentivesCtrl.text = c.leaseIncentives > 0
                                      ? formatInr(c.leaseIncentives)
                                      : '';
                                  _restorationCtrl.text = c.restorationCosts > 0
                                      ? formatInr(c.restorationCosts)
                                      : '';
                                  _extensionCtrl.text = c.extensionMonths > 0
                                      ? c.extensionMonths.toString()
                                      : '';
                                  _prepaidRentCtrl.text =
                                      c.prepaidLeasePayments > 0
                                          ? formatInr(c.prepaidLeasePayments)
                                          : '';
                                  _rentFreeCtrl.text = c.rentFreePeriods > 0
                                      ? c.rentFreePeriods.toString()
                                      : '';
                                  _escalationRateCtrl.text =
                                      c.escalationRate > 0
                                          ? c.escalationRate.toString()
                                          : '';
                                  _escalationFreqCtrl.text =
                                      c.escalationFrequencyMonths.toString();
                                  _nonLeaseCamCtrl.text =
                                      c.nonLeaseComponent > 0
                                          ? formatInr(c.nonLeaseComponent)
                                          : '';
                                  _blockedGstCtrl.text =
                                      c.nonRecoverableGstRate > 0
                                          ? c.nonRecoverableGstRate.toString()
                                          : '';
                                  _recoverableGstCtrl.text =
                                      c.recoverableGstRate.toString();
                                  _tds194ICtrl.text = c.tdsRate194I.toString();
                                  _depositRateCtrl.text =
                                      c.securityDepositRate != null
                                          ? c.securityDepositRate.toString()
                                          : '';
                                  _restorationRateCtrl.text =
                                      c.restorationDiscountRate != null
                                          ? c.restorationDiscountRate.toString()
                                          : '';
                                  _purchaseOptionCtrl.text =
                                      c.purchaseOptionPrice > 0
                                          ? formatInr(c.purchaseOptionPrice)
                                          : '';
                                  _usefulLifeCtrl.text =
                                      c.usefulLifeMonths != null
                                          ? c.usefulLifeMonths.toString()
                                          : '';
                                  _rvgCtrl.text = c.residualValueGuarantee > 0
                                      ? formatInr(c.residualValueGuarantee)
                                      : '';
                                  _combineNonLease =
                                      c.combineNonLeaseComponents;
                                  _extensionCertain =
                                      c.extensionReasonablyCertain;
                                  _purchaseOptionCertain =
                                      c.purchaseOptionReasonablyCertain;
                                  _ownershipTransfers = c.ownershipTransfers;
                                  _applyShortTermExemption =
                                      c.applyShortTermExemption;
                                  _applyLowValueExemption =
                                      c.applyLowValueExemption;
                                  _selectedScope = c.scope;
                                  _selectedFrequency = c.paymentFrequency;
                                  _selectedPaymentTiming = c.paymentTiming;
                                  _customPaymentDay = c.paymentDayOfMonth;
                                  _selectedIbrType = c.ibrType;

                                  if (c.scope == 'PROPERTY') {
                                    _propAreaCtrl.text =
                                        c.assetDetails['area'] ?? '';
                                    _propRateCtrl.text =
                                        c.assetDetails['ratePerUnit'] ?? '';
                                  } else if (c.scope == 'VEHICLE') {
                                    _vehMakeCtrl.text =
                                        c.assetDetails['make'] ?? '';
                                    _vehModelCtrl.text =
                                        c.assetDetails['model'] ?? '';
                                    _vehRegCtrl.text =
                                        c.assetDetails['registration'] ?? '';
                                  } else if (c.scope == 'EQUIPMENT') {
                                    _eqMakeCtrl.text =
                                        c.assetDetails['make'] ?? '';
                                    _eqSerialCtrl.text =
                                        c.assetDetails['serial'] ?? '';
                                  }
                                });
                                _isSyncingTenure = false;
                              },
                            )
                          else if (c.status != 'TERMINATED')
                            IconButton(
                              tooltip: 'Modify/Remeasure',
                              icon: const Icon(
                                Icons.edit_document,
                                color: Color(0xFF10B981),
                                size: 18,
                              ),
                              onPressed: () => _showModifyDialog(c),
                            ),
                          IconButton(
                            tooltip: 'Clone / Duplicate Lease',
                            icon: const Icon(
                              Icons.copy_all_outlined,
                              color: Color(0xFF0EA5E9),
                              size: 18,
                            ),
                            onPressed: () => _cloneContractToForm(c),
                          ),
                          IconButton(
                            tooltip: 'View Details & Actions',
                            icon: const Icon(
                              Icons.remove_red_eye,
                              color: Color(0xFF4F46E5),
                              size: 20,
                            ),
                            onPressed: () => _showContractDetailDialog(c),
                          ),
                          IconButton(
                            tooltip: 'Delete Contract',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Color(0xFFEF4444),
                              size: 20,
                            ),
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: (delCtx) => AlertDialog(
                                  title: const Text('Delete lease contract?'),
                                  content: Text(
                                    'Remove "${c.title}" from your lease register? This cannot be undone.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(delCtx),
                                      child: const Text('Cancel'),
                                    ),
                                    ElevatedButton(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFFEF4444),
                                        foregroundColor: Colors.white,
                                      ),
                                      onPressed: () {
                                        ref
                                            .read(leaseContractsProvider.notifier)
                                            .removeContract(c.id);
                                        if (_expandedContractId == c.id) {
                                          setState(() => _expandedContractId = null);
                                        }
                                        Navigator.pop(delCtx);
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('Deleted "${c.title}"'),
                                          ),
                                        );
                                      },
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Contract Detail (Dialog) ───────────────────

  Widget _buildContractDetail(
    LeaseContractModel c, {
    BuildContext? dialogContext,
  }) {
    void closeDetail() {
      if (dialogContext != null) {
        Navigator.pop(dialogContext);
      } else {
        setState(() => _expandedContractId = null);
      }
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Responsive Header (never overflows!)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            c.title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${c.contractReference.isNotEmpty ? '${c.contractReference}  •  ' : ''}${c.vendor != null && c.vendor!.isNotEmpty ? c.vendor : 'No Vendor'}  •  ${_friendlyOptionLabels[c.scope] ?? c.scope}  •  ${_friendlyOptionLabels[c.paymentFrequency] ?? c.paymentFrequency}  •  ${c.termMonths} months',
                            style: const TextStyle(
                              color: Color(0xFF64748B),
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      icon: const Icon(
                        Icons.close,
                        size: 20,
                        color: Color(0xFF64748B),
                      ),
                      onPressed: closeDetail,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _chip(
                      'Initial PV',
                      '₹${_fmtAmt(c.initialLiability)}',
                      const Color(0xFFF59E0B),
                    ),
                    _chip(
                      'Initial ROU',
                      '₹${_fmtAmt(c.initialROU)}',
                      const Color(0xFF8B5CF6),
                    ),
                    _chip(
                      'ICFR',
                      c.approvalStatus == 'APPROVED'
                          ? 'Approved'
                          : 'Pending Review',
                      c.approvalStatus == 'APPROVED'
                          ? const Color(0xFF10B981)
                          : const Color(0xFF64748B),
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Contract params grid
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Wrap(
              spacing: 32,
              runSpacing: 12,
              children: [
                _detailItem(
                  'Start Date',
                  c.commencementDate != null
                      ? formatDateDdMmYyyy(c.commencementDate)
                      : 'N/A',
                ),
                _detailItem(
                  'End Date',
                  c.endDate != null
                      ? formatDateDdMmYyyy(c.endDate)
                      : (c.commencementDate != null && c.termMonths > 0
                            ? formatDateDdMmYyyy(
                                computeInclusiveEndDate(
                                  c.commencementDate!,
                                  c.termMonths,
                                ),
                              )
                            : 'N/A'),
                ),
                _detailItem(
                  'Payment Timing',
                  _friendlyOptionLabels[c.paymentTiming] ?? c.paymentTiming,
                ),
                _detailItem(
                  'Annual Discount Rate',
                  '${c.discountRate}% ${c.ibrType == 'PERIOD_SPECIFIC' ? '(Periodic)' : '(p.a.)'}',
                ),
                _detailItem(
                  'Direct Costs',
                  c.initialDirectCosts > 0
                      ? '₹${_fmtAmt(c.initialDirectCosts)}'
                      : '—',
                ),
                _detailItem(
                  'Incentives',
                  c.leaseIncentives > 0
                      ? '₹${_fmtAmt(c.leaseIncentives)}'
                      : '—',
                ),
                _detailItem(
                  'Security Deposit',
                  c.securityDeposit > 0
                      ? '₹${_fmtAmt(c.securityDeposit)}'
                      : '—',
                ),
              ],
            ),
          ),

          if (c.rentSlabs.isNotEmpty) ...[
            const Padding(padding: EdgeInsets.only(top: 16), child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Date-wise Rent Slabs (As per Lease Deed)',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ...c.rentSlabs.map(
                    (s) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 195,
                            child: Text(
                              '${formatDateStrDdMmYyyy(s.fromDate)}  →  ${s.toDate != null ? formatDateStrDdMmYyyy(s.toDate) : 'End'}',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF475569),
                              ),
                            ),
                          ),
                          Text(
                            s.amount == 0
                                ? '₹0 (Rent-Free)'
                                : '₹${formatInr(s.amount)}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: s.amount == 0
                                  ? const Color(0xFF059669)
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          if (s.label.isNotEmpty) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                s.label,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (c.assetDetails.isNotEmpty) ...[
            const Padding(padding: EdgeInsets.only(top: 16), child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${c.scope} Specific Details',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 32,
                    runSpacing: 12,
                    children: c.assetDetails.entries
                        .map(
                          (e) => _detailItem(
                            e.key.toUpperCase(),
                            e.value.toString(),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
          ],

          // Modification History
          if (c.modificationHistory.isNotEmpty) ...[
            const Divider(color: Color(0xFFE2E8F0), height: 1),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Modification History',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...c.modificationHistory.map(
                    (m) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.edit_note,
                              color: Color(0xFF3B82F6),
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Period ${m.effectivePeriod} (${formatDateDdMmYyyy(m.effectiveDate)}): Liability ₹${formatInr(m.previousLiability, decimals: 0)} → ₹${formatInr(m.newLiability, decimals: 0)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    'IBR: ${m.previousIBR}% → ${m.newIBR}%  •  ROU Adj: ₹${formatInr(m.rouAdjustment, decimals: 0)}${m.reason.isNotEmpty ? '  •  ${m.reason}' : ''}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (c.status == 'TERMINATED' && c.terminationDate != null) ...[
            const Divider(color: Color(0xFFE2E8F0), height: 1),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Termination Event Details',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFFEF4444),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Terminated on: ${formatDateDdMmYyyy(c.terminationDate)}',
                  ),
                  Text('Reason: ${c.terminationReason}'),
                  if (c.terminationGainLoss != null)
                    Text(
                      'Net Gain/Loss recognized: ₹${_fmtAmt(c.terminationGainLoss!.abs())}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: c.terminationGainLoss! >= 0
                            ? Colors.green
                            : Colors.red,
                      ),
                    ),
                ],
              ),
            ),
          ],

          const Divider(color: Color(0xFFE2E8F0), height: 1),

          // Quick Actions
          Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (c.status != 'TERMINATED' && c.status != 'DRAFT') ...[
                  OutlinedButton.icon(
                    onPressed: () {
                      closeDetail();
                      _showModifyDialog(c);
                    },
                    icon: const Icon(Icons.edit_document, size: 16),
                    label: const Text('Modify'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF10B981),
                      side: const BorderSide(color: Color(0xFF10B981)),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      closeDetail();
                      _showTerminationDialog(c);
                    },
                    icon: const Icon(Icons.block, size: 16),
                    label: const Text('Terminate'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEF4444),
                      side: const BorderSide(color: Color(0xFFEF4444)),
                    ),
                  ),
                ],
                OutlinedButton.icon(
                  onPressed: () async {
                    try {
                      ref
                          .read(onboardingProgressProvider.notifier)
                          .markScheduleReviewed();
                      await LeaseApiService.downloadExcel(
                        LeaseFormData(
                          title: c.title,
                          leaseTermMonths: c.termMonths,
                          monthlyPayment: c.monthlyPayment,
                          initialDiscountRate: c.discountRate,
                          commencementDate: c.commencementDate,
                          endDate: c.endDate,
                          possessionDate: c.possessionDate,
                          rentSlabs: c.rentSlabs.isNotEmpty
                              ? c.rentSlabs.map((s) => s.toJson()).toList()
                              : null,
                          advanceAdjustedPeriods: c.advanceAdjustedPeriods,
                          initialDirectCosts: c.initialDirectCosts,
                          prepaidLeasePayments: c.prepaidLeasePayments,
                          leaseIncentives: c.leaseIncentives,
                          restorationCosts: c.restorationCosts,
                          restorationDiscountRate: c.restorationDiscountRate,
                          securityDeposit: c.securityDeposit,
                          securityDepositRate: c.securityDepositRate,
                          paymentFrequency: c.paymentFrequency,
                          paymentTiming: c.paymentTiming,
                          paymentDayOfMonth: c.paymentDayOfMonth,
                          ibrType: c.ibrType,
                          rentFreePeriods: c.rentFreePeriods,
                          escalationRate: c.escalationRate,
                          escalationFrequencyMonths: c.escalationFrequencyMonths,
                          nonLeaseComponent: c.nonLeaseComponent,
                          combineNonLeaseComponents: c.combineNonLeaseComponents,
                          nonRecoverableGstRate: c.nonRecoverableGstRate,
                          recoverableGstRate: c.recoverableGstRate,
                          tdsRate194I: c.tdsRate194I,
                          extensionMonths: c.extensionMonths,
                          extensionReasonablyCertain: c.extensionReasonablyCertain,
                          purchaseOptionPrice: c.purchaseOptionPrice,
                          purchaseOptionReasonablyCertain:
                              c.purchaseOptionReasonablyCertain,
                          ownershipTransfers: c.ownershipTransfers,
                          underlyingAssetUsefulLifeMonths: c.usefulLifeMonths,
                          residualValueGuarantee: c.residualValueGuarantee,
                          applyShortTermExemption: c.applyShortTermExemption,
                          applyLowValueExemption: c.applyLowValueExemption,
                        ),
                        schedule: c.schedule,
                        initialLiability: c.initialLiability,
                        initialROU: c.initialROU,
                        status: c.status,
                        isExempt: c.isExempt,
                        exemptionType: c.exemptionType,
                        modificationHistory: c.modificationHistory
                            .map((m) => m.toJson())
                            .toList(),
                      );
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Excel working paper downloaded for "${c.title}"'),
                            backgroundColor: const Color(0xFF10B981),
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Excel export failed: $e'),
                            backgroundColor: const Color(0xFFEF4444),
                          ),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Export Excel'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF3B82F6),
                    side: const BorderSide(color: Color(0xFF3B82F6)),
                  ),
                ),
                if (c.journals != null)
                  OutlinedButton.icon(
                    onPressed: () {
                      try {
                        ref
                            .read(onboardingProgressProvider.notifier)
                            .markScheduleReviewed();
                        LeaseApiService.downloadJournalsCsv(
                          c.title,
                          c.journals!,
                        );
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('GL Journals CSV downloaded for "${c.title}"'),
                            backgroundColor: const Color(0xFF10B981),
                          ),
                        );
                      } catch (e) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('CSV export failed: $e'),
                            backgroundColor: const Color(0xFFEF4444),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.receipt_long, size: 16),
                    label: const Text('GL Journals CSV'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF8B5CF6),
                      side: const BorderSide(color: Color(0xFF8B5CF6)),
                    ),
                  ),
                if (c.approvalStatus != 'APPROVED')
                  ElevatedButton.icon(
                    onPressed: () {
                      ref
                          .read(leaseContractsProvider.notifier)
                          .approveContract(c.id);
                      LeaseApiService.approveLeaseInBackend(c.id);
                      final profile = ref.read(authProfileProvider).value;
                      ref.read(auditServiceProvider).logEvent(
                            action: 'LEASE_APPROVED',
                            details: 'Maker-Checker Approved ${c.title}',
                            userId: profile?.uid ?? 'dev',
                            userName: profile?.name ?? 'Reviewer',
                            tenantId: profile?.tenantId ?? 'default',
                          );
                      closeDetail();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('${c.title} approved (ICFR)'),
                          backgroundColor: const Color(0xFF10B981),
                        ),
                      );
                    },
                    icon: const Icon(Icons.verified, size: 16),
                    label: const Text('Approve (ICFR)'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ─── Empty State ────────────────────────────────

  Widget _buildEmptyState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 64),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.description_outlined,
            size: 48,
            color: Color(0xFFCBD5E1),
          ),
          const SizedBox(height: 16),
          const Text(
            'No lease contracts yet',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: Color(0xFF334155),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Add your first lease in about 2 minutes, download our Excel template for bulk import, or explore with sample data.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 24),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              ElevatedButton.icon(
                onPressed: () => setState(() => _showCreateForm = true),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Contract'),
              ),
              OutlinedButton.icon(
                onPressed: _downloadBulkTemplate,
                icon: const Icon(Icons.download_outlined, size: 18),
                label: const Text('Excel Template'),
              ),
              OutlinedButton.icon(
                onPressed: _uploadCSV,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Import Excel / CSV'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF4F46E5),
                  side: const BorderSide(color: Color(0xFF4F46E5)),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _loadingSample ? null : _loadSampleData,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(
                  _loadingSample ? 'Computing...' : 'Try Sample Portfolio',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Utility Widgets ────────────────────────────

  /// Plain-English labels for engine enum values (stored values are unchanged).
  static const Map<String, String> _friendlyOptionLabels = {
    'PROPERTY': 'Property (office, store, warehouse)',
    'VEHICLE': 'Vehicle / fleet',
    'EQUIPMENT': 'Equipment / machinery / IT',
    'OTHER': 'Other asset',
    'MONTHLY': 'Monthly',
    'QUARTERLY': 'Quarterly',
    'SEMI_ANNUAL': 'Half-yearly',
    'ANNUAL': 'Yearly',
    'END': 'In Arrears — End of period (e.g. 30th/31st)',
    'BEGINNING': 'In Advance — Start of period (e.g. 1st of month)',
    'MID': 'Mid-period (15th of month)',
    'CUSTOM': 'Specific day of month (e.g. 5th, 7th, 10th)',
    'ANNUALISED': 'Annual rate (% p.a. — most common)',
    'PERIOD_SPECIFIC': 'Rate per payment period',
  };

  bool _loadingSample = false;

  Future<void> _loadSampleData() async {
    setState(() => _loadingSample = true);
    String msg;
    bool ok = true;
    try {
      msg = await loadSamplePortfolio(ref);
    } catch (_) {
      ok = false;
      msg = 'Calculation engine is not reachable. Start the backend API and retry.';
    }
    if (!mounted) return;
    setState(() => _loadingSample = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: ok ? const Color(0xFF10B981) : Colors.red,
      ),
    );
  }

  Widget _buildQuickStartBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFEEF2FF),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFC7D2FE)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline, color: Color(0xFF4F46E5), size: 20),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Only 5 basics are needed (marked *): Title, Lease Start Date, End Date (or Months), Rent Amount, and Annual Discount Rate. '
              'Type dates as DD-MM-YYYY (e.g. 01-04-2019) or click the calendar icon. Amounts accept Indian commas like 1,39,475.\n'
              'Multi-escalation deed? Switch to "Custom Date-wise Slabs" below — or click "Try 2019–2027 Example" to see a 4-slab advance lease.',
              style: TextStyle(
                fontSize: 12.5,
                color: Color(0xFF3730A3),
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTenureSummaryBanner() {
    final start = parseFlexibleDate(_commencementCtrl.text);
    final end = parseFlexibleDate(_endDateCtrl.text);
    if (start == null || end == null || end.isBefore(start)) {
      return const SizedBox.shrink();
    }
    final summary = computeTenureSummary(start, end);
    final lastAdv = _computeLastAdvancePaymentDateLabel();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFBBF7D0)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.event_available, size: 16, color: Color(0xFF15803D)),
              const SizedBox(width: 6),
              Text(
                'Tenure: ${summary.label}',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF166534),
                ),
              ),
            ],
          ),
          if (summary.extraDays > 0)
            const Text(
              'Broken stub month will be pro-rated automatically',
              style: TextStyle(fontSize: 12, color: Color(0xFF15803D)),
            ),
          if (lastAdv.isNotEmpty)
            Text(
              'Last advance payment due on $lastAdv',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1D4ED8),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRentScheduleBuilder() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                const Text(
                  'Rent & Escalation Schedule (As per Lease Deed)',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                TextButton.icon(
                  onPressed: _loadMultiSlabExample,
                  icon: const Icon(Icons.auto_fix_high, size: 16),
                  label: const Text('Try 2019–2027 Example'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('1. Fixed Rent'),
                selected: _rentScheduleMode == 'FIXED',
                onSelected: (_) => setState(() => _rentScheduleMode = 'FIXED'),
                selectedColor: const Color(0xFFEEF2FF),
              ),
              ChoiceChip(
                label: const Text('2. Regular % Escalation'),
                selected: _rentScheduleMode == 'PERCENT_ESCALATION',
                onSelected: (_) =>
                    setState(() => _rentScheduleMode = 'PERCENT_ESCALATION'),
                selectedColor: const Color(0xFFEEF2FF),
              ),
              ChoiceChip(
                label: const Text('3. Custom Date-wise Slabs & Holidays'),
                selected: _rentScheduleMode == 'CUSTOM_SLABS',
                onSelected: (_) {
                  _ensureInitialSlabs();
                  setState(() => _rentScheduleMode = 'CUSTOM_SLABS');
                },
                selectedColor: const Color(0xFFEEF2FF),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_rentScheduleMode == 'FIXED')
            ResponsiveGrid(
              desktopCols: 2,
              tabletCols: 2,
              mobileCols: 1,
              children: [
                _field(
                  'Periodic Rent Amount (₹) *',
                  _rentCtrl,
                  isNumber: true,
                ),
                _field(
                  'Upfront Rent-Free Periods (0 = none)',
                  _rentFreeCtrl,
                  isNumber: true,
                ),
              ],
            )
          else if (_rentScheduleMode == 'PERCENT_ESCALATION') ...[
            ResponsiveGrid(
              desktopCols: 4,
              tabletCols: 2,
              mobileCols: 1,
              children: [
                _field(
                  'Starting Rent (₹) *',
                  _rentCtrl,
                  isNumber: true,
                ),
                _field(
                  'Escalation Hike (%)',
                  _escalationRateCtrl,
                  isNumber: true,
                ),
                _field(
                  'Hike Every (Months)',
                  _escalationFreqCtrl,
                  isNumber: true,
                ),
                _field(
                  'Upfront Rent-Free Periods',
                  _rentFreeCtrl,
                  isNumber: true,
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _generateSlabsFromFormula,
              icon: const Icon(Icons.table_rows, size: 16),
              label: const Text('Customize Dates / Rounded Amounts in Table →'),
            ),
          ] else ...[
            const Text(
              'Enter each rent slab exactly as printed in your agreement (dates in DD-MM-YYYY). '
              'Changing a row\'s From Date auto-closes the previous row to the day before. Use ₹0 for rent-free holidays.',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < _slabRows.length; i++) _buildSlabRowCard(i),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _addSlabRow(isRentFree: false),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('+ Add Rent Change / Escalation'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _addSlabRow(isRentFree: true),
                  icon: const Icon(Icons.beach_access_outlined, size: 16),
                  label: const Text('+ Add Rent-Free Holiday'),
                ),
                OutlinedButton.icon(
                  onPressed: _showPasteSlabsDialog,
                  icon: const Icon(Icons.paste, size: 16),
                  label: const Text('Paste from Excel'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF0F766E),
                    side: const BorderSide(color: Color(0xFF0F766E)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSlabRowCard(int i) {
    final row = _slabRows[i];
    final fromField = _dateField(
      'From Date (DD-MM-YYYY)',
      row.fromCtrl,
      hintText: '01-04-2019',
      onChanged: (d) => _onSlabFromChanged(i, d),
    );
    final monthsField = _field(
      'Months (Auto)',
      row.monthsCtrl,
      isNumber: true,
      hintText: 'e.g. 31',
      onChanged: (v) => _onSlabMonthsChanged(i, v),
    );
    final toField = _dateField(
      'To Date (DD-MM-YYYY)',
      row.toCtrl,
      hintText: '31-10-2021',
      onChanged: (d) => _onSlabToChanged(i, d),
    );
    final amountField = _field(
      'Rent per Period (₹)',
      row.amountCtrl,
      isNumber: true,
    );
    final remarkField = _field(
      'Remark / Note',
      row.labelCtrl,
    );

    return Container(
      key: ValueKey(row),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  'Slab ${i + 1}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF4F46E5),
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (i > 0) ...[
                      for (final pct in [5.0, 10.0, 15.0])
                        ActionChip(
                          label: Text('+${pct.toInt()}%'),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          onPressed: () => _applyQuickEscalation(i, pct),
                        ),
                      ActionChip(
                        label: const Text('₹0 Free'),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        onPressed: () => setState(() {
                          row.amountCtrl.text = '0';
                          row.labelCtrl.text = 'Rent-Free Holiday';
                        }),
                      ),
                    ],
                    if (_slabRows.length > 1)
                      IconButton(
                        tooltip: 'Remove slab',
                        icon: const Icon(Icons.delete_outline, size: 18, color: Color(0xFFEF4444)),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                        padding: EdgeInsets.zero,
                        onPressed: () => _removeSlabRow(i),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 820) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(flex: 3, child: fromField),
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: monthsField),
                    const SizedBox(width: 12),
                    Expanded(flex: 3, child: toField),
                    const SizedBox(width: 12),
                    Expanded(flex: 3, child: amountField),
                    const SizedBox(width: 12),
                    Expanded(flex: 3, child: remarkField),
                  ],
                );
              }
              return ResponsiveGrid(
                desktopCols: 2,
                tabletCols: 2,
                mobileCols: 1,
                spacing: 12,
                runSpacing: 12,
                children: [
                  fromField,
                  monthsField,
                  toField,
                  amountField,
                  remarkField,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _dateField(
    String label,
    TextEditingController ctrl, {
    String hintText = 'DD-MM-YYYY',
    ValueChanged<DateTime?>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: ctrl,
          keyboardType: TextInputType.datetime,
          style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
          onChanged: (_) => onChanged?.call(parseFlexibleDate(ctrl.text)),
          decoration: InputDecoration(
            hintText: hintText,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: const OutlineInputBorder(),
            suffixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            suffixIcon: IconButton(
              tooltip: 'Pick date',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 36, height: 36),
              icon: const Icon(Icons.calendar_today, size: 16, color: Color(0xFF64748B)),
              onPressed: () async {
                final initial = parseFlexibleDate(ctrl.text) ?? DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: initial.isBefore(DateTime(2000))
                      ? DateTime(2000)
                      : (initial.isAfter(DateTime(2050))
                            ? DateTime(2050)
                            : initial),
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2050),
                );
                if (d != null) {
                  ctrl.text = formatDateDdMmYyyy(d);
                  onChanged?.call(d);
                }
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _field(
    String label,
    TextEditingController ctrl, {
    bool isNumber = false,
    String? hintText,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: ctrl,
          onChanged: onChanged,
          keyboardType: isNumber
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
          decoration: InputDecoration(
            hintText: hintText,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    );
  }

  Widget _dropdown(
    String label,
    String value,
    List<String> items,
    ValueChanged<String?> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: items.contains(value) ? value : null,
          items: items
              .map(
                (e) => DropdownMenuItem(
                  value: e,
                  child: Text(
                    _friendlyOptionLabels[e] ?? e,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              )
              .toList(),
          onChanged: onChanged,
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
      ],
    );
  }

  Widget _statusBadge(String status) {
    Color color;
    switch (status) {
      case 'ACTIVE':
        color = const Color(0xFF10B981);
        break;
      case 'MODIFIED':
        color = const Color(0xFF3B82F6);
        break;
      case 'TERMINATED':
        color = const Color(0xFFEF4444);
        break;
      default:
        color = const Color(0xFF94A3B8);
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        status,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 11,
        ),
      ),
    );
  }

  Widget _scopeBadge(String scope) {
    IconData icon;
    switch (scope) {
      case 'VEHICLE':
        icon = Icons.directions_car;
        break;
      case 'EQUIPMENT':
        icon = Icons.precision_manufacturing;
        break;
      case 'OTHER':
        icon = Icons.category;
        break;
      default:
        icon = Icons.apartment;
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: const Color(0xFF94A3B8)),
        const SizedBox(width: 4),
        Text(scope, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _chip(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$label: $value',
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _detailItem(String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: Color(0xFF94A3B8),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  String _fmtAmt(double amt) {
    final sign = amt < 0 ? '-' : '';
    final a = amt.abs();
    if (a >= 10000000) return '$sign${(a / 10000000).toStringAsFixed(2)} Cr';
    if (a >= 100000) return '$sign${(a / 100000).toStringAsFixed(2)} L';
    return '$sign${formatInr(a, decimals: 2)}';
  }
}
