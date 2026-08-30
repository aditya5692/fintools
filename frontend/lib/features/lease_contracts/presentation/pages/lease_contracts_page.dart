import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import '../../data/lease_contract_model.dart';
import '../../providers/lease_contracts_provider.dart';
import '../../data/lease_api_service.dart';
import 'unified_amendment_screen.dart';
import '../../../subscription/providers/subscription_provider.dart';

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
        leaseTermMonths: int.parse(_termCtrl.text),
        monthlyPayment: double.parse(_rentCtrl.text),
        initialDiscountRate: double.parse(_rateCtrl.text),
        commencementDate: _commencementCtrl.text.isNotEmpty
            ? DateTime.tryParse(_commencementCtrl.text)
            : DateTime.now(),
        initialDirectCosts: double.tryParse(_directCostsCtrl.text) ?? 0,
        leaseIncentives: double.tryParse(_incentivesCtrl.text) ?? 0,
        restorationCosts: double.tryParse(_restorationCtrl.text) ?? 0,
        securityDeposit: double.tryParse(_depositCtrl.text) ?? 0,
        paymentFrequency: _selectedFrequency,
        paymentTiming: _selectedPaymentTiming,
        ibrType: _selectedIbrType,
      );

      final result = await LeaseApiService.calculateLease(data);

      final contract = LeaseContractModel(
        id: _editingContractId,
        title: data.title,
        contractReference: _refCtrl.text,
        vendor: _vendorCtrl.text,
        termMonths: data.leaseTermMonths,
        monthlyPayment: data.monthlyPayment,
        discountRate: data.initialDiscountRate,
        initialLiability: (result['summary']['initialLiability'] as num)
            .toDouble(),
        initialROU: (result['summary']['initialROU'] as num).toDouble(),
        schedule: (result['schedule'] as List).cast<Map<String, dynamic>>(),
        commencementDate: data.commencementDate,
        scope: _selectedScope,
        paymentFrequency: _selectedFrequency,
        paymentTiming: _selectedPaymentTiming,
        paymentDayOfMonth: _customPaymentDay,
        ibrType: _selectedIbrType,
        securityDeposit: data.securityDeposit,
        initialDirectCosts: data.initialDirectCosts,
        leaseIncentives: data.leaseIncentives,
        restorationCosts: data.restorationCosts,
        extensionMonths: int.tryParse(_extensionCtrl.text) ?? 0,
        status: 'ACTIVE',
        assetDetails: _buildAssetDetails(),
      );

      if (_editingContractId != null) {
        ref
            .read(leaseContractsProvider.notifier)
            .updateContract(contract.id, contract);
      } else {
        ref.read(leaseContractsProvider.notifier).addContract(contract);
      }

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

              if (raw['modificationEffectivePeriod'] != null &&
                  raw['modificationEffectivePeriod'].toString().isNotEmpty) {
                status = 'MODIFIED';
                modHistory.add(
                  LeaseModificationRecord(
                    effectiveDate: DateTime.now(),
                    effectivePeriod: int.parse(
                      raw['modificationEffectivePeriod'],
                    ),
                    previousLiability: 0,
                    newLiability: 0,
                    rouAdjustment: 0,
                    previousIBR: res['discountRate'] ?? 0,
                    newIBR: NumberFormat()
                        .parse(raw['revisedDiscountRate'] ?? '0')
                        .toDouble(),
                  ),
                );
              }

              newContracts.add(
                LeaseContractModel(
                  title: res['title'] ?? 'Imported Lease',
                  vendor: raw['vendor'] ?? '',
                  termMonths: res['termMonths'] ?? 36,
                  monthlyPayment: res['monthlyPayment'] ?? 0,
                  discountRate: res['discountRate'] ?? 0,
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
              width: 800,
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
    DateTime? termDate = DateTime.now();
    String reason = 'Early Exit / Mutual Agreement';
    double penalty = 0.0;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            double pvLiability = c.initialLiability; // fallback
            double pvRou = c.initialROU; // fallback

            // Find current carrying amounts based on termDate
            if (c.schedule.isNotEmpty && c.commencementDate != null) {
              // Find period matching termDate approximating
              int monthsElapsed =
                  ((termDate!.year - c.commencementDate!.year) * 12 +
                          termDate!.month -
                          c.commencementDate!.month)
                      .clamp(0, c.schedule.length - 1);

              final row = c.schedule[monthsElapsed];
              pvLiability = (row['openingBalance'] as num).toDouble();
              pvRou = (row['openingRou'] as num).toDouble();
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
                            context: context,
                            initialDate: termDate!,
                            firstDate: c.commencementDate ?? DateTime(2000),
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
                          child: Text(
                            termDate!.toIso8601String().split('T')[0],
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
                  onPressed: () => Navigator.pop(context),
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
                    Navigator.pop(context);

                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Lease correctly terminated and derecognized.',
                        ),
                        backgroundColor: Colors.green,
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
      padding: const EdgeInsets.all(32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Lease Portfolio Manager',
                    style: TextStyle(
                      fontSize: 28,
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
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: LeaseApiService.downloadTemplate,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('CSV Template'),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: _uploadCSV,
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: const Text('Import CSV'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4F46E5),
                      side: const BorderSide(color: Color(0xFF4F46E5)),
                    ),
                  ),
                  if (!_showCreateForm) ...[
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      onPressed: () => setState(() => _showCreateForm = true),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add Contract'),
                    ),
                  ] else ...[
                    const SizedBox(width: 12),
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
              padding: const EdgeInsets.all(32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Basic Information',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: _field('Contract Title *', _titleCtrl)),
                      const SizedBox(width: 16),
                      Expanded(child: _field('Reference No.', _refCtrl)),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _field('Vendor / Lessor Name', _vendorCtrl),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _dropdown(
                          'Asset Scope',
                          _selectedScope,
                          ['PROPERTY', 'VEHICLE', 'EQUIPMENT', 'OTHER'],
                          (val) => setState(() => _selectedScope = val!),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: InkWell(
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
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: IgnorePointer(
                          child: _field(
                            'End Date (Auto-calculated)',
                            _endDateCtrl,
                          ),
                        ),
                      ),
                    ],
                  ),

                  // --- Scope specific details ---
                  if (_selectedScope != 'OTHER') ...[
                    const SizedBox(height: 32),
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
                      Row(
                        children: [
                          Expanded(
                            child: _field('Area (sq ft/m²)', _propAreaCtrl),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _field('Rate per unit (₹)', _propRateCtrl),
                          ),
                          const Expanded(child: SizedBox()),
                        ],
                      ),

                    if (_selectedScope == 'VEHICLE')
                      Row(
                        children: [
                          Expanded(child: _field('Make', _vehMakeCtrl)),
                          const SizedBox(width: 16),
                          Expanded(child: _field('Model', _vehModelCtrl)),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _field('Registration No.', _vehRegCtrl),
                          ),
                        ],
                      ),

                    if (_selectedScope == 'EQUIPMENT')
                      Row(
                        children: [
                          Expanded(child: _field('Manufacturer', _eqMakeCtrl)),
                          const SizedBox(width: 16),
                          Expanded(
                            child: _field('Serial Number', _eqSerialCtrl),
                          ),
                          const Expanded(child: SizedBox()),
                        ],
                      ),
                  ],

                  const SizedBox(height: 32),
                  const Text(
                    'Financial Parameters',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          'Term (Months) *',
                          _termCtrl,
                          isNumber: true,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _field(
                          'Rent/Payment (₹) *',
                          _rentCtrl,
                          isNumber: true,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _dropdown(
                          'Frequency',
                          _selectedFrequency,
                          ['MONTHLY', 'QUARTERLY', 'SEMI_ANNUAL', 'ANNUAL'],
                          (val) => setState(() => _selectedFrequency = val!),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _dropdown(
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
                      ),
                      const SizedBox(width: 16),
                      if (_selectedPaymentTiming == 'CUSTOM')
                        Expanded(
                          child: TextFormField(
                            initialValue: _customPaymentDay?.toString() ?? '',
                            decoration: const InputDecoration(
                              labelText: 'Day of period (e.g. 15)',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (v) =>
                                _customPaymentDay = int.tryParse(v),
                            keyboardType: TextInputType.number,
                          ),
                        )
                      else
                        const Expanded(child: SizedBox()),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _dropdown(
                          'IBR Type',
                          _selectedIbrType,
                          ['ANNUALISED', 'PERIOD_SPECIFIC'],
                          (val) => setState(() => _selectedIbrType = val!),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _field(
                          'IBR Rate (%) *',
                          _rateCtrl,
                          isNumber: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  const Text(
                    'Additional Components (Optional)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          'Security Deposit (₹)',
                          _depositCtrl,
                          isNumber: true,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _field(
                          'Direct Costs (₹)',
                          _directCostsCtrl,
                          isNumber: true,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _field(
                          'Incentives (₹)',
                          _incentivesCtrl,
                          isNumber: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _field(
                          'Restoration Costs (₹)',
                          _restorationCtrl,
                          isNumber: true,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _field(
                          'Extension Option (Months)',
                          _extensionCtrl,
                          isNumber: true,
                        ),
                      ),
                      const Expanded(child: SizedBox()),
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
                    DataCell(_statusBadge(c.status)),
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
                            tooltip: 'Details',
                            icon: const Icon(
                              Icons.remove_red_eye,
                              color: Color(0xFF4F46E5),
                              size: 20,
                            ),
                            onPressed: () {
                              showDialog(
                                context: context,
                                builder: (context) => Dialog(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: SizedBox(
                                    width: 800,
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Align(
                                          alignment: Alignment.topRight,
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              top: 8.0,
                                              right: 8.0,
                                            ),
                                            child: IconButton(
                                              icon: const Icon(Icons.close),
                                              onPressed: () =>
                                                  Navigator.pop(context),
                                            ),
                                          ),
                                        ),
                                        Flexible(
                                          child: SingleChildScrollView(
                                            child: Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 24,
                                                left: 24,
                                                right: 24,
                                              ),
                                              child: _buildContractDetail(c),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Color(0xFFEF4444),
                              size: 20,
                            ),
                            onPressed: () {
                              ref
                                  .read(leaseContractsProvider.notifier)
                                  .removeContract(c.id);
                              if (_expandedContractId == c.id) {
                                setState(() => _expandedContractId = null);
                              }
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

  // ─── Contract Detail (Expanded) ─────────────────

  Widget _buildContractDetail(LeaseContractModel c) {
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
          // Header
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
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
                      '${c.contractReference}  •  ${c.vendor ?? 'No Vendor'}  •  ${c.scope}  •  ${c.paymentFrequency}  •  ${c.paymentTiming}  •  ${c.termMonths} months',
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    _chip(
                      'PV',
                      '₹${_fmtAmt(c.initialLiability)}',
                      const Color(0xFFF59E0B),
                    ),
                    const SizedBox(width: 8),
                    _chip(
                      'ROU',
                      '₹${_fmtAmt(c.initialROU)}',
                      const Color(0xFF8B5CF6),
                    ),
                    const SizedBox(width: 12),
                    IconButton(
                      icon: const Icon(
                        Icons.close,
                        size: 20,
                        color: Color(0xFF94A3B8),
                      ),
                      onPressed: () =>
                          setState(() => _expandedContractId = null),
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
            child: Row(
              children: [
                if (c.status != 'TERMINATED') ...[
                  OutlinedButton.icon(
                    onPressed: () => _showModifyDialog(c),
                    icon: const Icon(Icons.edit_document, size: 16),
                    label: const Text('Modify'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF10B981),
                      side: const BorderSide(color: Color(0xFF10B981)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _showTerminationDialog(c),
                    icon: const Icon(Icons.block, size: 16),
                    label: const Text('Terminate'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFEF4444),
                      side: const BorderSide(color: Color(0xFFEF4444)),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                OutlinedButton.icon(
                  onPressed: () => LeaseApiService.downloadExcel(
                    LeaseFormData(
                      title: c.title,
                      leaseTermMonths: c.termMonths,
                      monthlyPayment: c.monthlyPayment,
                      initialDiscountRate: c.discountRate,
                      commencementDate: c.commencementDate,
                      initialDirectCosts: c.initialDirectCosts,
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
                  ),
                  icon: const Icon(Icons.download, size: 16),
                  label: const Text('Export Excel'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF3B82F6),
                    side: const BorderSide(color: Color(0xFF3B82F6)),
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
            'Add a contract above, or bulk import via CSV.',
            style: TextStyle(color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevatedButton.icon(
                onPressed: () => setState(() => _showCreateForm = true),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add Contract'),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _uploadCSV,
                icon: const Icon(Icons.upload_file, size: 18),
                label: const Text('Import CSV'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF4F46E5),
                  side: const BorderSide(color: Color(0xFF4F46E5)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─── Utility Widgets ────────────────────────────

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
                  child: Text(e, style: const TextStyle(fontSize: 13)),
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
