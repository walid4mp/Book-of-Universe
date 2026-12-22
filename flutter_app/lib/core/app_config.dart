class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const backendUrl = String.fromEnvironment('BACKEND_URL', defaultValue: 'https://kawn-library-api.onrender.com');

  /// Public pages of the app on the WHSTO site: privacy, terms, delete-account.
  static String legalUrl(String page, String lang) => 'https://whsto.com/${lang == 'ar' ? '' : '$lang/'}apps/kawn-library/$page/';

  /// Empty when AdMob is not configured: the app then shows no ads at all (never test ads in production).
  static const admobBannerAndroid = String.fromEnvironment('ADMOB_BANNER_ANDROID');
  static const googleSignIn = bool.fromEnvironment('GOOGLE_SIGN_IN');

  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static bool get pushConfigured => firebaseApiKey.isNotEmpty && firebaseAppId.isNotEmpty && firebaseSenderId.isNotEmpty && firebaseProjectId.isNotEmpty;

  static const scheme = 'com.kawn.library';
  static const authRedirect = '$scheme://login-callback';
  static bool get isConfigured => Uri.tryParse(supabaseUrl)?.hasAuthority == true && supabaseAnonKey.isNotEmpty;
}
