import 'package:flutter_riverpod/flutter_riverpod.dart';

class UserProfileData {
  final String fullName;
  final String email;
  final String companyName;
  final String cinNumber;
  final String gstin;
  final String currency;
  final String planType;
  final String industry;
  final String companySize;
  final String country;
  final String accountingStandard;
  final String financialYearStart;
  final String leaseOutputPeriod;

  UserProfileData({
    this.fullName = 'Aditya Goel',
    this.email = 'aditya@reliance.com',
    this.companyName = 'Reliance Industries Limited',
    this.cinNumber = 'L17110MH1973PLC019786',
    this.gstin = '27AAACR3241F1ZS',
    this.currency = 'INR',
    this.planType = 'Enterprise',
    this.industry = 'Manufacturing',
    this.companySize = '1,001 - 5,000 Employees',
    this.country = 'India',
    this.accountingStandard = 'Ind AS 116',
    this.financialYearStart = 'April 1',
    this.leaseOutputPeriod = 'Quarterly',
  });

  UserProfileData copyWith({
    String? fullName,
    String? email,
    String? companyName,
    String? cinNumber,
    String? gstin,
    String? currency,
    String? planType,
    String? industry,
    String? companySize,
    String? country,
    String? accountingStandard,
    String? financialYearStart,
    String? leaseOutputPeriod,
  }) {
    return UserProfileData(
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      companyName: companyName ?? this.companyName,
      cinNumber: cinNumber ?? this.cinNumber,
      gstin: gstin ?? this.gstin,
      currency: currency ?? this.currency,
      planType: planType ?? this.planType,
      industry: industry ?? this.industry,
      companySize: companySize ?? this.companySize,
      country: country ?? this.country,
      accountingStandard: accountingStandard ?? this.accountingStandard,
      financialYearStart: financialYearStart ?? this.financialYearStart,
      leaseOutputPeriod: leaseOutputPeriod ?? this.leaseOutputPeriod,
    );
  }
}

class UserProfileNotifier extends StateNotifier<UserProfileData> {
  UserProfileNotifier() : super(UserProfileData());

  void updateProfile({
    String? fullName,
    String? email,
    String? companyName,
    String? cinNumber,
    String? gstin,
    String? currency,
    String? planType,
    String? industry,
    String? companySize,
    String? country,
    String? accountingStandard,
    String? financialYearStart,
    String? leaseOutputPeriod,
  }) {
    state = state.copyWith(
      fullName: fullName,
      email: email,
      companyName: companyName,
      cinNumber: cinNumber,
      gstin: gstin,
      currency: currency,
      planType: planType,
      industry: industry,
      companySize: companySize,
      country: country,
      accountingStandard: accountingStandard,
      financialYearStart: financialYearStart,
      leaseOutputPeriod: leaseOutputPeriod,
    );
  }
}

final userProfileProvider =
    StateNotifierProvider<UserProfileNotifier, UserProfileData>((ref) {
      return UserProfileNotifier();
    });
