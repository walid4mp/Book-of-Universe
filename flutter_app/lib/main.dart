import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'core/app_config.dart';
import 'features/ai/ai_assistant_page.dart';
import 'features/auth/auth_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MobileAds.instance.initialize();
  if (AppConfig.supabaseUrl.isNotEmpty && AppConfig.supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey);
  }
  runApp(const KawnApp());
}

class KawnApp extends StatelessWidget {
  const KawnApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'مكتبة الكون | KAWN', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6652A3), brightness: Brightness.light), useMaterial3: true, fontFamily: 'Roboto'),
    home: AppConfig.isConfigured ? const AuthGate() : const AiAssistantPage(demoConfiguration: true),
  );
}
