class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const backendUrl = String.fromEnvironment('BACKEND_URL', defaultValue: 'https://book-of-universe.onrender.com');
  static const admobBannerAndroid = String.fromEnvironment('ADMOB_BANNER_ANDROID', defaultValue: 'ca-app-pub-3940256099942544/6300978111');
  static bool get isConfigured => supabaseUrl.startsWith('https://') && supabaseAnonKey.isNotEmpty;
}
