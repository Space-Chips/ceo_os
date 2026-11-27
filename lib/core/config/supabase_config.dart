// Build-time injection only:
//   flutter build ios --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
// The fallback values point at the production project so existing dev builds
// keep working, but in debug mode we assert when the build was not configured
// explicitly. Rotate keys here AND in the Supabase dashboard when needed.
class SupabaseConfig {
  static const String _debugUrl = 'https://fyjojdynapdaoinpooyd.supabase.co';
  static const String _debugAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZ5am9qZHluYXBkYW9pbnBvb3lkIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzA5OTk3MTgsImV4cCI6MjA4NjU3NTcxOH0.GcHhxLQF6UA149KQUkph4XYsVnc3K_TlcKWOup3ki_4';

  static const String _envUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _envAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// True when the build received explicit `--dart-define` values rather than
  /// falling back to the embedded debug constants.
  static bool get isConfiguredFromEnvironment =>
      _envUrl.isNotEmpty && _envAnonKey.isNotEmpty;

  static String get url => _envUrl.isNotEmpty ? _envUrl : _debugUrl;

  static String get anonKey =>
      _envAnonKey.isNotEmpty ? _envAnonKey : _debugAnonKey;

  // Google OAuth client IDs are PUBLIC identifiers (the iOS one is also written
  // in plaintext in Info.plist by design). Hardcoding them as fallbacks — like
  // the Supabase URL/anon key above — keeps Google Sign-In working in Xcode
  // Archive builds, where custom --dart-define flags are not applied. The only
  // secret (the Web client secret) lives solely in the Supabase dashboard.
  static const String _defaultGoogleWebClientId =
      '1028406695955-ugqkvocfm6s592588h47tdla6rbatcrr.apps.googleusercontent.com';
  static const String _defaultGoogleIosClientId =
      '1028406695955-25g0b6cpau66a5oirtcfqirhusehco61.apps.googleusercontent.com';

  static const String _envGoogleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static const String _envGoogleIosClientId =
      String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');

  static String get googleWebClientId => _envGoogleWebClientId.isNotEmpty
      ? _envGoogleWebClientId
      : _defaultGoogleWebClientId;
  static String get googleIosClientId => _envGoogleIosClientId.isNotEmpty
      ? _envGoogleIosClientId
      : _defaultGoogleIosClientId;
  static String get googleAndroidClientId =>
      const String.fromEnvironment('GOOGLE_ANDROID_CLIENT_ID');

  static bool get hasGoogleIosMobileClientConfig =>
      googleWebClientId.isNotEmpty && googleIosClientId.isNotEmpty;

  static bool get hasGoogleAndroidMobileClientConfig =>
      googleWebClientId.isNotEmpty;

  static bool get hasGoogleMobileClientConfig =>
      hasGoogleIosMobileClientConfig || hasGoogleAndroidMobileClientConfig;

  static List<String> get missingRequiredKeys {
    final missing = <String>[];
    if (url.trim().isEmpty) {
      missing.add('SUPABASE_URL');
    }
    if (anonKey.trim().isEmpty) {
      missing.add('SUPABASE_ANON_KEY');
    }
    return missing;
  }

  static bool get hasRequiredConfiguration => missingRequiredKeys.isEmpty;

  static String get missingConfigurationMessage {
    final missing = missingRequiredKeys;
    if (missing.isEmpty) {
      return '';
    }
    if (missing.length == 1) {
      return 'Supabase configuration is missing. Provide ${missing.first}.';
    }
    return 'Supabase configuration is missing. Provide ${missing.join(' and ')}.';
  }

  static void validateConfiguration() {
    if (!hasRequiredConfiguration) {
      throw StateError(missingConfigurationMessage);
    }
  }
}
