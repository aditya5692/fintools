import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/providers/notifications_provider.dart';
import '../../../../core/providers/user_provider.dart';
import '../../../../core/storage/web_storage.dart';
import '../../../../core/widgets/responsive_widgets.dart';
import '../../../audit/data/audit_service.dart';
import '../../../lease_contracts/data/lease_api_service.dart';
import '../../../lease_contracts/data/lease_contract_model.dart';
import '../../../lease_contracts/providers/lease_contracts_provider.dart';

/// Bulk Portfolio Migration & Balance-Sheet Reconciliation Studio.
/// Supports Excel (.xlsx) / CSV upload, optional per-lease audited balances,
/// automatic internal PV & Retrospective ROU computation, exact pro-rata
/// reconciliation to Audited Balance Sheet totals (₹0.00 variance), and
/// one-click portfolio import with audit working paper export.
class BulkMigrationPanel extends ConsumerStatefulWidget {
  const BulkMigrationPanel({super.key});

  @override
  ConsumerState<BulkMigrationPanel> createState() => _BulkMigrationPanelState();
}

class _BulkMigrationPanelState extends ConsumerState<BulkMigrationPanel> {
  late final TextEditingController _cutoverDateCtrl;
  final _targetLiabCtrl = TextEditingController(text: '');
  final _targetRouCtrl = TextEditingController(text: '');
  final _taxRateCtrl = TextEditingController(text: '25.0');

  @override
  void initState() {
    super.initState();
    final fy = ref.read(userProfileProvider).financialYearStart;
    final defaultDate = fy.startsWith('January')
        ? '01-01-2026'
        : fy.startsWith('July')
        ? '01-07-2026'
        : '01-04-2026';
    _cutoverDateCtrl = TextEditingController(text: defaultDate);
  }

  String _reconciliationMode = 'PRO_RATA_RECONCILE';
  List<Map<String, dynamic>> _stagedLeases = [];
  Map<String, dynamic>? _reconciledData;
  bool _isUploading = false;
  bool _isComputing = false;
  bool _isDownloadingTemplate = false;
  bool _imported = false;

  final _inrFmt = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  @override
  void dispose() {
    _cutoverDateCtrl.dispose();
    _targetLiabCtrl.dispose();
    _targetRouCtrl.dispose();
    _taxRateCtrl.dispose();
    super.dispose();
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError
            ? const Color(0xFFDC2626)
            : const Color(0xFF10B981),
      ),
    );
  }

  void _loadSampleMigration() {
    setState(() {
      _imported = false;
      _reconciledData = null;
      _cutoverDateCtrl.text = '01-04-2026';
      _stagedLeases = [
        {
          'title': 'Mumbai BKC Corporate HQ',
          'contractReference': 'LSE-MUM-001',
          'vendor': 'Maker Maxity Realty LLP',
          'scope': 'PROPERTY',
          'currency': 'INR',
          'originalStartDate': '2024-04-01',
          'originalTermMonths': 60,
          'remainingTermMonths': 36,
          'periodicPayment': 450000.0,
          'paymentFrequency': 'MONTHLY',
          'paymentTiming': 'BEGINNING',
          'historicalIBR': 9.25,
          'escalationRate': 5.0,
          'escalationFrequencyMonths': 12,
          'rentFreePeriods': 0,
          'securityDeposit': 2700000.0,
          'restorationCosts': 500000.0,
          'carryingLiability': 14850000.0,
          'carryingRou': 13620000.0,
        },
        {
          'title': 'Bengaluru Tech Park Floor 4',
          'contractReference': 'LSE-BLR-002',
          'vendor': 'Prestige Estates Projects',
          'scope': 'PROPERTY',
          'currency': 'INR',
          'originalStartDate': '2025-04-01',
          'originalTermMonths': 60,
          'remainingTermMonths': 48,
          'periodicPayment': 280000.0,
          'paymentFrequency': 'MONTHLY',
          'paymentTiming': 'END',
          'historicalIBR': 9.5,
          'escalationRate': 5.0,
          'escalationFrequencyMonths': 12,
          'rentFreePeriods': 0,
          'securityDeposit': 1680000.0,
          'restorationCosts': 250000.0,
          'carryingLiability': null,
          'carryingRou': null,
        },
        {
          'title': 'Pune Chakan Logistics Hub',
          'contractReference': 'LSE-PUN-003',
          'vendor': 'IndoSpace Industrial Parks',
          'scope': 'PROPERTY',
          'currency': 'INR',
          'originalStartDate': '2024-10-01',
          'originalTermMonths': 48,
          'remainingTermMonths': 30,
          'periodicPayment': 540000.0,
          'paymentFrequency': 'QUARTERLY',
          'paymentTiming': 'END',
          'historicalIBR': 9.0,
          'escalationRate': 4.0,
          'escalationFrequencyMonths': 12,
          'rentFreePeriods': 0,
          'securityDeposit': 1000000.0,
          'restorationCosts': 0.0,
          'carryingLiability': null,
          'carryingRou': null,
        },
      ];
      // Realistic audited Balance Sheet totals (slightly different from raw PV to demonstrate exact ₹0.00 true-up!)
      _targetLiabCtrl.text = '32500000';
      _targetRouCtrl.text = '29800000';
    });
    _toast(
      'Loaded 3 sample leases (1 with known audited balances, 2 blank for auto-compute + Balance Sheet reconciliation). Click "Compute & Reconcile Portfolio"!',
    );
  }

  Future<void> _downloadExcelTemplate() async {
    setState(() => _isDownloadingTemplate = true);
    try {
      final uri = Uri.parse('${LeaseApiService.baseUrl}/migration-template');
      final headers = await LeaseApiService.authHeaders();
      final res = await http.get(uri, headers: headers);
      if (res.statusCode == 200) {
        triggerBrowserDownload(
          res.bodyBytes,
          'Fintools_Portfolio_Migration_Template.xlsx',
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        );
        _toast('Downloaded Fintools_Portfolio_Migration_Template.xlsx');
      } else {
        throw Exception('Server returned ${res.statusCode}');
      }
    } catch (e) {
      _toast('Template download failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isDownloadingTemplate = false);
    }
  }

  Future<void> _uploadSpreadsheet() async {
    setState(() => _isUploading = true);
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'csv'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) {
        setState(() => _isUploading = false);
        return;
      }
      final file = picked.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw Exception('Selected file is empty.');
      }

      final uri = Uri.parse('${LeaseApiService.baseUrl}/migration-parse');
      final headers = await LeaseApiService.authHeaders();
      final isXlsx = file.name.toLowerCase().endsWith('.xlsx');
      final res = await http.post(
        uri,
        headers: headers,
        body: jsonEncode({
          'fileName': file.name,
          if (isXlsx)
            'fileBase64': base64Encode(bytes)
          else
            'csvText': utf8.decode(bytes, allowMalformed: true),
        }),
      );
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200) {
        final leases = ((body['leases'] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        setState(() {
          _stagedLeases = leases;
          _reconciledData = null;
          _imported = false;
        });
        _toast(
          'Parsed ${leases.length} lease(s) from ${file.name}. Review balances or enter Audited Balance Sheet Totals below.',
        );
      } else {
        throw Exception(body['error'] ?? 'Could not parse file');
      }
    } catch (e) {
      _toast('Upload error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _showAddOrEditLeaseDialog({int? editIndex}) async {
    final existing = editIndex != null ? _stagedLeases[editIndex] : null;
    final titleCtrl = TextEditingController(
      text: existing?['title']?.toString() ?? '',
    );
    final refCtrl = TextEditingController(
      text: existing?['contractReference']?.toString() ?? '',
    );
    final vendorCtrl = TextEditingController(
      text: existing?['vendor']?.toString() ?? '',
    );
    final origStartCtrl = TextEditingController(
      text: existing?['originalStartDate']?.toString() ?? '',
    );
    final origTermCtrl = TextEditingController(
      text: existing?['originalTermMonths']?.toString() ?? '',
    );
    final remTermCtrl = TextEditingController(
      text: (existing?['remainingTermMonths'] ?? 36).toString(),
    );
    final rentCtrl = TextEditingController(
      text: (existing?['periodicPayment'] ?? 100000).toString(),
    );
    final ibrCtrl = TextEditingController(
      text: (existing?['historicalIBR'] ?? 9.25).toString(),
    );
    final escCtrl = TextEditingController(
      text: (existing?['escalationRate'] ?? 0).toString(),
    );
    final escFreqCtrl = TextEditingController(
      text: (existing?['escalationFrequencyMonths'] ?? 12).toString(),
    );
    final depositCtrl = TextEditingController(
      text: (existing?['securityDeposit'] ?? 0).toString(),
    );
    final aroCtrl = TextEditingController(
      text: (existing?['restorationCosts'] ?? 0).toString(),
    );
    final liabCtrl = TextEditingController(
      text: existing?['carryingLiability'] != null
          ? existing!['carryingLiability'].toString()
          : '',
    );
    final rouCtrl = TextEditingController(
      text: existing?['carryingRou'] != null
          ? existing!['carryingRou'].toString()
          : '',
    );
    String scope = (existing?['scope'] ?? 'PROPERTY').toString();
    String freq = (existing?['paymentFrequency'] ?? 'MONTHLY').toString();
    String timing = (existing?['paymentTiming'] ?? 'END').toString();
    String currency = (existing?['currency'] ?? 'INR').toString();

    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(
            editIndex == null
                ? 'Add Lease to Migration Batch'
                : 'Edit Migrated Lease',
          ),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Leave Audited Opening Liability & ROU blank if you do not know individual lease figures — Fintools will compute & reconcile them to your Balance Sheet totals.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _dlgField('Lease Title *', titleCtrl, width: 300),
                      _dlgField('Contract Ref', refCtrl, width: 150),
                      _dlgField('Vendor / Lessor', vendorCtrl, width: 150),
                      SizedBox(
                        width: 150,
                        child: DropdownButtonFormField<String>(
                          initialValue: scope,
                          decoration: const InputDecoration(
                            labelText: 'Asset Class',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'PROPERTY', child: Text('Property')),
                            DropdownMenuItem(value: 'EQUIPMENT', child: Text('Equipment')),
                            DropdownMenuItem(value: 'VEHICLE', child: Text('Vehicle')),
                            DropdownMenuItem(value: 'IT', child: Text('IT / Tech')),
                            DropdownMenuItem(value: 'LAND', child: Text('Land')),
                          ],
                          onChanged: (v) => setDialogState(() => scope = v ?? 'PROPERTY'),
                        ),
                      ),
                      SizedBox(
                        width: 140,
                        child: DropdownButtonFormField<String>(
                          initialValue: currency,
                          decoration: const InputDecoration(
                            labelText: 'Currency',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'INR', child: Text('INR (₹)')),
                            DropdownMenuItem(value: 'USD', child: Text('USD (\$)')),
                            DropdownMenuItem(value: 'EUR', child: Text('EUR (€)')),
                            DropdownMenuItem(value: 'GBP', child: Text('GBP (£)')),
                          ],
                          onChanged: (v) => setDialogState(() => currency = v ?? 'INR'),
                        ),
                      ),
                      _dlgField('Original Start (DD-MM-YYYY)', origStartCtrl, width: 195),
                      _dlgField('Original Term (Mos)', origTermCtrl, width: 140),
                      _dlgField('Remaining Months *', remTermCtrl, width: 150),
                      _dlgField('Periodic Rent *', rentCtrl, width: 150),
                      SizedBox(
                        width: 150,
                        child: DropdownButtonFormField<String>(
                          initialValue: freq,
                          decoration: const InputDecoration(
                            labelText: 'Frequency',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'MONTHLY', child: Text('Monthly')),
                            DropdownMenuItem(value: 'QUARTERLY', child: Text('Quarterly')),
                            DropdownMenuItem(value: 'SEMI_ANNUAL', child: Text('Semi-Annual')),
                            DropdownMenuItem(value: 'ANNUAL', child: Text('Annual')),
                          ],
                          onChanged: (v) => setDialogState(() => freq = v ?? 'MONTHLY'),
                        ),
                      ),
                      SizedBox(
                        width: 150,
                        child: DropdownButtonFormField<String>(
                          initialValue: timing,
                          decoration: const InputDecoration(
                            labelText: 'Payment Timing',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'END', child: Text('Arrears (End)')),
                            DropdownMenuItem(value: 'BEGINNING', child: Text('Advance (Begin)')),
                          ],
                          onChanged: (v) => setDialogState(() => timing = v ?? 'END'),
                        ),
                      ),
                      _dlgField('Historical IBR (%) *', ibrCtrl, width: 150),
                      _dlgField('Escalation (% p.a.)', escCtrl, width: 150),
                      _dlgField('Esc. Freq (Mos)', escFreqCtrl, width: 140),
                      _dlgField('Security Deposit', depositCtrl, width: 150),
                      _dlgField('Restoration / ARO', aroCtrl, width: 150),
                      _dlgField(
                        'Audited Liability (Optional)',
                        liabCtrl,
                        width: 200,
                        hint: 'Blank = Auto-Compute',
                      ),
                      _dlgField(
                        'Audited ROU (Optional)',
                        rouCtrl,
                        width: 200,
                        hint: 'Blank = Auto-Compute',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty) return;
                final liabVal = double.tryParse(liabCtrl.text.replaceAll(',', '').trim());
                final rouVal = double.tryParse(rouCtrl.text.replaceAll(',', '').trim());
                Navigator.of(ctx).pop({
                  'title': titleCtrl.text.trim(),
                  'contractReference': refCtrl.text.trim(),
                  'vendor': vendorCtrl.text.trim(),
                  'scope': scope,
                  'currency': currency,
                  if (origStartCtrl.text.trim().isNotEmpty)
                    'originalStartDate': normalizeToIsoDateOrEmpty(origStartCtrl.text.trim()).isNotEmpty
                ? normalizeToIsoDateOrEmpty(origStartCtrl.text.trim())
                : origStartCtrl.text.trim(),
                  if (int.tryParse(origTermCtrl.text.trim()) != null)
                    'originalTermMonths': int.parse(origTermCtrl.text.trim()),
                  'remainingTermMonths':
                      int.tryParse(remTermCtrl.text.trim()) ?? 36,
                  'periodicPayment':
                      double.tryParse(rentCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'paymentFrequency': freq,
                  'paymentTiming': timing,
                  'historicalIBR':
                      double.tryParse(ibrCtrl.text.trim()) ?? 9.0,
                  'escalationRate':
                      double.tryParse(escCtrl.text.trim()) ?? 0.0,
                  'escalationFrequencyMonths':
                      int.tryParse(escFreqCtrl.text.trim()) ?? 12,
                  'rentFreePeriods': 0,
                  'securityDeposit':
                      double.tryParse(depositCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'restorationCosts':
                      double.tryParse(aroCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'carryingLiability':
                      (liabVal != null && liabVal > 0) ? liabVal : null,
                  'carryingRou':
                      (rouVal != null && rouVal > 0) ? rouVal : null,
                });
              },
              child: Text(editIndex == null ? 'Add Lease' : 'Save Changes'),
            ),
          ],
        ),
      ),
    );

    if (saved != null) {
      setState(() {
        _reconciledData = null;
        _imported = false;
        if (editIndex == null) {
          _stagedLeases = [..._stagedLeases, saved];
        } else {
          final copy = [..._stagedLeases];
          copy[editIndex] = saved;
          _stagedLeases = copy;
        }
      });
    }
  }

  Widget _dlgField(
    String label,
    TextEditingController ctrl, {
    double width = 160,
    String? hint,
  }) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: ctrl,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  Future<void> _computeAndReconcile() async {
    if (_stagedLeases.isEmpty) {
      _toast('Upload an Excel/CSV file or add at least one lease first.', isError: true);
      return;
    }
    setState(() => _isComputing = true);
    try {
      final targetLiab = double.tryParse(
        _targetLiabCtrl.text.replaceAll(',', '').trim(),
      );
      final targetRou = double.tryParse(
        _targetRouCtrl.text.replaceAll(',', '').trim(),
      );
      final taxRate = double.tryParse(_taxRateCtrl.text.trim()) ?? 25.0;

      final uri = Uri.parse('${LeaseApiService.baseUrl}/migration-reconcile');
      final headers = await LeaseApiService.authHeaders();
      final res = await http.post(
        uri,
        headers: headers,
        body: jsonEncode({
          'cutoverDate': normalizeToIsoDateOrEmpty(_cutoverDateCtrl.text.trim()).isNotEmpty
              ? normalizeToIsoDateOrEmpty(_cutoverDateCtrl.text.trim())
              : _cutoverDateCtrl.text.trim(),
          if (targetLiab != null && targetLiab > 0)
            'targetTotalLiability': targetLiab,
          if (targetRou != null && targetRou > 0) 'targetTotalRou': targetRou,
          'reconciliationMode': _reconciliationMode,
          'taxRate': taxRate,
          'leases': _stagedLeases,
        }),
      );
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200) {
        final data = body['data'] as Map<String, dynamic>;
        setState(() {
          _reconciledData = data;
          _imported = false;
        });
        final summary = data['summary'] as Map<String, dynamic>;
        ref.read(notificationsProvider.notifier).notify(
          title: 'Portfolio Migration Reconciled',
          message:
              '${summary['leaseCount']} lease(s) reconciled as of ${_cutoverDateCtrl.text.trim()} (Liability ${_inrFmt.format(summary['totalAllocatedLiability'])}, ROU ${_inrFmt.format(summary['totalAllocatedRou'])}).',
          category: NotificationCategory.reports,
          severity: NotificationSeverity.success,
          actionRoute: '/transitions?approach=cutover',
          actionLabel: 'Review migration',
        );
        ref.read(auditServiceProvider).logEvent(
          action: 'Migration Reconciled',
          module: 'Migration',
          details:
              'Reconciled ${summary['leaseCount']} lease(s) as of ${_cutoverDateCtrl.text.trim()} ($_reconciliationMode). Allocated Liab: ${summary['totalAllocatedLiability']}, ROU: ${summary['totalAllocatedRou']}.',
        );
      } else {
        throw Exception(body['error'] ?? body['message'] ?? 'Reconciliation failed');
      }
    } catch (e) {
      _toast('Reconciliation error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isComputing = false);
    }
  }

  void _downloadReconciliationCsv() {
    if (_reconciledData == null) return;
    final leases = (_reconciledData!['leases'] as List?) ?? const [];
    final summary = _reconciledData!['summary'] as Map<String, dynamic>;
    final buf = StringBuffer(
      'Lease Title,Contract Ref,Vendor,Scope,Currency,Remaining Months,Frequency,IBR %,Escalation %,Computed PV,Base Liability,Liab Adjustment,Allocated Opening Liability,Liab Source,Base ROU,ROU Adjustment,Allocated Opening ROU,ROU Source\n',
    );
    for (final raw in leases) {
      final l = raw as Map<String, dynamic>;
      String q(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
      buf.writeln(
        '${q(l['title'])},${q(l['contractReference'])},${q(l['vendor'])},${q(l['scope'])},${q(l['currency'])},${l['remainingTermMonths']},${l['paymentFrequency']},${l['historicalIBR']},${l['escalationRate']},${l['computedPV']},${l['baseLiability']},${l['liabilityAdjustment']},${l['finalLiability']},${l['liabilitySource']},${l['baseRou']},${l['rouAdjustment']},${l['finalRou']},${l['rouSource']}',
      );
    }
    buf.writeln('');
    buf.writeln(
      '"PORTFOLIO TOTAL",,,,,,,,,${summary['totalComputedPV']},${summary['totalBaseLiability']},${summary['liabilityVarianceBefore']},${summary['totalAllocatedLiability']},"Audited Target: ${summary['targetAuditedLiability'] ?? 'N/A'} | Residual Variance: ${summary['liabilityVarianceAfter']}",${summary['totalBaseRou']},${summary['rouVarianceBefore']},${summary['totalAllocatedRou']},"Audited Target: ${summary['targetAuditedRou'] ?? 'N/A'} | Residual Variance: ${summary['rouVarianceAfter']}"',
    );

    triggerBrowserDownload(
      Uint8List.fromList(utf8.encode(buf.toString())),
      'Fintools_Migration_Audit_Reconciliation_${_cutoverDateCtrl.text.trim()}.csv',
      'text/csv',
    );
    ref.read(auditServiceProvider).logEvent(
      action: 'Migration Proof Exported',
      module: 'Migration',
      details:
          'Downloaded Audit Reconciliation CSV for ${summary['leaseCount']} migrated leases.',
    );
    _toast('Downloaded Migration Audit Reconciliation CSV!');
  }

  void _importAllToPortfolio() {
    if (_reconciledData == null) return;
    final rawLeases = (_reconciledData!['leases'] as List?) ?? const [];
    final cutoverDate = parseFlexibleDate(_cutoverDateCtrl.text.trim());
    final models = rawLeases.map((raw) {
      final l = Map<String, dynamic>.from(raw as Map);
      final sched = ((l['prospectiveSchedule'] as List?) ?? const [])
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList();
      return LeaseContractModel(
        title: (l['title'] ?? 'Migrated Lease').toString(),
        contractReference: (l['contractReference'] ?? '').toString(),
        vendor: (l['vendor'] ?? '').toString().isEmpty
            ? null
            : l['vendor'].toString(),
        scope: (l['scope'] ?? 'PROPERTY').toString(),
        currency: (l['currency'] ?? 'INR').toString(),
        termMonths: (l['remainingTermMonths'] as num?)?.toInt() ?? 36,
        monthlyPayment: (l['periodicPayment'] as num?)?.toDouble() ?? 0.0,
        paymentFrequency: (l['paymentFrequency'] ?? 'MONTHLY').toString(),
        paymentTiming: (l['paymentTiming'] ?? 'END').toString(),
        discountRate: (l['historicalIBR'] as num?)?.toDouble() ?? 9.0,
        ibrType: (l['ibrType'] ?? 'ANNUALISED').toString(),
        escalationRate: (l['escalationRate'] as num?)?.toDouble() ?? 0.0,
        escalationFrequencyMonths:
            (l['escalationFrequencyMonths'] as num?)?.toInt() ?? 12,
        rentFreePeriods: (l['rentFreePeriods'] as num?)?.toInt() ?? 0,
        securityDeposit: (l['securityDeposit'] as num?)?.toDouble() ?? 0.0,
        restorationCosts: (l['restorationCosts'] as num?)?.toDouble() ?? 0.0,
        initialLiability: (l['finalLiability'] as num?)?.toDouble() ?? 0.0,
        initialROU: (l['finalRou'] as num?)?.toDouble() ?? 0.0,
        commencementDate: cutoverDate,
        status: 'ACTIVE',
        approvalStatus: 'PENDING_REVIEW',
        schedule: sched,
      );
    }).toList();

    ref.read(leaseContractsProvider.notifier).addContracts(models);
    setState(() => _imported = true);
    _toast(
      'Imported ${models.length} reconciled lease(s) into your Lease Portfolio!',
    );
  }

  Widget _sourceBadge(String source) {
    Color bg;
    Color fg;
    String label;
    switch (source) {
      case 'PROVIDED':
        bg = const Color(0xFFD1FAE5);
        fg = const Color(0xFF065F46);
        label = 'Provided';
        break;
      case 'RECONCILED':
        bg = const Color(0xFFEEF2FF);
        fg = const Color(0xFF4338CA);
        label = 'Reconciled';
        break;
      case 'ESTIMATED_RETRO':
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFF92400E);
        label = 'Retro-ROU';
        break;
      case 'COMPUTED':
        bg = const Color(0xFFE0F2FE);
        fg = const Color(0xFF0369A1);
        label = 'Auto-PV';
        break;
      default:
        bg = const Color(0xFFF1F5F9);
        fg = const Color(0xFF475569);
        label = 'Estimated';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  int get _activeStep {
    if (_imported) return 3;
    if (_reconciledData != null) return 2;
    if (_stagedLeases.isNotEmpty) return 1;
    return 0;
  }

  Widget _buildStepperBar() {
    const labels = [
      '1. Load Portfolio',
      '2. Audited BS Totals',
      '3. Verify ₹0.00 Proof',
      '4. Go Live',
    ];
    final step = _activeStep;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        children: List.generate(labels.length, (i) {
          final done = i < step;
          final current = i == step;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                done
                    ? Icons.check_circle
                    : current
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 18,
                color: done
                    ? const Color(0xFF10B981)
                    : current
                    ? const Color(0xFF4F46E5)
                    : const Color(0xFFCBD5E1),
              ),
              const SizedBox(width: 6),
              Text(
                labels[i],
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: current || done ? FontWeight.w700 : FontWeight.w500,
                  color: done
                      ? const Color(0xFF059669)
                      : current
                      ? const Color(0xFF0F172A)
                      : const Color(0xFF94A3B8),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildStepperBar(),
        const SizedBox(height: 18),
        // Step 1: Upload / Template / Cutover Date
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.upload_file_rounded, color: Color(0xFF4F46E5)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Step 1 · Upload Your Portfolio (Excel / CSV) or Build Batch',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Migrate 10 to 500 leases in one go from Excel, LeaseQuery, Nakisa, SAP, or Tally. Supports escalations, quarterly/annual rents, security deposits, ARO provisions, and optional per-lease audited balances.',
                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    onPressed: _isUploading ? null : _uploadSpreadsheet,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    icon: _isUploading
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text(
                      _isUploading ? 'Parsing file...' : 'Upload Excel (.xlsx) / CSV',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isDownloadingTemplate
                        ? null
                        : _downloadExcelTemplate,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: Text(
                      _isDownloadingTemplate
                          ? 'Preparing...'
                          : 'Download Excel Template',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _loadSampleMigration,
                    icon: const Icon(Icons.auto_awesome, size: 17),
                    label: const Text('Try 3-Lease Sample Migration'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showAddOrEditLeaseDialog(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Lease Row'),
                  ),
                ],
              ),
              if (_stagedLeases.isNotEmpty) ...[
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Staged Leases (${_stagedLeases.length})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _stagedLeases = [];
                        _reconciledData = null;
                        _imported = false;
                      }),
                      child: const Text('Clear batch'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(
                      const Color(0xFFF8FAFC),
                    ),
                    columnSpacing: 18,
                    columns: const [
                      DataColumn(label: Text('Lease Title')),
                      DataColumn(label: Text('Freq / Esc')),
                      DataColumn(label: Text('Rem. Mos')),
                      DataColumn(label: Text('Periodic Rent')),
                      DataColumn(label: Text('IBR %')),
                      DataColumn(label: Text('Audited Liab')),
                      DataColumn(label: Text('Audited ROU')),
                      DataColumn(label: Text('Actions')),
                    ],
                    rows: List.generate(_stagedLeases.length, (i) {
                      final l = _stagedLeases[i];
                      final liab = l['carryingLiability'] as num?;
                      final rou = l['carryingRou'] as num?;
                      return DataRow(
                        cells: [
                          DataCell(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  (l['title'] ?? '').toString(),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                if ((l['vendor'] ?? '').toString().isNotEmpty)
                                  Text(
                                    l['vendor'].toString(),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          DataCell(
                            Text(
                              '${l['paymentFrequency'] ?? 'MONTHLY'}'
                              '${((l['escalationRate'] as num?) ?? 0) > 0 ? ' • +${l['escalationRate']}%' : ''}',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          ),
                          DataCell(Text('${l['remainingTermMonths']}m')),
                          DataCell(
                            Text(
                              _inrFmt.format(
                                (l['periodicPayment'] as num?) ?? 0,
                              ),
                            ),
                          ),
                          DataCell(Text('${l['historicalIBR']}%')),
                          DataCell(
                            liab != null && liab > 0
                                ? Text(_inrFmt.format(liab))
                                : _sourceBadge('COMPUTED'),
                          ),
                          DataCell(
                            rou != null && rou > 0
                                ? Text(_inrFmt.format(rou))
                                : _sourceBadge(
                                    (l['originalStartDate'] != null ||
                                            l['originalTermMonths'] != null)
                                        ? 'ESTIMATED_RETRO'
                                        : 'ESTIMATED_FROM_LIAB',
                                  ),
                          ),
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Edit lease',
                                  icon: const Icon(
                                    Icons.edit_outlined,
                                    size: 17,
                                  ),
                                  onPressed: () =>
                                      _showAddOrEditLeaseDialog(editIndex: i),
                                ),
                                IconButton(
                                  tooltip: 'Remove lease',
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 17,
                                    color: Color(0xFFDC2626),
                                  ),
                                  onPressed: () => setState(() {
                                    _stagedLeases = [
                                      ..._stagedLeases.sublist(0, i),
                                      ..._stagedLeases.sublist(i + 1),
                                    ];
                                    _reconciledData = null;
                                  }),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    }),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 20),

        // Step 2: Audited Balance Sheet Totals & Reconciliation Engine
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.balance_rounded, color: Color(0xFF4F46E5)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Step 2 · Balance Sheet Reconciliation (When Per-Lease Audited Numbers Are Missing)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Enter your Audited Balance Sheet Total Lease Liability & Total ROU Asset (optional). For any lease left blank, Fintools computes PV & Retrospective Depreciated ROU internally and reconciles the total to match your Audited Balance Sheet to ₹0.00.',
                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              ResponsiveGrid(
                desktopCols: 4,
                tabletCols: 2,
                mobileCols: 1,
                spacing: 14,
                runSpacing: 14,
                children: [
                  TextField(
                    controller: _cutoverDateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Cutover Date (DD-MM-YYYY)',
                      helperText: 'e.g. 01-04-2026 (day after BS date)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  TextField(
                    controller: _targetLiabCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Audited BS Total Lease Liability (₹)',
                      hintText: 'Optional — leave blank for auto sum',
                      helperText: 'From Balance Sheet / Notes to Accounts',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  TextField(
                    controller: _targetRouCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Audited BS Total ROU Asset (₹)',
                      hintText: 'Optional — leave blank for auto sum',
                      helperText: 'From Balance Sheet / Notes to Accounts',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  TextField(
                    controller: _taxRateCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Corporate Tax Rate (%)',
                      helperText: 'For Ind AS 12 opening DTA/DTL check',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    selected: _reconciliationMode == 'PRO_RATA_RECONCILE',
                    label: const Text(
                      'Auto-Reconcile Pro-Rata to Match Audited BS (₹0.00 Variance)',
                    ),
                    onSelected: (_) => setState(
                      () => _reconciliationMode = 'PRO_RATA_RECONCILE',
                    ),
                  ),
                  ChoiceChip(
                    selected: _reconciliationMode == 'COMPUTED_ONLY',
                    label: const Text(
                      'Keep Pure Computed & Show Variance Bridge',
                    ),
                    onSelected: (_) =>
                        setState(() => _reconciliationMode = 'COMPUTED_ONLY'),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: _isComputing ? null : _computeAndReconcile,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4F46E5),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                ),
                icon: _isComputing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.calculate_outlined, size: 19),
                label: Text(
                  _isComputing
                      ? 'Computing & Reconciling...'
                      : 'Compute & Reconcile Portfolio (${_stagedLeases.length} lease${_stagedLeases.length == 1 ? '' : 's'})',
                ),
              ),
            ],
          ),
        ),

        // Step 3: Reconciliation Proof & One-Click Import
        if (_reconciledData != null) ...[
          const SizedBox(height: 22),
          _buildReconciliationResults(),
        ],
      ],
    );
  }

  Widget _buildReconciliationResults() {
    final summary = _reconciledData!['summary'] as Map<String, dynamic>;
    final leases = (_reconciledData!['leases'] as List?) ?? const [];
    final journals =
        (_reconciledData!['consolidatedJournalEntries'] as List?) ?? const [];

    final liabVarAfter =
        (summary['liabilityVarianceAfter'] as num?)?.toDouble() ?? 0.0;
    final rouVarAfter =
        (summary['rouVarianceAfter'] as num?)?.toDouble() ?? 0.0;
    final isExactMatch = liabVarAfter.abs() < 0.01 && rouVarAfter.abs() < 0.01;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isExactMatch
              ? const Color(0xFFA7F3D0)
              : const Color(0xFFFDE68A),
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Proof Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isExactMatch
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(
                  isExactMatch ? Icons.verified_rounded : Icons.info_outline,
                  color: isExactMatch
                      ? const Color(0xFF059669)
                      : const Color(0xFFD97706),
                  size: 24,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isExactMatch
                            ? 'Balance Sheet Tied Out — Variance ₹0.00'
                            : 'Portfolio Computed — Opening Variance Bridge Identified',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          color: isExactMatch
                              ? const Color(0xFF065F46)
                              : const Color(0xFF92400E),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${summary['leaseCount']} lease(s) ready • ${summary['autoComputedLiabilityCount']} liabilities & ${summary['autoComputedRouCount']} ROUs auto-calculated internally.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: isExactMatch
                              ? const Color(0xFF047857)
                              : const Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Summary KPI cards
          ResponsiveGrid(
            desktopCols: 3,
            tabletCols: 2,
            mobileCols: 1,
            spacing: 14,
            runSpacing: 14,
            children: [
              _reconKpi(
                title: 'Opening Lease Liability',
                primary: _inrFmt.format(summary['totalAllocatedLiability']),
                lines: [
                  'Computed Base: ${_inrFmt.format(summary['totalBaseLiability'])}',
                  if (summary['targetAuditedLiability'] != null)
                    'Audited BS Target: ${_inrFmt.format(summary['targetAuditedLiability'])}',
                  if (summary['targetAuditedLiability'] != null)
                    'Variance Before → After: ${_inrFmt.format(summary['liabilityVarianceBefore'])} → ${_inrFmt.format(liabVarAfter)}',
                ],
                color: const Color(0xFF4F46E5),
              ),
              _reconKpi(
                title: 'Opening ROU Asset',
                primary: _inrFmt.format(summary['totalAllocatedRou']),
                lines: [
                  'Computed Base: ${_inrFmt.format(summary['totalBaseRou'])}',
                  if (summary['targetAuditedRou'] != null)
                    'Audited BS Target: ${_inrFmt.format(summary['targetAuditedRou'])}',
                  if (summary['targetAuditedRou'] != null)
                    'Variance Before → After: ${_inrFmt.format(summary['rouVarianceBefore'])} → ${_inrFmt.format(rouVarAfter)}',
                ],
                color: const Color(0xFF059669),
              ),
              _reconKpi(
                title: 'Ind AS 12 Opening Tax Check',
                primary: _inrFmt.format(summary['impliedNetDeferredTaxAsset']),
                lines: [
                  'Net Temp. Diff (Liab − ROU): ${_inrFmt.format(summary['impliedTemporaryDifference'])}',
                  'Implied Net DTA / (DTL) @ ${_taxRateCtrl.text}%',
                  'Matches Schedule III & Audit Notes',
                ],
                color: const Color(0xFF0F172A),
              ),
            ],
          ),

          const SizedBox(height: 20),
          const Text(
            'Per-Lease Allocation & Reconciliation Proof',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
              columnSpacing: 18,
              columns: const [
                DataColumn(label: Text('Lease')),
                DataColumn(label: Text('Computed PV')),
                DataColumn(label: Text('Liab Adj')),
                DataColumn(label: Text('Opening Liability')),
                DataColumn(label: Text('Liab Basis')),
                DataColumn(label: Text('ROU Adj')),
                DataColumn(label: Text('Opening ROU')),
                DataColumn(label: Text('ROU Basis')),
              ],
              rows: leases.map((raw) {
                final l = raw as Map<String, dynamic>;
                final lAdj = (l['liabilityAdjustment'] as num?)?.toDouble() ?? 0;
                final rAdj = (l['rouAdjustment'] as num?)?.toDouble() ?? 0;
                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        l['title'].toString(),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    DataCell(Text(_inrFmt.format(l['computedPV']))),
                    DataCell(
                      Text(
                        lAdj == 0
                            ? '—'
                            : '${lAdj > 0 ? '+' : ''}${_inrFmt.format(lAdj)}',
                        style: TextStyle(
                          color: lAdj == 0
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF4338CA),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        _inrFmt.format(l['finalLiability']),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    DataCell(_sourceBadge(l['liabilitySource'].toString())),
                    DataCell(
                      Text(
                        rAdj == 0
                            ? '—'
                            : '${rAdj > 0 ? '+' : ''}${_inrFmt.format(rAdj)}',
                        style: TextStyle(
                          color: rAdj == 0
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF059669),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    DataCell(
                      Text(
                        _inrFmt.format(l['finalRou']),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    DataCell(_sourceBadge(l['rouSource'].toString())),
                  ],
                );
              }).toList(),
            ),
          ),

          const SizedBox(height: 20),
          const Text(
            'Consolidated Cutover Opening Journal Entry',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          ...journals.map((raw) {
            final j = raw as Map<String, dynamic>;
            final dr = (j['debit'] as num?)?.toDouble() ?? 0;
            final cr = (j['credit'] as num?)?.toDouble() ?? 0;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          j['account'].toString(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13.5,
                          ),
                        ),
                        if (j['narration'] != null)
                          Text(
                            j['narration'].toString(),
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 130,
                    child: Text(
                      dr > 0 ? 'Dr ${_inrFmt.format(dr)}' : '—',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF059669),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 130,
                    child: Text(
                      cr > 0 ? 'Cr ${_inrFmt.format(cr)}' : '—',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),

          const SizedBox(height: 20),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: _imported ? null : _importAllToPortfolio,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 22,
                    vertical: 14,
                  ),
                ),
                icon: Icon(_imported ? Icons.check_circle : Icons.playlist_add_check),
                label: Text(
                  _imported
                      ? 'Imported ${leases.length} Leases to Portfolio ✓'
                      : 'Import All ${leases.length} Reconciled Leases into Portfolio',
                ),
              ),
              OutlinedButton.icon(
                onPressed: _downloadReconciliationCsv,
                icon: const Icon(Icons.download_outlined, size: 18),
                label: const Text('Download Audit Reconciliation CSV'),
              ),
            ],
          ),
          if (_imported) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFA7F3D0)),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Next natural steps:',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF065F46),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/contracts'),
                    icon: const Icon(Icons.description_outlined, size: 16),
                    label: const Text('Review Lease Contracts →'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/amortisation'),
                    icon: const Icon(Icons.table_chart_outlined, size: 16),
                    label: const Text('Inspect Schedules →'),
                  ),
                  TextButton.icon(
                    onPressed: () => context.go('/reporting'),
                    icon: const Icon(Icons.assessment_outlined, size: 16),
                    label: const Text('Generate Disclosures →'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _reconKpi({
    required String title,
    required String primary,
    required List<String> lines,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Color(0xFF64748B),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            primary,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 6),
          ...lines.map(
            (l) => Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                l,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFF475569),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
