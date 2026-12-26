import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../../../main.dart';
import '../../../core/config/api_config.dart';
import '../../../core/storage/web_storage.dart';
import '../../../core/utils/formatters.dart';

class LeaseFormData {
  final String title;
  final String contractReference;
  final String? vendor;
  final String scope;
  final int leaseTermMonths;
  final double monthlyPayment;
  final double initialDiscountRate;
  final DateTime? commencementDate;
  final DateTime? endDate;
  final DateTime? possessionDate;
  final List<Map<String, dynamic>>? rentSlabs;
  final int advanceAdjustedPeriods;
  final bool proRataBrokenPeriods;
  final double initialDirectCosts;
  final double prepaidLeasePayments;
  final double leaseIncentives;
  final double restorationCosts;
  final double? restorationDiscountRate;
  final double securityDeposit;
  final double? securityDepositRate;
  final String paymentFrequency;
  final String paymentTiming;
  final int? paymentDayOfMonth;
  final String ibrType;
  final int rentFreePeriods;
  final double escalationRate;
  final int escalationFrequencyMonths;
  final double nonLeaseComponent;
  final bool combineNonLeaseComponents;
  final double nonRecoverableGstRate;
  final double recoverableGstRate;
  final double tdsRate194I;
  final int extensionMonths;
  final bool extensionReasonablyCertain;
  final double purchaseOptionPrice;
  final bool purchaseOptionReasonablyCertain;
  final bool ownershipTransfers;
  final int? underlyingAssetUsefulLifeMonths;
  final double residualValueGuarantee;
  final bool applyShortTermExemption;
  final bool applyLowValueExemption;
  final bool includeJournals;
  final bool includeCalendarAccruals;

  LeaseFormData({
    required this.title,
    this.contractReference = '',
    this.vendor,
    this.scope = 'PROPERTY',
    required this.leaseTermMonths,
    required this.monthlyPayment,
    required this.initialDiscountRate,
    this.commencementDate,
    this.endDate,
    this.possessionDate,
    this.rentSlabs,
    this.advanceAdjustedPeriods = 0,
    this.proRataBrokenPeriods = true,
    this.initialDirectCosts = 0,
    this.prepaidLeasePayments = 0,
    this.leaseIncentives = 0,
    this.restorationCosts = 0,
    this.restorationDiscountRate,
    this.securityDeposit = 0,
    this.securityDepositRate,
    this.paymentFrequency = 'MONTHLY',
    this.paymentTiming = 'END',
    this.paymentDayOfMonth,
    this.ibrType = 'ANNUALISED',
    this.rentFreePeriods = 0,
    this.escalationRate = 0,
    this.escalationFrequencyMonths = 12,
    this.nonLeaseComponent = 0,
    this.combineNonLeaseComponents = false,
    this.nonRecoverableGstRate = 0,
    this.recoverableGstRate = 0,
    this.tdsRate194I = 0,
    this.extensionMonths = 0,
    this.extensionReasonablyCertain = false,
    this.purchaseOptionPrice = 0,
    this.purchaseOptionReasonablyCertain = false,
    this.ownershipTransfers = false,
    this.underlyingAssetUsefulLifeMonths,
    this.residualValueGuarantee = 0,
    this.applyShortTermExemption = false,
    this.applyLowValueExemption = false,
    this.includeJournals = true,
    this.includeCalendarAccruals = false,
  });

  Map<String, dynamic> toPayload() => {
    'title': title,
    'contractReference': contractReference,
    if (vendor != null && vendor!.isNotEmpty) 'vendor': vendor,
    'scope': scope,
    'initialDiscountRate': initialDiscountRate,
    'leaseTermMonths': leaseTermMonths,
    'monthlyPayment': monthlyPayment,
    if (commencementDate != null)
      'commencementDate': toIsoDateString(commencementDate!),
    if (endDate != null)
      'endDate': toIsoDateString(endDate!),
    if (possessionDate != null)
      'possessionDate': toIsoDateString(possessionDate!),
    if (rentSlabs != null && rentSlabs!.isNotEmpty)
      'rentSlabs': rentSlabs,
    if (advanceAdjustedPeriods > 0)
      'advanceAdjustedPeriods': advanceAdjustedPeriods,
    'proRataBrokenPeriods': proRataBrokenPeriods,
    'initialDirectCosts': initialDirectCosts,
    'prepaidLeasePayments': prepaidLeasePayments,
    'leaseIncentives': leaseIncentives,
    'restorationCosts': restorationCosts,
    if (restorationDiscountRate != null)
      'restorationDiscountRate': restorationDiscountRate,
    'securityDeposit': securityDeposit,
    if (securityDepositRate != null) 'securityDepositRate': securityDepositRate,
    'paymentFrequency': paymentFrequency,
    'paymentTiming': paymentTiming,
    if (paymentDayOfMonth != null) 'paymentDayOfMonth': paymentDayOfMonth,
    'ibrType': ibrType,
    'rentFreePeriods': rentFreePeriods,
    'escalationRate': escalationRate,
    'escalationFrequencyMonths': escalationFrequencyMonths,
    'nonLeaseComponent': nonLeaseComponent,
    'combineNonLeaseComponents': combineNonLeaseComponents,
    'nonRecoverableGstRate': nonRecoverableGstRate,
    'recoverableGstRate': recoverableGstRate,
    'tdsRate194I': tdsRate194I,
    'extensionMonths': extensionMonths,
    'extensionReasonablyCertain': extensionReasonablyCertain,
    'purchaseOptionPrice': purchaseOptionPrice,
    'purchaseOptionReasonablyCertain': purchaseOptionReasonablyCertain,
    'ownershipTransfers': ownershipTransfers,
    if (underlyingAssetUsefulLifeMonths != null)
      'underlyingAssetUsefulLifeMonths': underlyingAssetUsefulLifeMonths,
    'residualValueGuarantee': residualValueGuarantee,
    'applyShortTermExemption': applyShortTermExemption,
    'applyLowValueExemption': applyLowValueExemption,
    'includeJournals': includeJournals,
    'includeCalendarAccruals': includeCalendarAccruals,
  };
}

class LeaseApiService {
  static String get apiRoot => '$apiBaseUrl/api';

  static String get baseUrl => '$apiRoot/leases';

  /// Builds JSON headers and attaches Firebase ID token when signed in.
  static Future<Map<String, String>> authHeaders() async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (!isFirebaseConfigured) return headers;
    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    } catch (_) {
      // Dev fallback when Firebase is not initialized
    }
    return headers;
  }

  /// Single lease calculation (Ind AS 116 / IFRS 16 + Ind AS 109 + Ind AS 37 + GL Journals)
  static Future<Map<String, dynamic>> calculateLease(LeaseFormData data) async {
    final uri = Uri.parse('$baseUrl/calculate');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode(data.toPayload()),
    );
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return body['data'] as Map<String, dynamic>;
    }
    throw Exception('Engine error: ${response.body}');
  }

  /// Best-effort backend DB persistence (PostgreSQL via Prisma when online)
  static Future<bool> persistLeaseToBackend(LeaseFormData data) async {
    try {
      final uri = Uri.parse(baseUrl);
      final response = await http.post(
        uri,
        headers: await authHeaders(),
        body: jsonEncode(data.toPayload()),
      );
      return response.statusCode == 201 || response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Best-effort ICFR Maker-Checker approval on backend DB
  static Future<bool> approveLeaseInBackend(String leaseId) async {
    try {
      final uri = Uri.parse('$baseUrl/$leaseId/approve');
      final response = await http.post(uri, headers: await authHeaders());
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// ICFR Period Close Lock
  static Future<Map<String, dynamic>> createPeriodLock({
    required String lockedUntil,
    String? reason,
  }) async {
    final uri = Uri.parse('$apiRoot/period-locks');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode({
        'lockedUntil': lockedUntil,
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      }),
    );
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        decoded['message'] ?? decoded['error'] ?? 'HTTP ${response.statusCode}',
      );
    }
    return decoded;
  }

  /// Fetch active ICFR Period Close Locks from backend
  static Future<Map<String, dynamic>> fetchPeriodLocks() async {
    final uri = Uri.parse('$apiRoot/period-locks');
    final response = await http.get(uri, headers: await authHeaders());
    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw Exception('Could not fetch period locks: ${response.body}');
  }

  /// Batched bulk persistence (`POST /api/leases/bulk-create`) to avoid rate-limit storms
  static Future<Map<String, dynamic>> bulkCreateLeases(
    List<Map<String, dynamic>> leases,
  ) async {
    final uri = Uri.parse('$baseUrl/bulk-create');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode({'leases': leases}),
    );
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode == 201 || response.statusCode == 200) {
      return decoded;
    }
    throw Exception(
      decoded['message'] ?? decoded['error'] ?? 'Bulk create failed (${response.statusCode})',
    );
  }

  /// Lazy-load active schedule for a single lease (enterprise scalability)
  static Future<List<Map<String, dynamic>>> fetchLeaseSchedule(String id) async {
    final uri = Uri.parse('$baseUrl/$id/schedule');
    final response = await http.get(uri, headers: await authHeaders());
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return ((body['schedule'] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    }
    throw Exception('Could not load schedule: ${response.body}');
  }

  /// Bulk upload: sends parsed lease rows to backend for batch calculation
  static Future<List<Map<String, dynamic>>> bulkCalculate(
    List<Map<String, dynamic>> leases,
  ) async {
    final uri = Uri.parse('$baseUrl/bulk-calculate');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode({'leases': leases}),
    );
    if (response.statusCode == 200) {
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      return (body['results'] as List).cast<Map<String, dynamic>>();
    }
    throw Exception('Bulk calculation error: ${response.body}');
  }

  /// Download Excel workbook with live Ind AS 116 formulas, period disclosures & highlighted amendments/terminations
  static Future<void> downloadExcel(
    LeaseFormData data, {
    List<Map<String, dynamic>>? schedule,
    double? initialLiability,
    double? initialROU,
    String? status,
    bool? isExempt,
    String? exemptionType,
    DateTime? terminationDate,
    String? terminationReason,
    double? terminationGainLoss,
    String? periodStartDate,
    String? reportingDate,
    double? taxRate,
    List<Map<String, dynamic>>? modificationHistory,
  }) async {
    final uri = Uri.parse('$baseUrl/export');
    final payload = {
      ...data.toPayload(),
      if (schedule != null) 'schedule': schedule,
      if (initialLiability != null) 'initialLiability': initialLiability,
      if (initialROU != null) 'initialROU': initialROU,
      if (status != null) 'status': status,
      if (isExempt != null) 'isExempt': isExempt,
      if (exemptionType != null && exemptionType.isNotEmpty)
        'exemptionType': exemptionType,
      if (terminationDate != null)
        'terminationDate': toIsoDateString(terminationDate),
      if (terminationReason != null && terminationReason.isNotEmpty)
        'terminationReason': terminationReason,
      if (terminationGainLoss != null)
        'terminationGainLoss': terminationGainLoss,
      if (periodStartDate != null && periodStartDate.isNotEmpty)
        'periodStartDate': periodStartDate,
      if (reportingDate != null && reportingDate.isNotEmpty)
        'reportingDate': reportingDate,
      if (taxRate != null) 'taxRate': taxRate,
      if (modificationHistory != null && modificationHistory.isNotEmpty)
        'modificationHistory': modificationHistory,
    };
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode(payload),
    );
    if (response.statusCode == 200) {
      _triggerBrowserDownload(
        response.bodyBytes,
        '${data.title.replaceAll(' ', '_')}_Schedule.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    } else {
      throw Exception('Export error: ${response.body}');
    }
  }

  /// Export GL Journal Vouchers (Day-1 + Periodic) as ERP/Tally/Zoho-ready CSV
  static void downloadJournalsCsv(
    String contractTitle,
    Map<String, dynamic> journals,
  ) {
    final buffer = StringBuffer();
    buffer.writeln(
      'VoucherType,Date,Period,Contract,Account,Debit,Credit,Narration',
    );

    void writeVoucher(Map<String, dynamic> v) {
      final vType = v['voucherType'] ?? '';
      final rawDate = v['date']?.toString() ?? '';
      final date = rawDate.isNotEmpty ? formatDateStrDdMmYyyy(rawDate) : '';
      final period = v['period']?.toString() ?? '0';
      final lines = (v['lines'] as List?) ?? [];
      for (final raw in lines) {
        final l = raw as Map<String, dynamic>;
        final acct = '"${(l['account'] ?? '').toString().replaceAll('"', '""')}"';
        final narr = '"${(l['narration'] ?? '').toString().replaceAll('"', '""')}"';
        final titleSafe = '"${contractTitle.replaceAll('"', '""')}"';
        buffer.writeln(
          '$vType,$date,$period,$titleSafe,$acct,${l['debit'] ?? 0},${l['credit'] ?? 0},$narr',
        );
      }
    }

    if (journals['initialRecognition'] is Map<String, dynamic>) {
      writeVoucher(journals['initialRecognition'] as Map<String, dynamic>);
    }
    if (journals['periodic'] is List) {
      for (final v in (journals['periodic'] as List)) {
        if (v is Map<String, dynamic>) writeVoucher(v);
      }
    }

    _triggerBrowserDownload(
      Uint8List.fromList(utf8.encode(buffer.toString())),
      '${contractTitle.replaceAll(' ', '_')}_GL_Journals.csv',
      'text/csv',
    );
  }

  /// Download the 2-Sheet Smart Excel Template (Leases + Rent_Slabs + Instructions) for 200+ leases
  static Future<void> downloadBulkExcelTemplate() async {
    final uri = Uri.parse('$baseUrl/bulk-template');
    final response = await http.get(uri, headers: await authHeaders());
    if (response.statusCode == 200) {
      _triggerBrowserDownload(
        response.bodyBytes,
        'Fintools_200Plus_Lease_Template.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    } else {
      throw Exception('Template download failed: ${response.body}');
    }
  }

  /// Parse a 2-sheet Excel workbook (.xlsx/.xls) or CSV into validated leases with linked rent slabs
  static Future<Map<String, dynamic>> parseBulkWorkbook({
    required String fileName,
    String? fileBase64,
    String? csvText,
  }) async {
    final uri = Uri.parse('$baseUrl/bulk-parse');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode({
        'fileName': fileName,
        if (fileBase64 != null) 'fileBase64': fileBase64,
        if (csvText != null) 'csvText': csvText,
      }),
    );
    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw Exception('Parse error: ${response.body}');
  }

  /// Download a sample CSV template for bulk upload (legacy fallback)
  static void downloadTemplate() {
    const csv =
        'title,scope,vendor,commencementDate,paymentFrequency,paymentTiming,ibrType,leaseTermMonths,monthlyPayment,initialDiscountRate,escalationRate,rentFreePeriods,initialDirectCosts,leaseIncentives,restorationCosts,securityDeposit,modificationEffectivePeriod,revisedMonthlyPayment,revisedDiscountRate,scopeDecreasePercentage,impairmentAmount\n'
        'Corporate HQ Office,PROPERTY,ABC Realty,2024-04-01,MONTHLY,END,ANNUALISED,60,125000,9.0,5,2,10000,0,50000,250000,,,,,\n'
        'Warehouse Mumbai,PROPERTY,XYZ Pvt Ltd,2024-04-01,QUARTERLY,END,ANNUALISED,36,255000,9.5,0,0,0,0,0,100000,5,270000,9.2,0,0\n'
        'Fleet Car 01,VEHICLE,Maruti Leasing,2024-06-01,MONTHLY,BEGINNING,ANNUALISED,48,45000,8.5,0,0,0,0,0,0,,,,,\n';

    _triggerBrowserDownload(
      Uint8List.fromList(utf8.encode(csv)),
      'Fintools_Lease_Template.csv',
      'text/csv',
    );
  }

  /// Modify an existing lease schedule (Ind AS 116.39–46A & Ind AS 36)
  static Future<Map<String, dynamic>> modifyLease({
    required int effectivePeriod,
    required List<Map<String, dynamic>> currentSchedule,
    required List<double> newRemainingCashFlows,
    required double revisedDiscountRate,
    double? originalDiscountRate,
    String modificationType = 'MODIFICATION_REVISED_IBR',
    String paymentFrequency = 'MONTHLY',
    String paymentTiming = 'END',
    int? paymentDayOfMonth,
    String ibrType = 'ANNUALISED',
    double decreaseInScopePercentage = 0,
    double impairmentAmount = 0,
  }) async {
    final uri = Uri.parse('$baseUrl/modify');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode({
        'effectivePeriod': effectivePeriod,
        'currentSchedule': currentSchedule,
        'newRemainingCashFlows': newRemainingCashFlows,
        'revisedDiscountRate': revisedDiscountRate,
        if (originalDiscountRate != null)
          'originalDiscountRate': originalDiscountRate,
        'modificationType': modificationType,
        'paymentFrequency': paymentFrequency,
        'paymentTiming': paymentTiming,
        if (paymentDayOfMonth != null) 'paymentDayOfMonth': paymentDayOfMonth,
        'ibrType': ibrType,
        'scopeDecreasePercentage': decreaseInScopePercentage,
        'impairmentAmount': impairmentAmount,
      }),
    );
    if (response.statusCode == 200) {
      return jsonDecode(response.body) as Map<String, dynamic>;
    }
    throw Exception('Modification error: ${response.body}');
  }

  /// Download Master Lead Sheet Portfolio Excel
  static Future<void> exportPortfolio(
    String reportingDate,
    List<Map<String, dynamic>> leases, {
    String? periodStartDate,
    double? taxRate,
    String? companyName,
    String? cinNumber,
  }) async {
    final uri = Uri.parse('$baseUrl/portfolio-export');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode({
        'reportingDate': reportingDate,
        if (periodStartDate != null && periodStartDate.isNotEmpty)
          'periodStartDate': periodStartDate,
        if (taxRate != null) 'taxRate': taxRate,
        if (companyName != null && companyName.isNotEmpty)
          'companyName': companyName,
        if (cinNumber != null && cinNumber.isNotEmpty) 'cinNumber': cinNumber,
        'leases': leases,
      }),
    );
    if (response.statusCode == 200) {
      _triggerBrowserDownload(
        response.bodyBytes,
        'Portfolio_Lead_Sheet_$reportingDate.xlsx',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    } else {
      throw Exception('Portfolio export error: ${response.body}');
    }
  }

  /// Ind AS 21 Multi-Currency FX Translation
  static Future<Map<String, dynamic>> translateFx({
    required List<Map<String, dynamic>> schedule,
    required double commencementFxRate,
    required List<Map<String, dynamic>> fxRates,
  }) async {
    final uri = Uri.parse('$baseUrl/fx-translate');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode({
        'schedule': schedule,
        'commencementFxRate': commencementFxRate,
        'fxRates': fxRates,
      }),
    );
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as Map<String, dynamic>)['data']
          as Map<String, dynamic>;
    }
    throw Exception('FX translation error: ${response.body}');
  }

  /// Phase 3: Sublease Accounting (Ind AS 116.B58)
  static Future<Map<String, dynamic>> computeSublease(
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('$baseUrl/sublease');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode(payload),
    );
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as Map<String, dynamic>)['data']
          as Map<String, dynamic>;
    }
    throw Exception('Sublease error: ${response.body}');
  }

  /// Phase 3: Sale & Leaseback + 2024 Amendment (Ind AS 116.98–102A)
  static Future<Map<String, dynamic>> computeSaleLeaseback(
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('$baseUrl/sale-leaseback');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode(payload),
    );
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as Map<String, dynamic>)['data']
          as Map<String, dynamic>;
    }
    throw Exception('Sale & Leaseback error: ${response.body}');
  }

  /// Phase 3: Lessor Accounting (Ind AS 116.61–97)
  static Future<Map<String, dynamic>> computeLessor(
    Map<String, dynamic> payload,
  ) async {
    final uri = Uri.parse('$baseUrl/lessor');
    final response = await http.post(
      uri,
      headers: await authHeaders(),
      body: jsonEncode(payload),
    );
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as Map<String, dynamic>)['data']
          as Map<String, dynamic>;
    }
    throw Exception('Lessor error: ${response.body}');
  }

  static void _triggerBrowserDownload(
    Uint8List bytes,
    String filename,
    String mimeType,
  ) {
    triggerBrowserDownload(bytes, filename, mimeType);
  }
}
