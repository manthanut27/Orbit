class AppConfig {
  static const String backendBaseUrl = String.fromEnvironment(
    'ORBIT_BACKEND_URL',
    defaultValue: 'https://orbit-wmr1.onrender.com',
  );

  static const String supabaseUrl = String.fromEnvironment(
    'ORBIT_SUPABASE_URL',
    defaultValue: 'https://tnsxbvvaqrtilwfocevu.supabase.co',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'ORBIT_SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  static const String defaultGeminiModel = 'gemini-2.5-flash';
}
