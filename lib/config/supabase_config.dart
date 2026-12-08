class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );

  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: '',
  );

  /// `true` si un projet Supabase est configuré (via --dart-define).
  static bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;
}
