import 'package:flutter/foundation.dart';

/// Values come from `--dart-define-from-file=env.json`. See env.example.json.
class Config {
  static const _apiBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const emergencyNumber = '999';

  /// Where Google sends the phone back to. Registered in AndroidManifest.xml and in Supabase.
  static const authRedirect = 'com.medimatch.medimatch://login-callback';

  /// An Android emulator reaches this computer at 10.0.2.2, a browser at localhost.
  static String get apiBaseUrl {
    if (_apiBaseUrl.isNotEmpty) return _apiBaseUrl;
    return kIsWeb ? 'http://localhost:8000' : 'http://10.0.2.2:8000';
  }

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
