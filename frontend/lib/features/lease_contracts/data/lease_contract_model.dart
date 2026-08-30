/// Rich lease contract model — supersedes the old LeaseRecord.
/// Contains all fields needed for contract management, amortisation, reporting, and transitions.
class LeaseContractModel {
  final String id;
  final String title;
  final String contractReference;
  final int termMonths;
  final double monthlyPayment;
  final double discountRate;
  final double initialLiability;
  final double initialROU;
  final DateTime? commencementDate;
  final DateTime? endDate;

  // Extended fields
  final String scope; // PROPERTY, VEHICLE, EQUIPMENT, OTHER
  final String paymentFrequency; // MONTHLY, QUARTERLY, SEMI_ANNUAL, ANNUAL
  final double securityDeposit;
  final int extensionMonths;
  final double initialDirectCosts;
  final double leaseIncentives;
  final double restorationCosts;
  final String status; // DRAFT, ACTIVE, MODIFIED, TERMINATED
  final String currency;
  final String? location;
  final String? vendor;
  final String? lessee;

  // New: Asset-specific details
  final Map<String, dynamic> assetDetails;

  // New: Payment timing & IBR type
  final String paymentTiming; // END, BEGINNING, MID, CUSTOM
  final int? paymentDayOfMonth; // 1-28 when CUSTOM
  final String ibrType; // ANNUALISED, PERIOD_SPECIFIC

  // Termination metadata
  final DateTime? terminationDate;
  final String? terminationReason;
  final double? terminationGainLoss;
  final List<Map<String, dynamic>>? terminationJournalEntries;

  // Schedule
  final List<Map<String, dynamic>> schedule;

  // Modification history
  final List<LeaseModificationRecord> modificationHistory;

  LeaseContractModel({
    String? id,
    required this.title,
    this.contractReference = '',
    required this.termMonths,
    required this.monthlyPayment,
    required this.discountRate,
    required this.initialLiability,
    required this.initialROU,
    this.commencementDate,
    this.endDate,
    this.scope = 'PROPERTY',
    this.paymentFrequency = 'MONTHLY',
    this.securityDeposit = 0,
    this.extensionMonths = 0,
    this.initialDirectCosts = 0,
    this.leaseIncentives = 0,
    this.restorationCosts = 0,
    this.status = 'ACTIVE',
    this.currency = '₹',
    this.location,
    this.vendor,
    this.lessee,
    this.assetDetails = const {},
    this.paymentTiming = 'END',
    this.paymentDayOfMonth,
    this.ibrType = 'ANNUALISED',
    this.terminationDate,
    this.terminationReason,
    this.terminationGainLoss,
    this.terminationJournalEntries,
    required this.schedule,
    this.modificationHistory = const [],
  }) : id = id ?? _generateId(title);

  static String _generateId(String title) {
    return 'LSE-${title.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').substring(0, (title.length > 6 ? 6 : title.length)).toUpperCase()}-${DateTime.now().millisecondsSinceEpoch.toString().substring(8)}';
  }

  LeaseContractModel copyWith({
    String? id,
    String? title,
    String? contractReference,
    int? termMonths,
    double? monthlyPayment,
    double? discountRate,
    double? initialLiability,
    double? initialROU,
    DateTime? commencementDate,
    DateTime? endDate,
    String? scope,
    String? paymentFrequency,
    double? securityDeposit,
    int? extensionMonths,
    double? initialDirectCosts,
    double? leaseIncentives,
    double? restorationCosts,
    String? status,
    String? currency,
    String? location,
    String? vendor,
    String? lessee,
    Map<String, dynamic>? assetDetails,
    String? paymentTiming,
    int? paymentDayOfMonth,
    String? ibrType,
    DateTime? terminationDate,
    String? terminationReason,
    double? terminationGainLoss,
    List<Map<String, dynamic>>? terminationJournalEntries,
    List<Map<String, dynamic>>? schedule,
    List<LeaseModificationRecord>? modificationHistory,
  }) {
    return LeaseContractModel(
      id: id ?? this.id,
      title: title ?? this.title,
      contractReference: contractReference ?? this.contractReference,
      termMonths: termMonths ?? this.termMonths,
      monthlyPayment: monthlyPayment ?? this.monthlyPayment,
      discountRate: discountRate ?? this.discountRate,
      initialLiability: initialLiability ?? this.initialLiability,
      initialROU: initialROU ?? this.initialROU,
      commencementDate: commencementDate ?? this.commencementDate,
      endDate: endDate ?? this.endDate,
      scope: scope ?? this.scope,
      paymentFrequency: paymentFrequency ?? this.paymentFrequency,
      securityDeposit: securityDeposit ?? this.securityDeposit,
      extensionMonths: extensionMonths ?? this.extensionMonths,
      initialDirectCosts: initialDirectCosts ?? this.initialDirectCosts,
      leaseIncentives: leaseIncentives ?? this.leaseIncentives,
      restorationCosts: restorationCosts ?? this.restorationCosts,
      status: status ?? this.status,
      currency: currency ?? this.currency,
      location: location ?? this.location,
      vendor: vendor ?? this.vendor,
      lessee: lessee ?? this.lessee,
      assetDetails: assetDetails ?? this.assetDetails,
      paymentTiming: paymentTiming ?? this.paymentTiming,
      paymentDayOfMonth: paymentDayOfMonth ?? this.paymentDayOfMonth,
      ibrType: ibrType ?? this.ibrType,
      terminationDate: terminationDate ?? this.terminationDate,
      terminationReason: terminationReason ?? this.terminationReason,
      terminationGainLoss: terminationGainLoss ?? this.terminationGainLoss,
      terminationJournalEntries:
          terminationJournalEntries ?? this.terminationJournalEntries,
      schedule: schedule ?? this.schedule,
      modificationHistory: modificationHistory ?? this.modificationHistory,
    );
  }

  /// Converts to a map for API payload
  Map<String, dynamic> toApiMap() => {
    'id': id,
    'title': title,
    'termMonths': termMonths,
    'monthlyPayment': monthlyPayment,
    'discountRate': discountRate,
    'initialLiability': initialLiability,
    'initialROU': initialROU,
    'commencementDate': commencementDate?.toIso8601String(),
    'paymentFrequency': paymentFrequency,
    'paymentTiming': paymentTiming,
    'ibrType': ibrType,
    'vendor': vendor,
    'securityDeposit': securityDeposit,
    'initialDirectCosts': initialDirectCosts,
    'leaseIncentives': leaseIncentives,
    'restorationCosts': restorationCosts,
    'schedule': schedule,
  };
}

class LeaseModificationRecord {
  final DateTime effectiveDate;
  final int effectivePeriod;
  final double previousLiability;
  final double newLiability;
  final double rouAdjustment;
  final double previousIBR;
  final double newIBR;
  final String reason;

  const LeaseModificationRecord({
    required this.effectiveDate,
    required this.effectivePeriod,
    required this.previousLiability,
    required this.newLiability,
    required this.rouAdjustment,
    required this.previousIBR,
    required this.newIBR,
    this.reason = '',
  });
}
