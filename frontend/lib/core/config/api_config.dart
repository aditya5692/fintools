import 'package:flutter/foundation.dart';

/// Single source of truth for the backend API origin.
///
/// Resolution order:
/// 1. `--dart-define=API_BASE_URL=https://api.yourdomain.com` (separate API host)
/// 2. Release web build served by the backend itself → same origin
/// 3. Local development → http://127.0.0.1:3000
const String _envApiBase = String.fromEnvironment('API_BASE_URL');

String get apiBaseUrl {
  if (_envApiBase.isNotEmpty) {
    return _envApiBase.endsWith('/')
        ? _envApiBase.substring(0, _envApiBase.length - 1)
        : _envApiBase;
  }
  if (kReleaseMode && kIsWeb) {
    return Uri.base.origin;
  }
  return 'http://127.0.0.1:3000';
}
