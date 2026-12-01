import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../ai/ai_assistant_page.dart';

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<AuthState>(
    stream: Supabase.instance.client.auth.onAuthStateChange,
    builder: (context, snapshot) {
      final session = Supabase.instance.client.auth.currentSession;
      if (session == null) return const _SignInPage();
      return const AiAssistantPage();
    },
  );
}

class _SignInPage extends StatefulWidget { const _SignInPage(); @override State<_SignInPage> createState() => _SignInPageState(); }
class _SignInPageState extends State<_SignInPage> {
  final email = TextEditingController(); final password = TextEditingController(); bool busy = false; String? error;
  Future<void> signIn() async { setState(() { busy = true; error = null; }); try { await Supabase.instance.client.auth.signInWithPassword(email: email.text.trim(), password: password.text); } on AuthException catch (e) { setState(() => error = e.message); } finally { if (mounted) setState(() => busy = false); } }
  @override Widget build(BuildContext context) => Scaffold(body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.auto_stories, size: 64), const SizedBox(height: 12), const Text('مكتبة الكون', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)), const Text('KAWN LIBRARY'), const SizedBox(height: 28), TextField(controller: email, decoration: const InputDecoration(labelText: 'البريد الإلكتروني', border: OutlineInputBorder())), const SizedBox(height: 12), TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور', border: OutlineInputBorder())), if (error != null) Padding(padding: const EdgeInsets.all(8), child: Text(error!, style: const TextStyle(color: Colors.red))), const SizedBox(height: 16), FilledButton(onPressed: busy ? null : signIn, child: Text(busy ? 'جارٍ الدخول...' : 'تسجيل الدخول'))])))));
}
