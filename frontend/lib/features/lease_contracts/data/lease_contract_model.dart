/// Date-wise rent slab (supports multi-step escalations, rounded deed amounts, and rent-free holidays).
class RentSlabModel {
  final String fromDate; // Stored as ISO 'YYYY-MM-DD'
  final String? toDate;  // Inclusive ISO 'YYYY-MM-DD'
  final double amount;   // Periodic rent (0 = rent-free holiday)
  final String label;

  const RentSlabModel({
    required this.fromDate,
    this.toDate,
    required this.amount,
    this.label = '',
  });

  Map<String, dynamic> toJson() => {
    'fromDate': fromDate,
    if (toDate != null && toDate!.isNotEmpty) 'toDate': toDate,
    'amount': amount,
    if (label.isNotEmpty) 'label': label,
  };

  factory RentSlabModel.fromJson(Map<String, dynamic> j) => RentSlabModel(
    fromDate: j['fromDate']?.toString() ?? '',
    toDate: j['toDate']?.toString(),
    amount: ((j['amount'] as num?) ?? 0).toDouble(),
    label: j['label']?.toString() ?? '',
  );
}

/// Full Ind AS 116 / IFRS 16 Lease Contract Model.
/// Preserves immutable Day-1 recognition figures (`initialLiability`, `initialROU`),
/// supports escalations, exemptions, Ind AS 109 deposits, Ind AS 37 restoration,
/// GL journals, Maker-Checker approval, and JSON serialization for persistence.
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
  final DateTime? possessionDate;
  final String rentScheduleMode; // FIXED, PERCENT_ESCALATION, CUSTOM_SLABS
  final List<RentSlabModel> rentSlabs;
  final int advanceAdjustedPeriods;

  // Extended Ind AS 116 / IFRS 16 fields
  final String scope; // PROPERTY, VEHICLE, EQUIPMENT, OTHER
  final String paymentFrequency; // MONTHLY, QUARTERLY, SEMI_ANNUAL, ANNUAL
  final double securityDeposit;
  final double? securityDepositRate;
  final int extensionMonths;
  final bool extensionReasonablyCertain;
  final double initialDirectCosts;
  final double prepaidLeasePayments;
  final double leaseIncentives;
  final double restorationCosts;
  final double? restorationDiscountRate;
  final String status; // DRAFT, ACTIVE, MODIFIED, TERMINATED
  final String approvalStatus; // DRAFT, PENDING_REVIEW, APPROVED, LOCKED
  final String currency;
  final String? location;
  final String? vendor;
  final String? lessee;

  // Escalations, Components & Indian Tax
  final int rentFreePeriods;
  final double escalationRate;
  final int escalationFrequencyMonths;
  final double nonLeaseComponent;
  final bool combineNonLeaseComponents;
  final double nonRecoverableGstRate;
  final double recoverableGstRate;
  final double tdsRate194I;

  // Options & Exemptions (Ind AS 116.5–8, 27, 32)
  final double purchaseOptionPrice;
  final bool purchaseOptionReasonablyCertain;
  final bool ownershipTransfers;
  final int? usefulLifeMonths;
  final double residualValueGuarantee;
  final bool applyShortTermExemption;
  final bool applyLowValueExemption;
  final bool isExempt;
  final String exemptionType; // NONE, SHORT_TERM, LOW_VALUE

  // Asset-specific details
  final Map<String, dynamic> assetDetails;

  // Payment timing & IBR type
  final String paymentTiming; // END, BEGINNING, MID, CUSTOM
  final int? paymentDayOfMonth; // 1-28 when CUSTOM
  final String ibrType; // ANNUALISED, PERIOD_SPECIFIC

  // Termination metadata
  final DateTime? terminationDate;
  final String? terminationReason;
  final double? terminationGainLoss;
  final double? terminationPenalty;
  final List<Map<String, dynamic>>? terminationJournalEntries;

  // Schedules & GL Vouchers
  final List<Map<String, dynamic>> schedule;
  final List<Map<String, dynamic>> securityDepositSchedule;
  final List<Map<String, dynamic>> restorationSchedule;
  final Map<String, dynamic>? journals;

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
    this.possessionDate,
    this.rentScheduleMode = 'FIXED',
    this.rentSlabs = const [],
    this.advanceAdjustedPeriods = 0,
    this.scope = 'PROPERTY',
    this.paymentFrequency = 'MONTHLY',
    this.securityDeposit = 0,
    this.securityDepositRate,
    this.extensionMonths = 0,
    this.extensionReasonablyCertain = false,
    this.initialDirectCosts = 0,
    this.prepaidLeasePayments = 0,
    this.leaseIncentives = 0,
    this.restorationCosts = 0,
    this.restorationDiscountRate,
    this.status = 'ACTIVE',
    this.approvalStatus = 'PENDING_REVIEW',
    this.currency = 'INR',
    this.location,
    this.vendor,
    this.lessee,
    this.rentFreePeriods = 0,
    this.escalationRate = 0,
    this.escalationFrequencyMonths = 12,
    this.nonLeaseComponent = 0,
    this.combineNonLeaseComponents = false,
    this.nonRecoverableGstRate = 0,
    this.recoverableGstRate = 0,
    this.tdsRate194I = 0,
    this.purchaseOptionPrice = 0,
    this.purchaseOptionReasonablyCertain = false,
    this.ownershipTransfers = false,
    this.usefulLifeMonths,
    this.residualValueGuarantee = 0,
    this.applyShortTermExemption = false,
    this.applyLowValueExemption = false,
    this.isExempt = false,
    this.exemptionType = 'NONE',
    this.assetDetails = const {},
    this.paymentTiming = 'END',
    this.paymentDayOfMonth,
    this.ibrType = 'ANNUALISED',
    this.terminationDate,
    this.terminationReason,
    this.terminationGainLoss,
    this.terminationPenalty,
    this.terminationJournalEntries,
    required this.schedule,
    this.securityDepositSchedule = const [],
    this.restorationSchedule = const [],
    this.journals,
    this.modificationHistory = const [],
  }) : id = id ?? _generateId(title);

  static int _idCounter = 0;

  static String _generateId(String title) {
    final cleaned = title.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    final prefix = cleaned.isEmpty
        ? 'LEASE'
        : cleaned
              .substring(0, cleaned.length > 6 ? 6 : cleaned.length)
              .toUpperCase();
    final ts = DateTime.now().microsecondsSinceEpoch.toString();
    _idCounter += 1;
    return 'LSE-$prefix-${ts.substring(ts.length - 6)}-$_idCounter';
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
    DateTime? possessionDate,
    String? rentScheduleMode,
    List<RentSlabModel>? rentSlabs,
    int? advanceAdjustedPeriods,
    String? scope,
    String? paymentFrequency,
    double? securityDeposit,
    double? securityDepositRate,
    int? extensionMonths,
    bool? extensionReasonablyCertain,
    double? initialDirectCosts,
    double? prepaidLeasePayments,
    double? leaseIncentives,
    double? restorationCosts,
    double? restorationDiscountRate,
    String? status,
    String? approvalStatus,
    String? currency,
    String? location,
    String? vendor,
    String? lessee,
    int? rentFreePeriods,
    double? escalationRate,
    int? escalationFrequencyMonths,
    double? nonLeaseComponent,
    bool? combineNonLeaseComponents,
    double? nonRecoverableGstRate,
    double? recoverableGstRate,
    double? tdsRate194I,
    double? purchaseOptionPrice,
    bool? purchaseOptionReasonablyCertain,
    bool? ownershipTransfers,
    int? usefulLifeMonths,
    double? residualValueGuarantee,
    bool? applyShortTermExemption,
    bool? applyLowValueExemption,
    bool? isExempt,
    String? exemptionType,
    Map<String, dynamic>? assetDetails,
    String? paymentTiming,
    int? paymentDayOfMonth,
    String? ibrType,
    DateTime? terminationDate,
    String? terminationReason,
    double? terminationGainLoss,
    double? terminationPenalty,
    List<Map<String, dynamic>>? terminationJournalEntries,
    List<Map<String, dynamic>>? schedule,
    List<Map<String, dynamic>>? securityDepositSchedule,
    List<Map<String, dynamic>>? restorationSchedule,
    Map<String, dynamic>? journals,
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
      possessionDate: possessionDate ?? this.possessionDate,
      rentScheduleMode: rentScheduleMode ?? this.rentScheduleMode,
      rentSlabs: rentSlabs ?? this.rentSlabs,
      advanceAdjustedPeriods:
          advanceAdjustedPeriods ?? this.advanceAdjustedPeriods,
      scope: scope ?? this.scope,
      paymentFrequency: paymentFrequency ?? this.paymentFrequency,
      securityDeposit: securityDeposit ?? this.securityDeposit,
      securityDepositRate: securityDepositRate ?? this.securityDepositRate,
      extensionMonths: extensionMonths ?? this.extensionMonths,
      extensionReasonablyCertain:
          extensionReasonablyCertain ?? this.extensionReasonablyCertain,
      initialDirectCosts: initialDirectCosts ?? this.initialDirectCosts,
      prepaidLeasePayments: prepaidLeasePayments ?? this.prepaidLeasePayments,
      leaseIncentives: leaseIncentives ?? this.leaseIncentives,
      restorationCosts: restorationCosts ?? this.restorationCosts,
      restorationDiscountRate:
          restorationDiscountRate ?? this.restorationDiscountRate,
      status: status ?? this.status,
      approvalStatus: approvalStatus ?? this.approvalStatus,
      currency: currency ?? this.currency,
      location: location ?? this.location,
      vendor: vendor ?? this.vendor,
      lessee: lessee ?? this.lessee,
      rentFreePeriods: rentFreePeriods ?? this.rentFreePeriods,
      escalationRate: escalationRate ?? this.escalationRate,
      escalationFrequencyMonths:
          escalationFrequencyMonths ?? this.escalationFrequencyMonths,
      nonLeaseComponent: nonLeaseComponent ?? this.nonLeaseComponent,
      combineNonLeaseComponents:
          combineNonLeaseComponents ?? this.combineNonLeaseComponents,
      nonRecoverableGstRate:
          nonRecoverableGstRate ?? this.nonRecoverableGstRate,
      recoverableGstRate: recoverableGstRate ?? this.recoverableGstRate,
      tdsRate194I: tdsRate194I ?? this.tdsRate194I,
      purchaseOptionPrice: purchaseOptionPrice ?? this.purchaseOptionPrice,
      purchaseOptionReasonablyCertain:
          purchaseOptionReasonablyCertain ??
          this.purchaseOptionReasonablyCertain,
      ownershipTransfers: ownershipTransfers ?? this.ownershipTransfers,
      usefulLifeMonths: usefulLifeMonths ?? this.usefulLifeMonths,
      residualValueGuarantee:
          residualValueGuarantee ?? this.residualValueGuarantee,
      applyShortTermExemption:
          applyShortTermExemption ?? this.applyShortTermExemption,
      applyLowValueExemption:
          applyLowValueExemption ?? this.applyLowValueExemption,
      isExempt: isExempt ?? this.isExempt,
      exemptionType: exemptionType ?? this.exemptionType,
      assetDetails: assetDetails ?? this.assetDetails,
      paymentTiming: paymentTiming ?? this.paymentTiming,
      paymentDayOfMonth: paymentDayOfMonth ?? this.paymentDayOfMonth,
      ibrType: ibrType ?? this.ibrType,
      terminationDate: terminationDate ?? this.terminationDate,
      terminationReason: terminationReason ?? this.terminationReason,
      terminationGainLoss: terminationGainLoss ?? this.terminationGainLoss,
      terminationPenalty: terminationPenalty ?? this.terminationPenalty,
      terminationJournalEntries:
          terminationJournalEntries ?? this.terminationJournalEntries,
      schedule: schedule ?? this.schedule,
      securityDepositSchedule:
          securityDepositSchedule ?? this.securityDepositSchedule,
      restorationSchedule: restorationSchedule ?? this.restorationSchedule,
      journals: journals ?? this.journals,
      modificationHistory: modificationHistory ?? this.modificationHistory,
    );
  }

  /// Converts to a map for Reporting / Portfolio Export APIs
  Map<String, dynamic> toApiMap() => {
    'id': id,
    'title': title,
    'scope': scope,
    'status': status,
    'termMonths': termMonths,
    'monthlyPayment': monthlyPayment,
    'discountRate': discountRate,
    'initialLiability': initialLiability,
    'initialROU': initialROU,
    'commencementDate': commencementDate?.toIso8601String().split('T')[0],
    if (endDate != null) 'endDate': endDate!.toIso8601String().split('T')[0],
    if (possessionDate != null)
      'possessionDate': possessionDate!.toIso8601String().split('T')[0],
    if (rentSlabs.isNotEmpty)
      'rentSlabs': rentSlabs.map((s) => s.toJson()).toList(),
    if (advanceAdjustedPeriods > 0)
      'advanceAdjustedPeriods': advanceAdjustedPeriods,
    'paymentFrequency': paymentFrequency,
    'paymentTiming': paymentTiming,
    if (paymentDayOfMonth != null) 'paymentDayOfMonth': paymentDayOfMonth,
    'ibrType': ibrType,
    'vendor': vendor,
    if (lessee != null) 'lessee': lessee,
    'securityDeposit': securityDeposit,
    if (securityDepositRate != null) 'securityDepositRate': securityDepositRate,
    'initialDirectCosts': initialDirectCosts,
    'prepaidLeasePayments': prepaidLeasePayments,
    'leaseIncentives': leaseIncentives,
    'restorationCosts': restorationCosts,
    if (restorationDiscountRate != null)
      'restorationDiscountRate': restorationDiscountRate,
    if (modificationHistory.isNotEmpty)
      'modificationHistory': modificationHistory.map((m) => m.toJson()).toList(),
    if (terminationDate != null)
      'terminationDate': terminationDate!.toIso8601String().split('T')[0],
    if (terminationReason != null) 'terminationReason': terminationReason,
    if (terminationGainLoss != null) 'terminationGainLoss': terminationGainLoss,
    if (terminationPenalty != null) 'terminationPenalty': terminationPenalty,
    'isExempt': isExempt,
    'exemptionType': exemptionType,
    'schedule': schedule,
  };

  /// Full JSON serialization for durable persistence (localStorage / DB sync)
  Map<String, dynamic> toJson() => {
    ...toApiMap(),
    'contractReference': contractReference,
    'endDate': endDate?.toIso8601String(),
    'possessionDate': possessionDate?.toIso8601String(),
    'rentScheduleMode': rentScheduleMode,
    'rentSlabs': rentSlabs.map((s) => s.toJson()).toList(),
    'advanceAdjustedPeriods': advanceAdjustedPeriods,
    'securityDepositRate': securityDepositRate,
    'extensionMonths': extensionMonths,
    'extensionReasonablyCertain': extensionReasonablyCertain,
    'restorationDiscountRate': restorationDiscountRate,
    'approvalStatus': approvalStatus,
    'currency': currency,
    'location': location,
    'lessee': lessee,
    'rentFreePeriods': rentFreePeriods,
    'escalationRate': escalationRate,
    'escalationFrequencyMonths': escalationFrequencyMonths,
    'nonLeaseComponent': nonLeaseComponent,
    'combineNonLeaseComponents': combineNonLeaseComponents,
    'nonRecoverableGstRate': nonRecoverableGstRate,
    'recoverableGstRate': recoverableGstRate,
    'tdsRate194I': tdsRate194I,
    'purchaseOptionPrice': purchaseOptionPrice,
    'purchaseOptionReasonablyCertain': purchaseOptionReasonablyCertain,
    'ownershipTransfers': ownershipTransfers,
    'usefulLifeMonths': usefulLifeMonths,
    'residualValueGuarantee': residualValueGuarantee,
    'applyShortTermExemption': applyShortTermExemption,
    'applyLowValueExemption': applyLowValueExemption,
    'assetDetails': assetDetails,
    'paymentDayOfMonth': paymentDayOfMonth,
    'terminationDate': terminationDate?.toIso8601String(),
    'terminationReason': terminationReason,
    'terminationGainLoss': terminationGainLoss,
    'terminationPenalty': terminationPenalty,
    'terminationJournalEntries': terminationJournalEntries,
    'securityDepositSchedule': securityDepositSchedule,
    'restorationSchedule': restorationSchedule,
    'journals': journals,
    'modificationHistory': modificationHistory.map((m) => m.toJson()).toList(),
  };

  factory LeaseContractModel.fromJson(Map<String, dynamic> j) {
    return LeaseContractModel(
      id: j['id']?.toString(),
      title: j['title']?.toString() ?? 'Untitled Lease',
      contractReference: j['contractReference']?.toString() ?? '',
      termMonths: ((j['termMonths'] as num?) ?? 36).toInt(),
      monthlyPayment: ((j['monthlyPayment'] as num?) ?? 0).toDouble(),
      discountRate: ((j['discountRate'] as num?) ?? 5).toDouble(),
      initialLiability: ((j['initialLiability'] as num?) ?? 0).toDouble(),
      initialROU: ((j['initialROU'] as num?) ?? 0).toDouble(),
      commencementDate: j['commencementDate'] != null
          ? DateTime.tryParse(j['commencementDate'].toString())
          : null,
      endDate: j['endDate'] != null
          ? DateTime.tryParse(j['endDate'].toString())
          : null,
      possessionDate: j['possessionDate'] != null
          ? DateTime.tryParse(j['possessionDate'].toString())
          : null,
      rentScheduleMode: j['rentScheduleMode']?.toString() ?? 'FIXED',
      rentSlabs: j['rentSlabs'] is List
          ? (j['rentSlabs'] as List)
                .map(
                  (e) => RentSlabModel.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList()
          : const [],
      advanceAdjustedPeriods:
          ((j['advanceAdjustedPeriods'] as num?) ?? 0).toInt(),
      scope: j['scope']?.toString() ?? 'PROPERTY',
      paymentFrequency: j['paymentFrequency']?.toString() ?? 'MONTHLY',
      securityDeposit: ((j['securityDeposit'] as num?) ?? 0).toDouble(),
      securityDepositRate: (j['securityDepositRate'] as num?)?.toDouble(),
      extensionMonths: ((j['extensionMonths'] as num?) ?? 0).toInt(),
      extensionReasonablyCertain: j['extensionReasonablyCertain'] == true,
      initialDirectCosts: ((j['initialDirectCosts'] as num?) ?? 0).toDouble(),
      prepaidLeasePayments:
          ((j['prepaidLeasePayments'] as num?) ?? 0).toDouble(),
      leaseIncentives: ((j['leaseIncentives'] as num?) ?? 0).toDouble(),
      restorationCosts: ((j['restorationCosts'] as num?) ?? 0).toDouble(),
      restorationDiscountRate:
          (j['restorationDiscountRate'] as num?)?.toDouble(),
      status: j['status']?.toString() ?? 'ACTIVE',
      approvalStatus: j['approvalStatus']?.toString() ?? 'PENDING_REVIEW',
      currency: j['currency']?.toString() ?? 'INR',
      location: j['location']?.toString(),
      vendor: j['vendor']?.toString(),
      lessee: j['lessee']?.toString(),
      rentFreePeriods: ((j['rentFreePeriods'] as num?) ?? 0).toInt(),
      escalationRate: ((j['escalationRate'] as num?) ?? 0).toDouble(),
      escalationFrequencyMonths:
          ((j['escalationFrequencyMonths'] as num?) ?? 12).toInt(),
      nonLeaseComponent: ((j['nonLeaseComponent'] as num?) ?? 0).toDouble(),
      combineNonLeaseComponents: j['combineNonLeaseComponents'] == true,
      nonRecoverableGstRate:
          ((j['nonRecoverableGstRate'] as num?) ?? 0).toDouble(),
      recoverableGstRate: ((j['recoverableGstRate'] as num?) ?? 0).toDouble(),
      tdsRate194I: ((j['tdsRate194I'] as num?) ?? 0).toDouble(),
      purchaseOptionPrice: ((j['purchaseOptionPrice'] as num?) ?? 0).toDouble(),
      purchaseOptionReasonablyCertain:
          j['purchaseOptionReasonablyCertain'] == true,
      ownershipTransfers: j['ownershipTransfers'] == true,
      usefulLifeMonths: (j['usefulLifeMonths'] as num?)?.toInt(),
      residualValueGuarantee:
          ((j['residualValueGuarantee'] as num?) ?? 0).toDouble(),
      applyShortTermExemption: j['applyShortTermExemption'] == true,
      applyLowValueExemption: j['applyLowValueExemption'] == true,
      isExempt: j['isExempt'] == true,
      exemptionType: j['exemptionType']?.toString() ?? 'NONE',
      assetDetails: j['assetDetails'] is Map
          ? Map<String, dynamic>.from(j['assetDetails'] as Map)
          : const {},
      paymentTiming: j['paymentTiming']?.toString() ?? 'END',
      paymentDayOfMonth: (j['paymentDayOfMonth'] as num?)?.toInt(),
      ibrType: j['ibrType']?.toString() ?? 'ANNUALISED',
      terminationDate: j['terminationDate'] != null
          ? DateTime.tryParse(j['terminationDate'].toString())
          : null,
      terminationReason: j['terminationReason']?.toString(),
      terminationGainLoss: (j['terminationGainLoss'] as num?)?.toDouble(),
      terminationPenalty: (j['terminationPenalty'] as num?)?.toDouble(),
      terminationJournalEntries: j['terminationJournalEntries'] is List
          ? (j['terminationJournalEntries'] as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList()
          : null,
      schedule: j['schedule'] is List
          ? (j['schedule'] as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList()
          : [],
      securityDepositSchedule: j['securityDepositSchedule'] is List
          ? (j['securityDepositSchedule'] as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList()
          : const [],
      restorationSchedule: j['restorationSchedule'] is List
          ? (j['restorationSchedule'] as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList()
          : const [],
      journals: j['journals'] is Map
          ? Map<String, dynamic>.from(j['journals'] as Map)
          : null,
      modificationHistory: j['modificationHistory'] is List
          ? (j['modificationHistory'] as List)
                .map(
                  (e) => LeaseModificationRecord.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList()
          : const [],
    );
  }
}

class LeaseModificationRecord {
  final DateTime effectiveDate;
  final int effectivePeriod;
  final double previousLiability;
  final double newLiability;
  final double rouAdjustment;
  final double previousIBR;
  final double newIBR;
  final double gainLoss;
  final String reason;

  const LeaseModificationRecord({
    required this.effectiveDate,
    required this.effectivePeriod,
    required this.previousLiability,
    required this.newLiability,
    required this.rouAdjustment,
    required this.previousIBR,
    required this.newIBR,
    this.gainLoss = 0.0,
    this.reason = '',
  });

  Map<String, dynamic> toJson() => {
    'effectiveDate': effectiveDate.toIso8601String(),
    'effectivePeriod': effectivePeriod,
    'previousLiability': previousLiability,
    'newLiability': newLiability,
    'rouAdjustment': rouAdjustment,
    'previousIBR': previousIBR,
    'newIBR': newIBR,
    'gainLoss': gainLoss,
    'reason': reason,
  };

  factory LeaseModificationRecord.fromJson(Map<String, dynamic> j) {
    return LeaseModificationRecord(
      effectiveDate:
          DateTime.tryParse(j['effectiveDate']?.toString() ?? '') ??
          DateTime.now(),
      effectivePeriod: ((j['effectivePeriod'] as num?) ?? 2).toInt(),
      previousLiability: ((j['previousLiability'] as num?) ?? 0).toDouble(),
      newLiability: ((j['newLiability'] as num?) ?? 0).toDouble(),
      rouAdjustment: ((j['rouAdjustment'] as num?) ?? 0).toDouble(),
      previousIBR: ((j['previousIBR'] as num?) ?? 0).toDouble(),
      newIBR: ((j['newIBR'] as num?) ?? 0).toDouble(),
      gainLoss: ((j['gainLoss'] ?? j['totalGainLossPnl'] as num?) ?? 0).toDouble(),
      reason: j['reason']?.toString() ?? '',
    );
  }
}
