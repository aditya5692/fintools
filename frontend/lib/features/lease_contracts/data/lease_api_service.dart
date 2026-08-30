import 'dart:convert';
import 'package:http/http.dart' as http;
import 'dart:typed_data';
// ignore: avoid_web_libraries_in_flutter
import 'dart:html' as html;

import 'package:flutter/foundation.dart';

class LeaseFormData {
  final String title;
  final int leaseTermMonths;
  final double monthlyPayment;
  final double initialDiscountRate;
  final DateTime? commencementDate;
  final double initialDirectCosts;
  final double leaseIncentives;
  final double restorationCosts;
  final double securityDeposit;
  final String paymentFrequency;
  final String paymentTiming;
  final String ibrType;

  LeaseFormData({
    required this.title,
    required this.leaseTermMonths,
    required this.monthlyPayment,
    required this.initialDiscountRate,
    this.commencementDate,
    this.initialDirectCosts = 0,
    this.leaseIncentives = 0,
    this.restorationCosts = 0,
    this.securityDeposit = 0,
    this.paymentFrequency = 'MONTHLY',
    this.paymentTiming = 'END',
    this.ibrType = 'ANNUALISED',
  });
}

class LeaseApiService {
  static String get _baseUrl {
    if (kReleaseMode && kIsWeb) {
      return '${Uri.base.origin}/api/leases';
    }
    return 'http://127.0.0.1:3000/api/leases';
  }

  /// Single lease calculation
  static Future<Map<String, dynamic>> calculateLease(LeaseFormData data) async {
    final uri = Uri.parse('$_baseUrl/calculate');

    try {
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'title': data.title,
          'initialDiscountRate': data.initialDiscountRate,
          'leaseTermMonths': data.leaseTermMonths,
          'monthlyPayment': data.monthlyPayment,
          'commencementDate': data.commencementDate?.toIso8601String(),
          'initialDirectCosts': data.initialDirectCosts,
          'leaseIncentives': data.leaseIncentives,
          'restorationCosts': data.restorationCosts,
          'securityDeposit': data.securityDeposit,
          'paymentFrequency': data.paymentFrequency,
          'paymentTiming': data.paymentTiming,
          'ibrType': data.ibrType,
        }),
      );

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return body['data'] as Map<String, dynamic>;
      } else {
        throw Exception('Engine error: ${response.body}');
      }
    } catch (e) {
      throw Exception('Network error: $e');
    }
  }

  /// Bulk upload: sends parsed lease rows to backend for batch calculation
  static Future<List<Map<String, dynamic>>> bulkCalculate(
    List<Map<String, dynamic>> leases,
  ) async {
    final uri = Uri.parse('$_baseUrl/bulk-calculate');

    try {
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'leases': leases}),
      );

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        return (body['results'] as List).cast<Map<String, dynamic>>();
      } else {
        throw Exception('Bulk calculation error: ${response.body}');
      }
    } catch (e) {
      throw Exception('Network error during bulk upload: $e');
    }
  }

  /// Download Excel workbook with linked formulas
  static Future<void> downloadExcel(
    LeaseFormData data, {
    List<Map<String, dynamic>>? schedule,
    double? initialLiability,
    double? initialROU,
  }) async {
    final uri = Uri.parse('$_baseUrl/export');

    try {
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'title': data.title,
          'initialDiscountRate': data.initialDiscountRate,
          'leaseTermMonths': data.leaseTermMonths,
          'monthlyPayment': data.monthlyPayment,
          'commencementDate': data.commencementDate?.toIso8601String(),
          'initialDirectCosts': data.initialDirectCosts,
          'leaseIncentives': data.leaseIncentives,
          'restorationCosts': data.restorationCosts,
          'securityDeposit': data.securityDeposit,
          'paymentFrequency': data.paymentFrequency,
          'paymentTiming': data.paymentTiming,
          'ibrType': data.ibrType,
          if (schedule != null) 'schedule': schedule,
          if (initialLiability != null) 'initialLiability': initialLiability,
          if (initialROU != null) 'initialROU': initialROU,
        }),
      );

      if (response.statusCode == 200) {
        final bytes = response.bodyBytes;
        final blob = html.Blob([
          bytes,
        ], 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
        final url = html.Url.createObjectUrlFromBlob(blob);
        html.AnchorElement(href: url)
          ..setAttribute(
            'download',
            '${data.title.replaceAll(' ', '_')}_Schedule.xlsx',
          )
          ..click();
        html.Url.revokeObjectUrl(url);
      } else {
        throw Exception('Export error: ${response.body}');
      }
    } catch (e) {
      throw Exception('Failed to download Excel: $e');
    }
  }

  /// Download a sample CSV template for bulk upload
  static void downloadTemplate() {
    const csv =
        'title,scope,vendor,commencementDate,paymentFrequency,paymentTiming,ibrType,leaseTermMonths,monthlyPayment,initialDiscountRate,initialDirectCosts,leaseIncentives,restorationCosts,securityDeposit,modificationEffectivePeriod,revisedMonthlyPayment,revisedDiscountRate,decreaseInScopePercentage,impairmentAmount\n'
        'Corporate HQ Office,PROPERTY,ABC Realty,2024-01-01,MONTHLY,END,ANNUALISED,60,125000,5.5,10000,0,5000,250000,,,,,\n'
        'Warehouse Mumbai,PROPERTY,XYZ Pvt Ltd,2024-03-01,QUARTERLY,END,ANNUALISED,36,85000,6.0,0,0,0,100000,12,90000,6.2,0,0\n'
        'Fleet Car 01,VEHICLE,Maruti Suzuki,2024-06-01,MONTHLY,BEGINNING,ANNUALISED,48,45000,5.0,0,0,0,0,0,0,0,0,0\n';

    final bytes = Uint8List.fromList(utf8.encode(csv));
    final blob = html.Blob([bytes], 'text/csv');
    final url = html.Url.createObjectUrlFromBlob(blob);
    html.AnchorElement(href: url)
      ..setAttribute('download', 'Fintools_Lease_Template.csv')
      ..click();
    html.Url.revokeObjectUrl(url);
  }

  /// Modify an existing lease schedule
  static Future<Map<String, dynamic>> modifyLease({
    required int effectivePeriod,
    required List<Map<String, dynamic>> currentSchedule,
    required List<double> newRemainingCashFlows,
    required double revisedDiscountRate,
    String paymentFrequency = 'MONTHLY',
    String paymentTiming = 'END',
    String ibrType = 'ANNUALISED',
    double decreaseInScopePercentage = 0,
    double impairmentAmount = 0,
  }) async {
    final uri = Uri.parse('$_baseUrl/modify');
    try {
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'effectivePeriod': effectivePeriod,
          'currentSchedule': currentSchedule,
          'newRemainingCashFlows': newRemainingCashFlows,
          'revisedDiscountRate': revisedDiscountRate,
          'paymentFrequency': paymentFrequency,
          'paymentTiming': paymentTiming,
          'ibrType': ibrType,
          'decreaseInScopePercentage': decreaseInScopePercentage,
          'impairmentAmount': impairmentAmount,
        }),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body) as Map<String, dynamic>;
      } else {
        throw Exception('Modification error: ${response.body}');
      }
    } catch (e) {
      throw Exception('Network error during modification: $e');
    }
  }

  /// Download Master Lead Sheet Portfolio Excel
  static Future<void> exportPortfolio(
    String reportingDate,
    List<Map<String, dynamic>> leases,
  ) async {
    final uri = Uri.parse('$_baseUrl/portfolio-export');
    try {
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'reportingDate': reportingDate, 'leases': leases}),
      );

      if (response.statusCode == 200) {
        final bytes = response.bodyBytes;
        final blob = html.Blob([
          bytes,
        ], 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
        final url = html.Url.createObjectUrlFromBlob(blob);
        html.AnchorElement(href: url)
          ..setAttribute('download', 'Portfolio_Lead_Sheet_$reportingDate.xlsx')
          ..click();
        html.Url.revokeObjectUrl(url);
      } else {
        throw Exception('Portfolio export error: ${response.body}');
      }
    } catch (e) {
      throw Exception('Failed to download portfolio lead sheet: $e');
    }
  }
}
