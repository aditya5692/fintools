import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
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

class LeaseContractsPage extends ConsumerStatefulWidget {
  const LeaseContractsPage({super.key});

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
  }

  @override
  void dispose() {
    _termCtrl.removeListener(_updateEndDate);
    super.dispose();
  }

  void _updateEndDate() {
    if (_commencementCtrl.text.isNotEmpty && _termCtrl.text.isNotEmpty) {
      final startDate = DateTime.tryParse(_commencementCtrl.text);
      final term = int.tryParse(_termCtrl.text);
      if (startDate != null && term != null && term > 0) {
        // Calculate end date: Add 'term' months and subtract 1 day precisely.
        final endDate = DateTime(
          startDate.year,
          startDate.month + term,
          startDate.day - 1,
        );
        _endDateCtrl.text = endDate.toIso8601String().split('T')[0];
        return;
      }
    }
    _endDateCtrl.text = '';
  }

  void _saveAsDraft() {
    final draft = LeaseContractModel(
      id: _editingContractId,
      title: _titleCtrl.text.isEmpty ? 'Untitled Draft' : _titleCtrl.text,
      contractReference: _refCtrl.text,
      vendor: _vendorCtrl.text,
      termMonths: int.tryParse(_termCtrl.text) ?? 0,
      monthlyPayment: double.tryParse(_rentCtrl.text) ?? 0,
      discountRate: double.tryParse(_rateCtrl.text) ?? 0,
      initialLiability: 0,
      initialROU: 0,
      scope: _selectedScope,
      paymentFrequency: _selectedFrequency,
      paymentTiming: _selectedPaymentTiming,
      paymentDayOfMonth: _customPaymentDay,
      ibrType: _selectedIbrType,
      commencementDate: _commencementCtrl.text.isNotEmpty
          ? DateTime.tryParse(_commencementCtrl.text)
          : null,
      endDate: _endDateCtrl.text.isNotEmpty
          ? DateTime.tryParse(_endDateCtrl.text)
          : null,
      securityDeposit: double.tryParse(_depositCtrl.text) ?? 0,
      initialDirectCosts: double.tryParse(_directCostsCtrl.text) ?? 0,
      leaseIncentives: double.tryParse(_incentivesCtrl.text) ?? 0,
      restorationCosts: double.tryParse(_restorationCtrl.text) ?? 0,
      extensionMonths: int.tryParse(_extensionCtrl.text) ?? 0,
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

    if (_titleCtrl.text.isEmpty ||
        _termCtrl.text.isEmpty ||
        _rentCtrl.text.isEmpty ||
        _rateCtrl.text.isEmpty ||
        _commencementCtrl.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please fill all essential fields (including Commencement Date)',
          ),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final data = LeaseFormData(
        title: _titleCtrl.text,
        contractReference: _refCtrl.text,
        vendor: _vendorCtrl.text,
        scope: _selectedScope,
        leaseTermMonths: int.parse(_termCtrl.text),
        monthlyPayment: double.parse(_rentCtrl.text),
        initialDiscountRate: double.parse(_rateCtrl.text),
        commencementDate: _commencementCtrl.text.isNotEmpty
            ? DateTime.tryParse(_commencementCtrl.text)
            : DateTime.now(),
        initialDirectCosts: double.tryParse(_directCostsCtrl.text) ?? 0,
        prepaidLeasePayments: double.tryParse(_prepaidRentCtrl.text) ?? 0,
        leaseIncentives: double.tryParse(_incentivesCtrl.text) ?? 0,
        restorationCosts: double.tryParse(_restorationCtrl.text) ?? 0,
        restorationDiscountRate: double.tryParse(_restorationRateCtrl.text),
        securityDeposit: double.tryParse(_depositCtrl.text) ?? 0,
        securityDepositRate: double.tryParse(_depositRateCtrl.text),
        paymentFrequency: _selectedFrequency,
        paymentTiming: _selectedPaymentTiming,
        paymentDayOfMonth: _customPaymentDay,
        ibrType: _selectedIbrType,
        rentFreePeriods: int.tryParse(_rentFreeCtrl.text) ?? 0,
        escalationRate: double.tryParse(_escalationRateCtrl.text) ?? 0,
        escalationFrequencyMonths:
            int.tryParse(_escalationFreqCtrl.text) ?? 12,
        nonLeaseComponent: double.tryParse(_nonLeaseCamCtrl.text) ?? 0,
        combineNonLeaseComponents: _combineNonLease,
        nonRecoverableGstRate: double.tryParse(_blockedGstCtrl.text) ?? 0,
        recoverableGstRate: double.tryParse(_recoverableGstCtrl.text) ?? 0,
        tdsRate194I: double.tryParse(_tds194ICtrl.text) ?? 0,
        extensionMonths: int.tryParse(_extensionCtrl.text) ?? 0,
        extensionReasonablyCertain: _extensionCertain,
        purchaseOptionPrice: double.tryParse(_purchaseOptionCtrl.text) ?? 0,
        purchaseOptionReasonablyCertain: _purchaseOptionCertain,
        ownershipTransfers: _ownershipTransfers,
        underlyingAssetUsefulLifeMonths: int.tryParse(_usefulLifeCtrl.text),
        residualValueGuarantee: double.tryParse(_rvgCtrl.text) ?? 0,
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
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
        withData: true,
      );

      if (result != null && result.files.single.bytes != null) {
        setState(() => _isLoading = true);
        final csvString = utf8.decode(result.files.single.bytes!);
        final lines = csvString
            .split('\n')
            .where((l) => l.trim().isNotEmpty)
            .toList();

        if (lines.length > 1) {
          final headers = lines[0].split(',').map((e) => e.trim()).toList();
          List<Map<String, dynamic>> leases = [];

          final portfolio = ref.read(leaseContractsProvider);
          final maxLimit = subData.currentPlan.maxLeases;

          if (portfolio.length + (lines.length - 1) > maxLimit) {
            if (!mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Bulk import would exceed your contract limits.'),
                backgroundColor: Colors.red,
              ),
            );
            setState(() => _isLoading = false);
            return;
          }

          for (int i = 1; i < lines.length; i++) {
            final row = lines[i].split(',');
            Map<String, dynamic> leaseData = {};
            for (int j = 0; j < headers.length; j++) {
              if (j < row.length) {
                leaseData[headers[j]] = row[j].trim();
              }
            }
            if (leaseData['title']?.isNotEmpty ?? false) {
              leases.add(leaseData);
            }
          }

          final apiResults = await LeaseApiService.bulkCalculate(leases);

          List<LeaseContractModel> newContracts = [];
          for (var i = 0; i < apiResults.length; i++) {
            final res = apiResults[i];
            if (res['status'] == 'success') {
              final raw = leases[i];
              String status = 'ACTIVE';
              List<LeaseModificationRecord> modHistory = [];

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
                      previousIBR:
                          ((map['previousIBR'] as num?) ?? 0).toDouble(),
                      newIBR: ((map['newIBR'] as num?) ?? 0).toDouble(),
                      reason: map['reason']?.toString() ?? 'Bulk CSV Import',
                    ),
                  );
                }
              }

              newContracts.add(
                LeaseContractModel(
                  title: res['title'] ?? 'Imported Lease',
                  vendor: raw['vendor'] ?? '',
                  termMonths: res['termMonths'] ?? 36,
                  monthlyPayment: (res['monthlyPayment'] as num?)?.toDouble() ?? 0,
                  discountRate: (res['discountRate'] as num?)?.toDouble() ?? 0,
                  initialLiability: (res['initialLiability'] as num).toDouble(),
                  initialROU: (res['initialROU'] as num).toDouble(),
                  schedule: (res['schedule'] as List)
                      .cast<Map<String, dynamic>>(),
                  commencementDate: raw['commencementDate'] != null
                      ? DateTime.tryParse(raw['commencementDate'])
                      : DateTime.now(),
                  scope: raw['scope']?.toUpperCase() ?? 'PROPERTY',
                  paymentFrequency:
                      raw['paymentFrequency']?.toUpperCase() ?? 'MONTHLY',
                  paymentTiming: raw['paymentTiming']?.toUpperCase() ?? 'END',
                  ibrType: raw['ibrType']?.toUpperCase() ?? 'ANNUALISED',
                  securityDeposit:
                      double.tryParse(raw['securityDeposit'] ?? '0') ?? 0,
                  initialDirectCosts:
                      double.tryParse(raw['initialDirectCosts'] ?? '0') ?? 0,
                  leaseIncentives:
                      double.tryParse(raw['leaseIncentives'] ?? '0') ?? 0,
                  restorationCosts:
                      double.tryParse(raw['restorationCosts'] ?? '0') ?? 0,
                  status: status,
                  modificationHistory: modHistory,
                ),
              );
            }
          }

          ref.read(leaseContractsProvider.notifier).addContracts(newContracts);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Imported ${newContracts.length} leases'),
              backgroundColor: Colors.green,
            ),
          );
        }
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
      setState(() => _isLoading = false);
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
    final firstAllowed = c.commencementDate ?? DateTime(2000);
    final now = DateTime.now();
    DateTime termDate = now.isBefore(firstAllowed) ? firstAllowed : now;
    String reason = 'Early Exit / Mutual Agreement';
    double penalty = 0.0;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setStateDialog) {
            double pvLiability = c.initialLiability; // fallback
            double pvRou = c.initialROU; // fallback

            // Find current carrying amounts based on termDate (frequency-aware)
            if (c.schedule.isNotEmpty && c.commencementDate != null) {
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
              final int periodIdx =
                  (monthsElapsed / divisor).floor().clamp(
                    0,
                    c.schedule.length - 1,
                  );

              final row = c.schedule[periodIdx];
              pvLiability = (row['openingBalance'] as num?)?.toDouble() ?? c.initialLiability;
              pvRou = (row['openingRou'] as num?)?.toDouble() ?? c.initialROU;
            }

            double gainLoss = pvLiability - pvRou - penalty;
            bool isGain = gainLoss >= 0;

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
                            initialDate: termDate.isBefore(firstAllowed)
                                ? firstAllowed
                                : termDate,
                            firstDate: firstAllowed,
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
                              Text(termDate.toIso8601String().split('T')[0]),
                              const Icon(Icons.calendar_today, size: 16, color: Color(0xFF64748B)),
                            ],
                          ),
                        ),
                      ),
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
                          () => penalty = double.tryParse(v) ?? 0,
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
                    // Record termination via provider
                    ref
                        .read(leaseContractsProvider.notifier)
                        .terminateContract(
                          c.id,
                          terminationDate: termDate,
                          terminationReason: reason,
                          terminationGainLoss: gainLoss,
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
                    onPressed: LeaseApiService.downloadTemplate,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('CSV Template'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _uploadCSV,
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: const Text('Import CSV'),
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
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: _resetForm,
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
                      InkWell(
                        onTap: () async {
                          final d = await showDatePicker(
                            context: context,
                            initialDate: _commencementCtrl.text.isNotEmpty
                                ? DateTime.tryParse(_commencementCtrl.text) ??
                                      DateTime.now()
                                : DateTime.now(),
                            firstDate: DateTime(2000),
                            lastDate: DateTime(2050),
                          );
                          if (d != null) {
                            setState(() {
                              _commencementCtrl.text = d
                                  .toIso8601String()
                                  .split('T')[0];
                              _updateEndDate();
                            });
                          }
                        },
                        child: IgnorePointer(
                          child: _field(
                            'Commencement Date *',
                            _commencementCtrl,
                          ),
                        ),
                      ),
                      IgnorePointer(
                        child: _field(
                          'End Date (Auto-calculated)',
                          _endDateCtrl,
                        ),
                      ),
                    ],
                  ),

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
                    'Financial Parameters',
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
                      _field('Term (Months) *', _termCtrl, isNumber: true),
                      _field('Rent/Payment (₹) *', _rentCtrl, isNumber: true),
                      _dropdown(
                        'Frequency',
                        _selectedFrequency,
                        ['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL'],
                        (val) => setState(() => _selectedFrequency = val!),
                      ),
                      _dropdown(
                        'Payment Timing',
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
                            labelText: 'Day of period (e.g. 15)',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) =>
                              _customPaymentDay = int.tryParse(v),
                          keyboardType: TextInputType.number,
                        ),
                      _dropdown(
                        'IBR Type',
                        _selectedIbrType,
                        ['ANNUALISED', 'PERIOD_SPECIFIC'],
                        (val) => setState(() => _selectedIbrType = val!),
                      ),
                      _field('IBR Rate (%) *', _rateCtrl, isNumber: true),
                    ],
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'Additional Components (Optional)',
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
                        'Security Deposit (₹)',
                        _depositCtrl,
                        isNumber: true,
                      ),
                      _field(
                        'Direct Costs (₹)',
                        _directCostsCtrl,
                        isNumber: true,
                      ),
                      _field(
                        'Incentives (₹)',
                        _incentivesCtrl,
                        isNumber: true,
                      ),
                      _field(
                        'Restoration Future Cost (₹)',
                        _restorationCtrl,
                        isNumber: true,
                      ),
                      _field(
                        'Extension Option (Months)',
                        _extensionCtrl,
                        isNumber: true,
                      ),
                      _field(
                        'Upfront Prepaid Rent (₹)',
                        _prepaidRentCtrl,
                        isNumber: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text(
                      'Ind AS 116 Advanced Terms (Escalations, Exemptions, Options & Indian Tax)',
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
                          _field(
                            'Rent-Free Periods',
                            _rentFreeCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Escalation Rate (%)',
                            _escalationRateCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Escalation Freq (Months)',
                            _escalationFreqCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Non-Lease / CAM Component (₹)',
                            _nonLeaseCamCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Non-Recoverable / Blocked GST (%)',
                            _blockedGstCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Security Deposit Market Rate (%)',
                            _depositRateCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Restoration Discount Rate (%)',
                            _restorationRateCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Purchase Option Price (₹)',
                            _purchaseOptionCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Asset Useful Life (Months)',
                            _usefulLifeCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Residual Value Guarantee (₹)',
                            _rvgCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'Recoverable GST for JEs (%)',
                            _recoverableGstCtrl,
                            isNumber: true,
                          ),
                          _field(
                            'TDS u/s 194-I for JEs (%)',
                            _tds194ICtrl,
                            isNumber: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 16,
                        runSpacing: 8,
                        children: [
                          FilterChip(
                            label: const Text('Extension Reasonably Certain'),
                            selected: _extensionCertain,
                            onSelected: (v) =>
                                setState(() => _extensionCertain = v),
                          ),
                          FilterChip(
                            label: const Text(
                              'Purchase Option Reasonably Certain',
                            ),
                            selected: _purchaseOptionCertain,
                            onSelected: (v) =>
                                setState(() => _purchaseOptionCertain = v),
                          ),
                          FilterChip(
                            label: const Text('Ownership Transfers at End'),
                            selected: _ownershipTransfers,
                            onSelected: (v) =>
                                setState(() => _ownershipTransfers = v),
                          ),
                          FilterChip(
                            label: const Text(
                              'Combine Non-Lease Components (Para 15)',
                            ),
                            selected: _combineNonLease,
                            onSelected: (v) =>
                                setState(() => _combineNonLease = v),
                          ),
                          FilterChip(
                            label: const Text('Short-Term Exemption (≤ 12m)'),
                            selected: _applyShortTermExemption,
                            onSelected: (v) =>
                                setState(() => _applyShortTermExemption = v),
                          ),
                          FilterChip(
                            label: const Text('Low-Value Exemption (≤ \$5k)'),
                            selected: _applyLowValueExemption,
                            onSelected: (v) =>
                                setState(() => _applyLowValueExemption = v),
                          ),
                        ],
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
                DataColumn(label: Text('Term')),
                DataColumn(label: Text('Payment')),
                DataColumn(label: Text('IBR')),
                DataColumn(label: Text('Initial PV')),
                DataColumn(label: Text('Initial ROU')),
                DataColumn(label: Text('Status')),
                DataColumn(label: Text('Actions')),
              ],
              rows: contracts.map((c) {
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
                    DataCell(Text('${c.termMonths} mo')),
                    DataCell(Text('₹${c.monthlyPayment.toStringAsFixed(0)}')),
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
                                setState(() {
                                  _editingContractId = c.id;
                                  _showCreateForm = true;
                                  _titleCtrl.text = c.title;
                                  _refCtrl.text = c.contractReference;
                                  _vendorCtrl.text = c.vendor ?? '';
                                  _termCtrl.text = c.termMonths.toString();
                                  _rentCtrl.text = c.monthlyPayment.toString();
                                  _rateCtrl.text = c.discountRate.toString();
                                  _commencementCtrl.text =
                                      c.commencementDate
                                          ?.toIso8601String()
                                          .split('T')[0] ??
                                      '';
                                  _depositCtrl.text = c.securityDeposit
                                      .toString();
                                  _directCostsCtrl.text = c.initialDirectCosts
                                      .toString();
                                  _incentivesCtrl.text = c.leaseIncentives
                                      .toString();
                                  _restorationCtrl.text = c.restorationCosts
                                      .toString();
                                  _extensionCtrl.text = c.extensionMonths
                                      .toString();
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
                            tooltip: 'View Details & Actions',
                            icon: const Icon(
                              Icons.remove_red_eye,
                              color: Color(0xFF4F46E5),
                              size: 20,
                            ),
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: (dialogContext) => Dialog(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: (MediaQuery.sizeOf(dialogContext)
                                                  .width *
                                              0.94)
                                          .clamp(320.0, 860.0),
                                      maxHeight:
                                          MediaQuery.sizeOf(dialogContext)
                                                  .height *
                                              0.9,
                                    ),
                                    child: SingleChildScrollView(
                                      padding: const EdgeInsets.all(20),
                                      child: _buildContractDetail(
                                        c,
                                        dialogContext: dialogContext,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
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
                  'Commencement',
                  c.commencementDate?.toIso8601String().split('T')[0] ?? 'N/A',
                ),
                _detailItem(
                  'IBR',
                  '${c.discountRate}% ${c.ibrType == 'PERIOD_SPECIFIC' ? '(Periodic)' : '(Ann.)'}',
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
                                    'Period ${m.effectivePeriod}: Liability ${m.previousLiability.toStringAsFixed(0)} → ${m.newLiability.toStringAsFixed(0)}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    'IBR: ${m.previousIBR}% → ${m.newIBR}%  •  ROU Adj: ${m.rouAdjustment.toStringAsFixed(0)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF94A3B8),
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
                    'Terminated on: ${c.terminationDate!.toIso8601String().split('T')[0]}',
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
                          initialDirectCosts: c.initialDirectCosts,
                          prepaidLeasePayments: c.prepaidLeasePayments,
                          leaseIncentives: c.leaseIncentives,
                          restorationCosts: c.restorationCosts,
                          securityDeposit: c.securityDeposit,
                          paymentFrequency: c.paymentFrequency,
                          paymentTiming: c.paymentTiming,
                          ibrType: c.ibrType,
                        ),
                        schedule: c.schedule,
                        initialLiability: c.initialLiability,
                        initialROU: c.initialROU,
                        status: c.status,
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
            'Add your first lease in about 2 minutes, bulk import via CSV, or explore with sample data.',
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
                onPressed: _uploadCSV,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Import CSV'),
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
    'END': 'End of period (in arrears)',
    'BEGINNING': 'Start of period (in advance)',
    'MID': 'Middle of period',
    'CUSTOM': 'Specific day of month',
    'ANNUALISED': 'Annual rate (most common)',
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
              'Only 5 fields are required (marked *): Title, Commencement Date, Term, Rent and IBR. '
              'Everything else is optional — leave it blank if it does not apply.\n'
              'IBR tip: use the rate your company would pay to borrow for a similar term and security '
              '(listed Indian corporates typically 8.5%–11%). Your auditor will ask how it was derived, so note the source.',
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

  Widget _field(
    String label,
    TextEditingController ctrl, {
    bool isNumber = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          controller: ctrl,
          keyboardType: isNumber
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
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
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 12,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<String>(
          initialValue: items.contains(value) ? value : null,
          items: items
              .map(
                (e) => DropdownMenuItem(
                  value: e,
                  child: Text(
                    _friendlyOptionLabels[e] ?? e,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              )
              .toList(),
          onChanged: onChanged,
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
    if (amt >= 10000000) return '${(amt / 10000000).toStringAsFixed(2)} Cr';
    if (amt >= 100000) return '${(amt / 100000).toStringAsFixed(2)} L';
    return amt.toStringAsFixed(2);
  }
}
