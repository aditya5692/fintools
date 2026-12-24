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

/// Guided, layman-friendly 4-step First-Time Adoption Studio for:
///  - MODIFIED_RETROSPECTIVE_C8B2 (Simple C8(b)(ii) / Ind AS 101)
///  - MODIFIED_RETROSPECTIVE_C8B1 (Retrospective ROU C8(b)(i))
///  - FULL_RETROSPECTIVE (Para C3)
///
/// Supports Excel/CSV bulk upload, practical expedients (C10(c), Para 5, C10(d)),
/// mandatory Para C12 Operating Lease Commitments Reconciliation Bridge,
/// consolidated Day-1 opening journals with Ind AS 12 deferred tax,
/// and 1-click go-live import into Lease Contracts / Schedules / Disclosures.
class BulkAdoptionPanel extends ConsumerStatefulWidget {
  final String approach;
  const BulkAdoptionPanel({super.key, required this.approach});

  @override
  ConsumerState<BulkAdoptionPanel> createState() => _BulkAdoptionPanelState();
}

class _BulkAdoptionPanelState extends ConsumerState<BulkAdoptionPanel> {
  late final TextEditingController _adoptionDateCtrl;
  final _defaultIbrCtrl = TextEditingController(text: '9.25');
  final _taxRateCtrl = TextEditingController(text: '25.0');

  bool _applyShortTerm = true;
  bool _applyLowValue = true;
  bool _excludeIdc = true;

  List<Map<String, dynamic>> _stagedLeases = [];
  Map<String, dynamic>? _result;
  bool _isUploading = false;
  bool _isDownloadingTemplate = false;
  bool _isComputing = false;
  bool _imported = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(userProfileProvider);
    final fy = profile.financialYearStart;
    final defaultDate = fy.startsWith('January')
        ? '01-01-2026'
        : fy.startsWith('July')
        ? '01-07-2026'
        : '01-04-2026';
    _adoptionDateCtrl = TextEditingController(text: defaultDate);
  }

  @override
  void didUpdateWidget(covariant BulkAdoptionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.approach != widget.approach) {
      setState(() {
        _result = null;
        _imported = false;
      });
    }
  }

  @override
  void dispose() {
    _adoptionDateCtrl.dispose();
    _defaultIbrCtrl.dispose();
    _taxRateCtrl.dispose();
    super.dispose();
  }

  String get _approachKey {
    switch (widget.approach) {
      case 'MODIFIED_RETROSPECTIVE_C8B1':
        return 'c8b1';
      case 'FULL_RETROSPECTIVE':
        return 'full';
      default:
        return 'c8b2';
    }
  }

  bool get _needsOriginalStart =>
      widget.approach == 'MODIFIED_RETROSPECTIVE_C8B1' ||
      widget.approach == 'FULL_RETROSPECTIVE';

  NumberFormat _moneyFmt(String currency) {
    if (currency == 'USD') {
      return NumberFormat.currency(locale: 'en_US', symbol: '\$', decimalDigits: 2);
    }
    if (currency == 'EUR') {
      return NumberFormat.currency(locale: 'en_IE', symbol: '€', decimalDigits: 2);
    }
    return NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);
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

  void _loadSamplePortfolio() {
    final currency = ref.read(userProfileProvider).currency;
    setState(() {
      _result = null;
      _imported = false;
      _stagedLeases = [
        {
          'title': 'Mumbai HQ Corporate Office',
          'contractReference': 'HQ-MUM-01',
          'vendor': 'Lodha Commercial Spaces',
          'scope': 'PROPERTY',
          'currency': currency,
          'originalStartDate': '2024-04-01',
          'remainingTermMonths': 48,
          'periodicPayment': 350000.0,
          'paymentFrequency': 'MONTHLY',
          'paymentTiming': 'BEGINNING',
          'ibr': 9.25,
          'originalIBR': 8.75,
          'escalationRate': 5.0,
          'escalationFrequencyMonths': 12,
          'prepaidAccrued': 350000.0,
          'leaseIncentives': 0.0,
          'onerousLeaseProvision': 0.0,
          'restorationCosts': 400000.0,
          'securityDeposit': 2100000.0,
          'extensionMonths': 0,
          'extensionReasonablyCertain': false,
          'isLowValueAsset': false,
        },
        {
          'title': 'Bhiwandi Fulfilment Warehouse',
          'contractReference': 'WH-BWD-02',
          'vendor': 'IndoSpace Logistics LLP',
          'scope': 'PROPERTY',
          'currency': currency,
          'originalStartDate': '2024-10-01',
          'remainingTermMonths': 36,
          'periodicPayment': 600000.0,
          'paymentFrequency': 'QUARTERLY',
          'paymentTiming': 'END',
          'ibr': 9.5,
          'originalIBR': 9.0,
          'escalationRate': 5.0,
          'escalationFrequencyMonths': 12,
          'prepaidAccrued': -120000.0,
          'leaseIncentives': 0.0,
          'onerousLeaseProvision': 0.0,
          'restorationCosts': 0.0,
          'securityDeposit': 1200000.0,
          'extensionMonths': 12,
          'extensionReasonablyCertain': true,
          'isLowValueAsset': false,
        },
        {
          'title': 'Jaipur Sales Branch (Short-Term)',
          'contractReference': 'BR-JPR-03',
          'vendor': 'PinkCity Realtors',
          'scope': 'PROPERTY',
          'currency': currency,
          'originalStartDate': '2025-07-01',
          'remainingTermMonths': 9,
          'periodicPayment': 45000.0,
          'paymentFrequency': 'MONTHLY',
          'paymentTiming': 'END',
          'ibr': 9.25,
          'originalIBR': 9.25,
          'escalationRate': 0.0,
          'escalationFrequencyMonths': 12,
          'prepaidAccrued': 0.0,
          'leaseIncentives': 0.0,
          'onerousLeaseProvision': 0.0,
          'restorationCosts': 0.0,
          'securityDeposit': 90000.0,
          'extensionMonths': 0,
          'extensionReasonablyCertain': false,
          'isLowValueAsset': false,
        },
        {
          'title': 'Office Printers & Scanners',
          'contractReference': 'IT-PRT-04',
          'vendor': 'Ricoh India Leasing',
          'scope': 'IT',
          'currency': currency,
          'originalStartDate': '2025-04-01',
          'remainingTermMonths': 24,
          'periodicPayment': 12000.0,
          'paymentFrequency': 'MONTHLY',
          'paymentTiming': 'END',
          'ibr': 9.25,
          'originalIBR': 9.25,
          'escalationRate': 0.0,
          'escalationFrequencyMonths': 12,
          'prepaidAccrued': 0.0,
          'leaseIncentives': 0.0,
          'onerousLeaseProvision': 0.0,
          'restorationCosts': 0.0,
          'securityDeposit': 0.0,
          'extensionMonths': 0,
          'extensionReasonablyCertain': false,
          'isLowValueAsset': true,
        },
      ];
    });
    _toast(
      'Loaded 4 realistic sample leases (including a Short-Term branch & Low-Value IT lease to demonstrate C10 practical expedients!).',
    );
  }

  void _pullFromPortfolioDrafts() {
    final portfolio = ref.read(leaseContractsProvider);
    final drafts = portfolio.where((c) => c.status == 'DRAFT').toList();
    final source = drafts.isNotEmpty ? drafts : portfolio;
    if (source.isEmpty) {
      _toast(
        'No leases found in your portfolio yet. Upload Excel/CSV or load the sample adoption!',
        isError: true,
      );
      return;
    }
    setState(() {
      _result = null;
      _imported = false;
      _stagedLeases = source.map((c) {
        return <String, dynamic>{
          'title': c.title,
          'contractReference': c.contractReference,
          'vendor': c.vendor ?? '',
          'scope': c.scope,
          'currency': c.currency,
          if (c.commencementDate != null)
            'originalStartDate':
                c.commencementDate!.toIso8601String().split('T').first,
          'remainingTermMonths': c.termMonths,
          'periodicPayment': c.monthlyPayment,
          'paymentFrequency': c.paymentFrequency,
          'paymentTiming': c.paymentTiming,
          'ibr': c.discountRate,
          'originalIBR': c.discountRate,
          'escalationRate': c.escalationRate,
          'escalationFrequencyMonths': c.escalationFrequencyMonths,
          'prepaidAccrued': c.prepaidLeasePayments,
          'leaseIncentives': c.leaseIncentives,
          'onerousLeaseProvision': 0.0,
          'restorationCosts': c.restorationCosts,
          'securityDeposit': c.securityDeposit,
          'extensionMonths': c.extensionMonths,
          'extensionReasonablyCertain': c.extensionReasonablyCertain,
          'isLowValueAsset': c.applyLowValueExemption,
        };
      }).toList();
    });
    _toast(
      'Pulled ${source.length} ${drafts.isNotEmpty ? 'draft' : 'existing'} lease(s) from your workspace into Transition Studio.',
    );
  }

  Future<void> _downloadTemplate() async {
    setState(() => _isDownloadingTemplate = true);
    try {
      final uri = Uri.parse(
        '${LeaseApiService.baseUrl}/adoption-template?approach=$_approachKey',
      );
      final headers = await LeaseApiService.authHeaders();
      final res = await http.get(uri, headers: headers);
      if (res.statusCode == 200) {
        triggerBrowserDownload(
          res.bodyBytes,
          'Fintools_First_Time_Adoption_$_approachKey.xlsx',
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        );
        _toast('Downloaded Excel adoption template!');
      } else {
        throw Exception('HTTP ${res.statusCode}');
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
      final uri = Uri.parse('${LeaseApiService.baseUrl}/adoption-parse');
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
          _result = null;
          _imported = false;
        });
        _toast('Loaded ${leases.length} lease(s) from ${file.name}!');
      } else {
        throw Exception(body['error'] ?? 'Could not parse file');
      }
    } catch (e) {
      _toast('Upload error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _openAddEditLeaseDialog({int? editIndex}) async {
    final existing = editIndex != null ? _stagedLeases[editIndex] : null;
    final defaultCurrency = ref.read(userProfileProvider).currency;

    final titleCtrl = TextEditingController(text: existing?['title']?.toString() ?? '');
    final refCtrl = TextEditingController(text: existing?['contractReference']?.toString() ?? '');
    final vendorCtrl = TextEditingController(text: existing?['vendor']?.toString() ?? '');
    final origStartCtrl = TextEditingController(
      text: existing?['originalStartDate']?.toString() ?? '2024-04-01',
    );
    final remCtrl = TextEditingController(
      text: (existing?['remainingTermMonths'] ?? 36).toString(),
    );
    final rentCtrl = TextEditingController(
      text: (existing?['periodicPayment'] ?? 100000).toString(),
    );
    final ibrCtrl = TextEditingController(
      text: (existing?['ibr'] ?? _defaultIbrCtrl.text).toString(),
    );
    final escCtrl = TextEditingController(
      text: (existing?['escalationRate'] ?? 0).toString(),
    );
    final prepaidCtrl = TextEditingController(
      text: (existing?['prepaidAccrued'] ?? 0).toString(),
    );
    final incCtrl = TextEditingController(
      text: (existing?['leaseIncentives'] ?? 0).toString(),
    );
    final onerousCtrl = TextEditingController(
      text: (existing?['onerousLeaseProvision'] ?? 0).toString(),
    );
    final aroCtrl = TextEditingController(
      text: (existing?['restorationCosts'] ?? 0).toString(),
    );
    final depositCtrl = TextEditingController(
      text: (existing?['securityDeposit'] ?? 0).toString(),
    );
    final extCtrl = TextEditingController(
      text: (existing?['extensionMonths'] ?? 0).toString(),
    );

    String scope = (existing?['scope'] ?? 'PROPERTY').toString();
    String freq = (existing?['paymentFrequency'] ?? 'MONTHLY').toString();
    String timing = (existing?['paymentTiming'] ?? 'END').toString();
    String currency = (existing?['currency'] ?? defaultCurrency).toString();
    bool isLowValue = existing?['isLowValueAsset'] == true;

    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(editIndex == null ? 'Add Lease to Adoption Batch' : 'Edit Lease'),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Enter everyday lease details from your rental agreement. Practical expedients (short-term ≤ 12m, low-value) are applied automatically.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      _dlgBox('Lease Name (e.g. Delhi Office) *', titleCtrl, 300),
                      _dlgBox('Contract Ref', refCtrl, 150),
                      _dlgBox('Landlord / Vendor', vendorCtrl, 150),
                      SizedBox(
                        width: 150,
                        child: DropdownButtonFormField<String>(
                          initialValue: scope,
                          decoration: const InputDecoration(
                            labelText: 'Asset Type',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'PROPERTY', child: Text('Office / Property')),
                            DropdownMenuItem(value: 'EQUIPMENT', child: Text('Equipment')),
                            DropdownMenuItem(value: 'VEHICLE', child: Text('Vehicle')),
                            DropdownMenuItem(value: 'IT', child: Text('IT / Printers')),
                            DropdownMenuItem(value: 'LAND', child: Text('Land')),
                          ],
                          onChanged: (v) => setDlg(() => scope = v ?? 'PROPERTY'),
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
                          ],
                          onChanged: (v) => setDlg(() => currency = v ?? 'INR'),
                        ),
                      ),
                      if (_needsOriginalStart)
                        _dlgBox('Original Start Date (DD-MM-YYYY) *', origStartCtrl, 220),
                      _dlgBox('Months Left from Adoption Day *', remCtrl, 180),
                      _dlgBox('Current Rent per Period *', rentCtrl, 170),
                      SizedBox(
                        width: 150,
                        child: DropdownButtonFormField<String>(
                          initialValue: freq,
                          decoration: const InputDecoration(
                            labelText: 'Rent Paid',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'MONTHLY', child: Text('Monthly')),
                            DropdownMenuItem(value: 'QUARTERLY', child: Text('Quarterly')),
                            DropdownMenuItem(value: 'SEMI_ANNUAL', child: Text('Semi-Annual')),
                            DropdownMenuItem(value: 'ANNUAL', child: Text('Yearly')),
                          ],
                          onChanged: (v) => setDlg(() => freq = v ?? 'MONTHLY'),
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
                            DropdownMenuItem(value: 'END', child: Text('End (Arrears)')),
                            DropdownMenuItem(value: 'BEGINNING', child: Text('Start (Advance)')),
                          ],
                          onChanged: (v) => setDlg(() => timing = v ?? 'END'),
                        ),
                      ),
                      _dlgBox(
                        widget.approach == 'FULL_RETROSPECTIVE'
                            ? 'Original Borrowing Rate (%)'
                            : 'Borrowing Rate / IBR (%)',
                        ibrCtrl,
                        170,
                      ),
                      _dlgBox('Yearly Rent Hike (%)', escCtrl, 150),
                      _dlgBox('Likely Extension (Months)', extCtrl, 160),
                      _dlgBox('Security Deposit', depositCtrl, 150),
                      _dlgBox('End-of-Lease Restoration (ARO)', aroCtrl, 180),
                      if (widget.approach == 'MODIFIED_RETROSPECTIVE_C8B2') ...[
                        _dlgBox('Prepaid (+) / Accrued (-) Rent on Old BS', prepaidCtrl, 230),
                        _dlgBox('Old Lease Incentive Balance', incCtrl, 180),
                        _dlgBox('Onerous Lease Provision (C10(b))', onerousCtrl, 190),
                      ],
                    ],
                  ),
                  const SizedBox(height: 10),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isLowValue,
                    onChanged: (v) => setDlg(() => isLowValue = v == true),
                    title: const Text(
                      'Low-value asset (e.g. laptops, office printers ≤ ₹4L when new)',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: const Text(
                      'Eligible for Para 5 exemption — keeps small items off your Balance Sheet.',
                      style: TextStyle(fontSize: 11.5),
                    ),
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
                final extM = int.tryParse(extCtrl.text.trim()) ?? 0;
                final ibrVal = double.tryParse(ibrCtrl.text.trim());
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
                  'remainingTermMonths': int.tryParse(remCtrl.text.trim()) ?? 36,
                  'periodicPayment':
                      double.tryParse(rentCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'paymentFrequency': freq,
                  'paymentTiming': timing,
                  'ibr': ibrVal,
                  'originalIBR': ibrVal,
                  'escalationRate': double.tryParse(escCtrl.text.trim()) ?? 0.0,
                  'escalationFrequencyMonths': 12,
                  'prepaidAccrued':
                      double.tryParse(prepaidCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'leaseIncentives':
                      double.tryParse(incCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'onerousLeaseProvision':
                      double.tryParse(onerousCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'restorationCosts':
                      double.tryParse(aroCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'securityDeposit':
                      double.tryParse(depositCtrl.text.replaceAll(',', '').trim()) ?? 0.0,
                  'extensionMonths': extM,
                  'extensionReasonablyCertain': extM > 0,
                  'isLowValueAsset': isLowValue,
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
        _result = null;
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

  Widget _dlgBox(String label, TextEditingController ctrl, double width) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: ctrl,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  Future<void> _computeAdoption() async {
    if (_stagedLeases.isEmpty) {
      _toast('Add at least one lease (upload Excel, pull drafts, or try sample) first.', isError: true);
      return;
    }
    setState(() => _isComputing = true);
    try {
      final uri = Uri.parse('${LeaseApiService.baseUrl}/transition-bulk');
      final headers = await LeaseApiService.authHeaders();
      final res = await http.post(
        uri,
        headers: headers,
        body: jsonEncode({
          'approach': widget.approach,
          'transitionDate': normalizeToIsoDateOrEmpty(_adoptionDateCtrl.text.trim()).isNotEmpty
              ? normalizeToIsoDateOrEmpty(_adoptionDateCtrl.text.trim())
              : _adoptionDateCtrl.text.trim(),
          'defaultIBR': double.tryParse(_defaultIbrCtrl.text.trim()) ?? 9.25,
          'taxRate': double.tryParse(_taxRateCtrl.text.trim()) ?? 25.0,
          'applyShortTermExpedient': _applyShortTerm,
          'applyLowValueExemption': _applyLowValue,
          'excludeInitialDirectCosts': _excludeIdc,
          'leases': _stagedLeases,
        }),
      );
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode == 200) {
        final data = body['data'] as Map<String, dynamic>;
        setState(() {
          _result = data;
          _imported = false;
        });
        final sum = data['summary'] as Map<String, dynamic>;
        final fmt = _moneyFmt(ref.read(userProfileProvider).currency);
        ref.read(notificationsProvider.notifier).notify(
          title: 'First-Time Adoption Calculated',
          message:
              '${sum['recognisedCount']} lease(s) recognised (${sum['exemptShortTermCount']} short-term, ${sum['exemptLowValueCount']} low-value exempt). Opening Liability ${fmt.format(sum['totalOpeningLiability'])}.',
          category: NotificationCategory.reports,
          severity: NotificationSeverity.success,
          actionRoute: '/transitions?approach=$_approachKey',
          actionLabel: 'Review journals',
        );
        ref.read(auditServiceProvider).logEvent(
          action: 'Adoption Computed',
          module: 'Migration',
          details:
              'Computed ${widget.approach} for ${sum['totalLeases']} lease(s) as of ${_adoptionDateCtrl.text.trim()}. Opening Liab: ${sum['totalOpeningLiability']}, ROU: ${sum['totalOpeningRou']}, Net Equity Hit: ${sum['netEquityImpact']}.',
        );
      } else {
        throw Exception(body['error'] ?? body['message'] ?? 'Adoption calculation failed');
      }
    } catch (e) {
      _toast('Calculation error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isComputing = false);
    }
  }

  void _downloadAuditPackCsv() {
    if (_result == null) return;
    final sum = _result!['summary'] as Map<String, dynamic>;
    final c12 = _result!['c12Reconciliation'] as Map<String, dynamic>;
    final jes = (_result!['consolidatedJournalEntries'] as List?) ?? const [];
    final leases = (_result!['leases'] as List?) ?? const [];

    String q(Object? v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
    final buf = StringBuffer();
    buf.writeln('SECTION 1: STATUTORY PARA C12 OPERATING LEASE COMMITMENTS RECONCILIATION');
    buf.writeln('Line Item,Amount');
    buf.writeln('"Undiscounted operating lease commitments (prior standard)",${c12['undiscountedOperatingLeaseCommitments']}');
    buf.writeln('"Less: Short-term leases exempt under C10(c) (<=12 months)",-${c12['lessShortTermExemption']}');
    buf.writeln('"Less: Low-value asset leases exempt under Para 5",-${c12['lessLowValueExemption']}');
    buf.writeln('"Plus: Reasonably certain extension options added",${c12['plusExtensionOptionsReasonablyCertain']}');
    buf.writeln('"Net undiscounted commitments in scope",${c12['netUndiscountedCommitmentsInScope']}');
    buf.writeln('"Less: Discounting effect at weighted avg IBR (${c12['weightedAverageTransitionIBR']}%)",-${c12['lessDiscountingEffect']}');
    buf.writeln('"Opening Ind AS 116 / IFRS 16 Lease Liability",${c12['openingIndAs116LeaseLiability']}');
    buf.writeln('');
    buf.writeln('SECTION 2: CONSOLIDATED DAY-1 OPENING JOURNAL ENTRY');
    buf.writeln('Account,Debit,Credit,Narration');
    for (final raw in jes) {
      final j = raw as Map<String, dynamic>;
      buf.writeln('${q(j['account'])},${j['debit']},${j['credit']},${q(j['narration'])}');
    }
    buf.writeln('');
    buf.writeln('SECTION 3: PER-LEASE ADOPTION SCHEDULE SUMMARY');
    buf.writeln('Lease Title,Vendor,Asset Class,Status,Effective Months,IBR %,Undiscounted Commitments,Opening Liability,Opening ROU,Retained Earnings Adj,Deferred Tax Adj,Net Equity Impact,Notes');
    for (final raw in leases) {
      final l = raw as Map<String, dynamic>;
      buf.writeln(
        '${q(l['title'])},${q(l['vendor'])},${q(l['scope'])},${q(l['status'])},${l['effectiveRemainingMonths']},${l['appliedIBR']},${l['undiscountedCommitments']},${l['leaseLiability']},${l['rouAsset']},${l['retainedEarningsAdjustment']},${l['deferredTaxAdjustment']},${l['netRetainedEarningsImpact']},${q(l['exemptionNote'] ?? '')}',
      );
    }

    triggerBrowserDownload(
      Uint8List.fromList(utf8.encode(buf.toString())),
      'Fintools_Transition_Audit_Pack_${_approachKey}_${_adoptionDateCtrl.text.trim()}.csv',
      'text/csv',
    );
    ref.read(auditServiceProvider).logEvent(
      action: 'Adoption Pack Exported',
      module: 'Migration',
      details:
          'Downloaded Transition Audit Pack CSV (${sum['totalLeases']} leases, C12 Bridge & Opening Journals).',
    );
    _toast('Downloaded Complete Transition Audit Pack CSV!');
  }

  void _importRecognisedLeases() {
    if (_result == null) return;
    final rawLeases = (_result!['leases'] as List?) ?? const [];
    final adoptionDate = DateTime.tryParse(_adoptionDateCtrl.text.trim());

    final recognised = rawLeases
        .where((e) => (e as Map<String, dynamic>)['status'] == 'RECOGNISED')
        .map((raw) {
          final l = Map<String, dynamic>.from(raw as Map);
          final sched = ((l['prospectiveSchedule'] as List?) ?? const [])
              .map((r) => Map<String, dynamic>.from(r as Map))
              .toList();
          return LeaseContractModel(
            title: (l['title'] ?? 'Adopted Lease').toString(),
            contractReference: (l['contractReference'] ?? '').toString(),
            vendor: (l['vendor'] ?? '').toString().isEmpty ? null : l['vendor'].toString(),
            scope: (l['scope'] ?? 'PROPERTY').toString(),
            currency: (l['currency'] ?? 'INR').toString(),
            termMonths: (l['effectiveRemainingMonths'] as num?)?.toInt() ?? 36,
            monthlyPayment: (l['periodicPayment'] as num?)?.toDouble() ?? 0.0,
            paymentFrequency: (l['paymentFrequency'] ?? 'MONTHLY').toString(),
            paymentTiming: (l['paymentTiming'] ?? 'END').toString(),
            discountRate: (l['appliedIBR'] as num?)?.toDouble() ?? 9.25,
            escalationRate: (l['escalationRate'] as num?)?.toDouble() ?? 0.0,
            escalationFrequencyMonths:
                (l['escalationFrequencyMonths'] as num?)?.toInt() ?? 12,
            securityDeposit: (l['securityDeposit'] as num?)?.toDouble() ?? 0.0,
            restorationCosts: (l['restorationCosts'] as num?)?.toDouble() ?? 0.0,
            initialLiability: (l['leaseLiability'] as num?)?.toDouble() ?? 0.0,
            initialROU: (l['rouAsset'] as num?)?.toDouble() ?? 0.0,
            commencementDate: adoptionDate,
            status: 'ACTIVE',
            approvalStatus: 'PENDING_REVIEW',
            schedule: sched,
          );
        })
        .toList();

    if (recognised.isEmpty) {
      _toast('All leases in this batch were exempted under practical expedients — nothing to recognise on Balance Sheet.', isError: true);
      return;
    }

    ref.read(leaseContractsProvider.notifier).addContracts(recognised);
    setState(() => _imported = true);
    _toast('Imported ${recognised.length} recognised lease(s) into your Lease Portfolio!');
  }

  int get _activeStep {
    if (_imported) return 3;
    if (_result != null) return 2;
    if (_stagedLeases.isNotEmpty) return 1;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider);
    final fmt = _moneyFmt(profile.currency);
    final standard = profile.accountingStandard;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Guided 4-Step Visual Progress Bar
        _buildStepperHeader(_activeStep),
        const SizedBox(height: 18),

        // STEP 1: Adoption Date & Plain-English Practical Expedients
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
              Row(
                children: [
                  const Icon(Icons.tune_rounded, color: Color(0xFF4F46E5)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Step 1 · $standard Adoption Date & Practical Reliefs',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Pre-filled from your workspace settings (${profile.financialYearStart} FY • ${profile.currency}). Toggle the standard reliefs your auditors allow to reduce manual effort.',
                style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 16),
              ResponsiveGrid(
                desktopCols: 3,
                tabletCols: 2,
                mobileCols: 1,
                spacing: 14,
                runSpacing: 14,
                children: [
                  TextField(
                    controller: _adoptionDateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'First-Time Adoption Date (DD-MM-YYYY)',
                      helperText: 'First day of the financial year adopting standard',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  TextField(
                    controller: _defaultIbrCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Default Borrowing Rate / IBR (% p.a.)',
                      helperText: 'Used if a lease has no separate IBR (C10(a))',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  TextField(
                    controller: _taxRateCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Corporate Tax Rate (%)',
                      helperText: 'Computes Ind AS 12 Deferred Tax on transition',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  FilterChip(
                    selected: _applyShortTerm,
                    onSelected: (v) => setState(() {
                      _applyShortTerm = v;
                      _result = null;
                    }),
                    label: const Text(
                      'Skip leases ending ≤ 12 months (C10(c) relief)',
                    ),
                  ),
                  FilterChip(
                    selected: _applyLowValue,
                    onSelected: (v) => setState(() {
                      _applyLowValue = v;
                      _result = null;
                    }),
                    label: const Text(
                      'Skip low-value items like laptops/printers (Para 5)',
                    ),
                  ),
                  if (widget.approach == 'MODIFIED_RETROSPECTIVE_C8B2')
                    FilterChip(
                      selected: _excludeIdc,
                      onSelected: (v) => setState(() {
                        _excludeIdc = v;
                        _result = null;
                      }),
                      label: const Text(
                        'Exclude old legal/brokerage fees from ROU (C10(d))',
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        // STEP 2: Add Leases (Excel / Template / Sample / Drafts / Quick Add)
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
                  Icon(Icons.playlist_add_rounded, color: Color(0xFF4F46E5)),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Step 2 · Load Your Existing Operating Leases',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Upload all your active rental agreements in one Excel/CSV file, pull existing leases from your workspace, or click "Try 4-Lease Sample" to see the full calculation in seconds.',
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
                    label: Text(_isUploading ? 'Parsing...' : 'Upload Excel / CSV'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _isDownloadingTemplate ? null : _downloadTemplate,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: Text(
                      _isDownloadingTemplate
                          ? 'Preparing...'
                          : 'Download Excel Template',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _loadSamplePortfolio,
                    icon: const Icon(Icons.auto_awesome, size: 17),
                    label: const Text('Try 4-Lease Sample Adoption'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _pullFromPortfolioDrafts,
                    icon: const Icon(Icons.sync_alt, size: 17),
                    label: const Text('Pull from Lease Portfolio'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _openAddEditLeaseDialog(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Lease'),
                  ),
                ],
              ),
              if (_stagedLeases.isNotEmpty) ...[
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Leases Ready for Adoption (${_stagedLeases.length})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _stagedLeases = [];
                        _result = null;
                        _imported = false;
                      }),
                      child: const Text('Clear all'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                    columnSpacing: 18,
                    columns: [
                      const DataColumn(label: Text('Lease')),
                      if (_needsOriginalStart)
                        const DataColumn(label: Text('Orig. Start')),
                      const DataColumn(label: Text('Rem. Term')),
                      const DataColumn(label: Text('Rent / Freq')),
                      const DataColumn(label: Text('IBR %')),
                      const DataColumn(label: Text('Flags / Reliefs')),
                      const DataColumn(label: Text('Actions')),
                    ],
                    rows: List.generate(_stagedLeases.length, (i) {
                      final l = _stagedLeases[i];
                      final rem = (l['remainingTermMonths'] as num?)?.toInt() ?? 0;
                      final ext = (l['extensionMonths'] as num?)?.toInt() ?? 0;
                      final isLow = l['isLowValueAsset'] == true;
                      return DataRow(
                        cells: [
                          DataCell(
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  (l['title'] ?? '').toString(),
                                  style: const TextStyle(fontWeight: FontWeight.w600),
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
                          if (_needsOriginalStart)
                            DataCell(Text(formatDateStrDdMmYyyy(l['originalStartDate'] ?? '—'))),
                          DataCell(Text('${rem}m${ext > 0 ? ' +${ext}m ext' : ''}')),
                          DataCell(
                            Text(
                              '${fmt.format((l['periodicPayment'] as num?) ?? 0)} / ${l['paymentFrequency'] ?? 'MONTHLY'}',
                            ),
                          ),
                          DataCell(
                            Text(
                              '${l['ibr'] ?? _defaultIbrCtrl.text}%',
                            ),
                          ),
                          DataCell(
                            Wrap(
                              spacing: 6,
                              children: [
                                if (_applyShortTerm && (rem + ext) <= 12)
                                  _pill('Short-Term Exempt', const Color(0xFFFEF3C7), const Color(0xFF92400E)),
                                if (_applyLowValue && isLow)
                                  _pill('Low-Value Exempt', const Color(0xFFE0F2FE), const Color(0xFF0369A1)),
                                if (((l['escalationRate'] as num?) ?? 0) > 0)
                                  _pill('+${l['escalationRate']}% Esc', const Color(0xFFF1F5F9), const Color(0xFF334155)),
                              ],
                            ),
                          ),
                          DataCell(
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Edit lease',
                                  icon: const Icon(Icons.edit_outlined, size: 17),
                                  onPressed: () => _openAddEditLeaseDialog(editIndex: i),
                                ),
                                IconButton(
                                  tooltip: 'Delete lease',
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
                                    _result = null;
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
                const SizedBox(height: 18),
                ElevatedButton.icon(
                  onPressed: _isComputing ? null : _computeAdoption,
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
                        ? 'Computing Adoption & C12 Disclosure...'
                        : 'Compute Transition Impact (${_stagedLeases.length} lease${_stagedLeases.length == 1 ? '' : 's'})',
                  ),
                ),
              ],
            ],
          ),
        ),

        // STEP 3 & 4: Results, Statutory C12 Bridge, Journals & Go-Live Integration
        if (_result != null) ...[
          const SizedBox(height: 20),
          _buildResultsSection(fmt, standard),
        ],
      ],
    );
  }

  Widget _buildStepperHeader(int activeStep) {
    const labels = [
      '1. Setup & Reliefs',
      '2. Load Leases',
      '3. Review Impact & C12',
      '4. Go Live',
    ];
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
          final done = i < activeStep;
          final current = i == activeStep;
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

  Widget _buildResultsSection(NumberFormat fmt, String standard) {
    final sum = _result!['summary'] as Map<String, dynamic>;
    final c12 = _result!['c12Reconciliation'] as Map<String, dynamic>;
    final jes = (_result!['consolidatedJournalEntries'] as List?) ?? const [];
    final leases = (_result!['leases'] as List?) ?? const [];
    final netEq = (sum['netEquityImpact'] as num?)?.toDouble() ?? 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Plain-English Impact Summary
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFFEEF2FF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFC7D2FE)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.insights_rounded, color: Color(0xFF4F46E5), size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Plain-English Balance Sheet Impact on ${_adoptionDateCtrl.text.trim()}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: Color(0xFF1E1B4B),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Out of ${sum['totalLeases']} leases reviewed, ${sum['recognisedCount']} will move onto your Balance Sheet (${sum['exemptShortTermCount']} short-term & ${sum['exemptLowValueCount']} low-value leases stay off-balance-sheet as normal rent expense). '
                      '${netEq.abs() < 0.01 ? 'Opening Retained Earnings impact is ₹0.00 — clean first-time adoption!' : 'Net Opening Retained Earnings impact after Ind AS 12 Deferred Tax is ${fmt.format(netEq)}.'}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF312E81),
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 4 KPI Cards
        ResponsiveGrid(
          desktopCols: 4,
          tabletCols: 2,
          mobileCols: 1,
          spacing: 14,
          runSpacing: 14,
          children: [
            _kpi(
              'Opening Lease Liability',
              fmt.format(sum['totalOpeningLiability']),
              'Weighted avg IBR ${sum['weightedAverageIBR']}%',
              const Color(0xFF4F46E5),
            ),
            _kpi(
              'Opening ROU Asset',
              fmt.format(sum['totalOpeningRou']),
              '${sum['recognisedCount']} recognised leases',
              const Color(0xFF059669),
            ),
            _kpi(
              'Net Retained Earnings Hit',
              fmt.format(netEq),
              'Deferred Tax Adj: ${fmt.format(sum['totalDeferredTaxAdjustment'])}',
              netEq.abs() < 0.01 ? const Color(0xFF059669) : const Color(0xFFD97706),
            ),
            _kpi(
              'Exempted (Off-BS)',
              '${(sum['exemptShortTermCount'] as num) + (sum['exemptLowValueCount'] as num)} leases',
              '${sum['exemptShortTermCount']} Short-Term • ${sum['exemptLowValueCount']} Low-Value',
              const Color(0xFF0369A1),
            ),
          ],
        ),
        const SizedBox(height: 20),

        // Mandatory Statutory Para C12 Bridge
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
              Row(
                children: [
                  const Icon(Icons.fact_check_outlined, color: Color(0xFF4F46E5)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Mandatory Note to Accounts · $standard Para C12 Commitments Bridge',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Auditors require this exact reconciliation between prior-year undiscounted operating lease commitments (AS 19 / IAS 17) and your Opening Lease Liability.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 12),
              _bridgeLine(
                'Operating lease commitments disclosed under prior standard (undiscounted)',
                fmt.format(c12['undiscountedOperatingLeaseCommitments']),
              ),
              _bridgeLine(
                'Less: Short-term leases exempt under practical expedient C10(c) (≤ 12 months)',
                '- ${fmt.format(c12['lessShortTermExemption'])}',
                isMuted: (c12['lessShortTermExemption'] as num) == 0,
              ),
              _bridgeLine(
                'Less: Low-value asset leases exempt under Para 5',
                '- ${fmt.format(c12['lessLowValueExemption'])}',
                isMuted: (c12['lessLowValueExemption'] as num) == 0,
              ),
              _bridgeLine(
                'Plus: Reasonably certain renewal / extension options added',
                '+ ${fmt.format(c12['plusExtensionOptionsReasonablyCertain'])}',
                isMuted: (c12['plusExtensionOptionsReasonablyCertain'] as num) == 0,
              ),
              _bridgeLine(
                'Less: Effect of discounting at weighted-average IBR (${c12['weightedAverageTransitionIBR']}%)',
                '- ${fmt.format(c12['lessDiscountingEffect'])}',
              ),
              _bridgeLine(
                'Opening $standard Lease Liability recognised on ${_adoptionDateCtrl.text.trim()}',
                fmt.format(c12['openingIndAs116LeaseLiability']),
                isTotal: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Consolidated Day-1 Journal Entry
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
              const Text(
                'Consolidated Day-1 Opening Journal Entry',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 10),
              ...jes.map((raw) {
                final j = raw as Map<String, dynamic>;
                final dr = (j['debit'] as num?)?.toDouble() ?? 0;
                final cr = (j['credit'] as num?)?.toDouble() ?? 0;
                return Container(
                  padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Color(0xFFF1F5F9))),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              j['account'].toString(),
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                            ),
                            if ((j['narration'] ?? '').toString().isNotEmpty)
                              Text(
                                j['narration'].toString(),
                                style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 135,
                        child: Text(
                          dr > 0 ? 'Dr ${fmt.format(dr)}' : '—',
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF059669),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 135,
                        child: Text(
                          cr > 0 ? 'Cr ${fmt.format(cr)}' : '—',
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
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Per-Lease Breakdown + Go-Live Bar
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
              const Text(
                'Per-Lease Adoption Breakdown',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                  columnSpacing: 18,
                  columns: const [
                    DataColumn(label: Text('Lease')),
                    DataColumn(label: Text('Treatment')),
                    DataColumn(label: Text('Term')),
                    DataColumn(label: Text('Opening Liability')),
                    DataColumn(label: Text('Opening ROU')),
                    DataColumn(label: Text('Net RE Impact')),
                  ],
                  rows: leases.map((raw) {
                    final l = raw as Map<String, dynamic>;
                    final status = l['status'].toString();
                    final pill = status == 'RECOGNISED'
                        ? _pill('Recognised on BS', const Color(0xFFD1FAE5), const Color(0xFF065F46))
                        : status == 'EXEMPT_SHORT_TERM'
                        ? _pill('Exempt (C10(c) ≤12m)', const Color(0xFFFEF3C7), const Color(0xFF92400E))
                        : _pill('Exempt (Low-Value)', const Color(0xFFE0F2FE), const Color(0xFF0369A1));
                    return DataRow(
                      cells: [
                        DataCell(
                          Text(
                            l['title'].toString(),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        DataCell(pill),
                        DataCell(Text('${l['effectiveRemainingMonths']}m')),
                        DataCell(Text(fmt.format(l['leaseLiability']))),
                        DataCell(Text(fmt.format(l['rouAsset']))),
                        DataCell(Text(fmt.format(l['netRetainedEarningsImpact']))),
                      ],
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  ElevatedButton.icon(
                    onPressed: _imported ? null : _importRecognisedLeases,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 14,
                      ),
                    ),
                    icon: Icon(_imported ? Icons.check_circle : Icons.rocket_launch_outlined),
                    label: Text(
                      _imported
                          ? 'Imported ${sum['recognisedCount']} Recognised Lease(s) ✓'
                          : 'Go Live: Import ${sum['recognisedCount']} Recognised Lease(s) to Portfolio',
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _downloadAuditPackCsv,
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: const Text('Download Audit Pack CSV (Journals + C12 Bridge)'),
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
        ),
      ],
    );
  }

  Widget _bridgeLine(String label, String value, {bool isTotal = false, bool isMuted = false}) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: isTotal ? 11 : 7, horizontal: 10),
      decoration: BoxDecoration(
        color: isTotal ? const Color(0xFFEEF2FF) : Colors.transparent,
        border: Border(
          top: isTotal
              ? const BorderSide(color: Color(0xFF4F46E5), width: 1.5)
              : BorderSide.none,
          bottom: const BorderSide(color: Color(0xFFF1F5F9)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: isTotal ? FontWeight.w700 : FontWeight.w500,
                fontSize: isTotal ? 13.5 : 13,
                color: isMuted
                    ? const Color(0xFF94A3B8)
                    : isTotal
                    ? const Color(0xFF1E1B4B)
                    : const Color(0xFF334155),
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: isTotal ? FontWeight.w800 : FontWeight.w600,
              fontSize: isTotal ? 14 : 13,
              color: isMuted
                  ? const Color(0xFF94A3B8)
                  : isTotal
                  ? const Color(0xFF4F46E5)
                  : const Color(0xFF0F172A),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpi(String title, String value, String sub, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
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
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}
