import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:firebase_auth/firebase_auth.dart';
import '../../main.dart';
import '../config/api_config.dart';
import '../storage/web_storage.dart';

class UserProfileData {
  final String fullName;
  final String email;
  final String companyName;
  final String cinNumber;
  final String gstin;
  final String registeredAddress;
  final String currency;
  final String planType;
  final String industry;
  final String companySize;
  final String country;
  final String accountingStandard;
  final String dateFormat;
  final String financialYearStart;
  final String leaseOutputPeriod;
  final bool twoFactorEnabled;

  const UserProfileData({
    this.fullName = 'Workspace Admin',
    this.email = '',
    this.companyName = 'My Organisation',
    this.cinNumber = '',
    this.gstin = '',
    this.registeredAddress = '',
    this.currency = 'INR',
    this.planType = 'Starter',
    this.industry = 'Technology',
    this.companySize = '51 - 250 Employees',
    this.country = 'India',
    this.accountingStandard = 'Ind AS 116',
    this.dateFormat = 'DD/MM/YYYY',
    this.financialYearStart = 'April 1',
    this.leaseOutputPeriod = 'Monthly',
    this.twoFactorEnabled = false,
  });

  UserProfileData copyWith({
    String? fullName,
    String? email,
    String? companyName,
    String? cinNumber,
    String? gstin,
    String? registeredAddress,
    String? currency,
    String? planType,
    String? industry,
    String? companySize,
    String? country,
    String? accountingStandard,
    String? dateFormat,
    String? financialYearStart,
    String? leaseOutputPeriod,
    bool? twoFactorEnabled,
  }) {
    return UserProfileData(
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      companyName: companyName ?? this.companyName,
      cinNumber: cinNumber ?? this.cinNumber,
      gstin: gstin ?? this.gstin,
      registeredAddress: registeredAddress ?? this.registeredAddress,
      currency: currency ?? this.currency,
      planType: planType ?? this.planType,
      industry: industry ?? this.industry,
      companySize: companySize ?? this.companySize,
      country: country ?? this.country,
      accountingStandard: accountingStandard ?? this.accountingStandard,
      dateFormat: dateFormat ?? this.dateFormat,
      financialYearStart: financialYearStart ?? this.financialYearStart,
      leaseOutputPeriod: leaseOutputPeriod ?? this.leaseOutputPeriod,
      twoFactorEnabled: twoFactorEnabled ?? this.twoFactorEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'fullName': fullName,
    'email': email,
    'companyName': companyName,
    'cinNumber': cinNumber,
    'gstin': gstin,
    'registeredAddress': registeredAddress,
    'currency': currency,
    'planType': planType,
    'industry': industry,
    'companySize': companySize,
    'country': country,
    'accountingStandard': accountingStandard,
    'dateFormat': dateFormat,
    'financialYearStart': financialYearStart,
    'leaseOutputPeriod': leaseOutputPeriod,
    'twoFactorEnabled': twoFactorEnabled,
  };

  factory UserProfileData.fromJson(Map<String, dynamic> json) {
    return UserProfileData(
      fullName: (json['fullName'] as String?) ?? 'Workspace Admin',
      email: (json['email'] as String?) ?? '',
      companyName: (json['companyName'] as String?) ?? 'My Organisation',
      cinNumber: (json['cinNumber'] as String?) ?? '',
      gstin: (json['gstin'] as String?) ?? '',
      registeredAddress: (json['registeredAddress'] as String?) ?? '',
      currency: (json['currency'] as String?) ?? 'INR',
      planType: (json['planType'] as String?) ?? 'Starter',
      industry: (json['industry'] as String?) ?? 'Technology',
      companySize: (json['companySize'] as String?) ?? '51 - 250 Employees',
      country: (json['country'] as String?) ?? 'India',
      accountingStandard: (json['accountingStandard'] as String?) ?? 'Ind AS 116',
      dateFormat: (json['dateFormat'] as String?) ?? 'DD/MM/YYYY',
      financialYearStart: (json['financialYearStart'] as String?) ?? 'April 1',
      leaseOutputPeriod: (json['leaseOutputPeriod'] as String?) ?? 'Monthly',
      twoFactorEnabled: (json['twoFactorEnabled'] as bool?) ?? false,
    );
  }
}

class UserProfileNotifier extends StateNotifier<UserProfileData> {
  static const _storageKey = 'fintools_user_profile_v2';
  static String get _apiBase => apiBaseUrl;

  UserProfileNotifier() : super(_loadCached()) {
    loadFromBackend();
  }

  static UserProfileData _loadCached() {
    try {
      final raw = readLocalStorage(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        return UserProfileData.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );
      }
    } catch (_) {}
    return const UserProfileData();
  }

  void _persistLocal() {
    try {
      writeLocalStorage(_storageKey, jsonEncode(state.toJson()));
    } catch (_) {}
  }

  Future<Map<String, String>> _authHeaders() async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (isFirebaseConfigured) {
      try {
        final token = await FirebaseAuth.instance.currentUser?.getIdToken();
        if (token != null) headers['Authorization'] = 'Bearer $token';
      } catch (_) {}
    }
    return headers;
  }

  Future<void> loadFromBackend() async {
    try {
      final res = await http
          .get(
            Uri.parse('$_apiBase/api/profile'),
            headers: await _authHeaders(),
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final profile = data['profile'] as Map<String, dynamic>?;
        if (profile != null) {
          state = UserProfileData.fromJson({...state.toJson(), ...profile});
          _persistLocal();
        }
      }
    } catch (_) {
      // Offline or backend unavailable — keep local cache.
    }
  }

  Future<bool> updateProfile({
    String? fullName,
    String? email,
    String? companyName,
    String? cinNumber,
    String? gstin,
    String? registeredAddress,
    String? currency,
    String? planType,
    String? industry,
    String? companySize,
    String? country,
    String? accountingStandard,
    String? dateFormat,
    String? financialYearStart,
    String? leaseOutputPeriod,
    bool? twoFactorEnabled,
  }) async {
    state = state.copyWith(
      fullName: fullName,
      email: email,
      companyName: companyName,
      cinNumber: cinNumber,
      gstin: gstin,
      registeredAddress: registeredAddress,
      currency: currency,
      planType: planType,
      industry: industry,
      companySize: companySize,
      country: country,
      accountingStandard: accountingStandard,
      dateFormat: dateFormat,
      financialYearStart: financialYearStart,
      leaseOutputPeriod: leaseOutputPeriod,
      twoFactorEnabled: twoFactorEnabled,
    );
    _persistLocal();

    try {
      final res = await http
          .put(
            Uri.parse('$_apiBase/api/profile'),
            headers: await _authHeaders(),
            body: jsonEncode(state.toJson()),
          )
          .timeout(const Duration(seconds: 5));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}

final userProfileProvider =
    StateNotifierProvider<UserProfileNotifier, UserProfileData>((ref) {
      return UserProfileNotifier();
    });
