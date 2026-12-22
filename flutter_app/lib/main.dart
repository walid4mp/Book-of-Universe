import 'dart:async';
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;
import 'package:url_launcher/url_launcher.dart';
import 'core/app_config.dart';
import 'core/session.dart';
import 'core/settings.dart';
import 'core/ui.dart';
import 'core/widgets.dart';
import 'data/api.dart';
import 'data/downloads.dart';
import 'data/models.dart';
import 'data/repo.dart';
import 'features/auth/auth_page.dart';
import 'features/billing/monetization_service.dart';
import 'features/billing/purchases.dart';
import 'features/book/book_page.dart';
import 'features/notifications/notifications_page.dart';
import 'features/notifications/push_service.dart';
import 'features/shell/shell.dart';

final navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  pdfrxFlutterInitialize();
  LicenseRegistry.addLicense(() async* {
    for (final f in const ['Amiri', 'IBMPlexSansArabic', 'ReemKufi']) {
      yield LicenseEntryWithLineBreaks([f], await rootBundle.loadString('assets/fonts/OFL-$f.txt'));
    }
  });
  final prefs = await SharedPreferences.getInstance();
  final settings = AppSettings(prefs);
  if (!AppConfig.isConfigured) return runApp(ChangeNotifierProvider.value(value: settings, child: const KawnApp(home: _NotConfigured())));
  await Supabase.initialize(url: AppConfig.supabaseUrl, publishableKey: AppConfig.supabaseAnonKey, debug: false);
  final db = Supabase.instance.client;
  final repo = Repo(db, prefs), api = Api(token: () => db.auth.currentSession?.accessToken);
  final session = Session(repo, api, MonetizationService(api, () => db.auth.currentUser?.id));
  final purchases = Purchases(session)..start();
  runApp(MultiProvider(providers: [
    ChangeNotifierProvider.value(value: settings), ChangeNotifierProvider.value(value: session), ChangeNotifierProvider.value(value: purchases),
    ChangeNotifierProvider(create: (_) => Downloads(repo, api, prefs)), ChangeNotifierProvider(create: (_) => PushService(session)),
  ], child: const KawnApp(home: AppGate())));
}

class KawnApp extends StatelessWidget {
  const KawnApp({super.key, required this.home});
  final Widget home;
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSettings>();
    return MaterialApp(
        onGenerateTitle: (c) => c.t('app_name'), debugShowCheckedModeBanner: false, navigatorKey: navigatorKey, theme: kawnTheme(Brightness.light), darkTheme: kawnTheme(Brightness.dark), themeMode: s.themeMode, locale: s.locale,
        // ignore: deprecated_member_use
        supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')], localizationsDelegates: GlobalMaterialLocalizations.delegates, home: home);
  }
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured();
  @override
  Widget build(BuildContext context) => Scaffold(body: StateMessage(icon: Icons.build_outlined, title: context.t('not_configured_title'), body: context.t('not_configured_body')));
}

/// Decides what the reader sees first and routes links and push taps once the app is ready.
class AppGate extends StatefulWidget {
  const AppGate({super.key});
  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> with WidgetsBindingObserver {
  StreamSubscription<Uri>? _links;
  Timer? _poll;
  Json _app = const {};
  int _build = 0;
  VoidCallback? _pending;
  String? _pushedFor;
  late final Session _s = context.session;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _s.addListener(_onSession);
    _loadApp();
    _poll = Timer.periodic(const Duration(seconds: 45), (_) => _checkNotifications());
    context.read<PushService>().start((d) => _whenReady((c) => openNotification(c, '${d['type'] ?? ''}', d)));
    if (!kIsWeb) _links = AppLinks().uriLinkStream.listen(_onLink, onError: (_) {});
  }

  Future<void> _loadApp() async {
    try {
      _build = int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
      final v = await _s.repo.appSettings();
      if (mounted) setState(() => _app = v);
    } catch (_) {/* offline: keep going with what we have */}
  }

  void _onLink(Uri u) {
    final id = bookIdFromLink(u);
    if (id != null) _whenReady((c) => push(c, BookByIdPage(id)));
  }

  void _whenReady(void Function(BuildContext) go) {
    _pending = () => go(navigatorKey.currentContext!);
    _flush();
  }

  void _flush() {
    if (_s.account == null || _pending == null) return;
    final p = _pending!;
    _pending = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => p());
  }

  void _onSession() {
    _flush();
    final id = _s.account?.id;
    if (id != null && id != _pushedFor) context.read<PushService>().sync();
    if (id == null && _pushedFor != null) navigatorKey.currentState?.popUntil((r) => r.isFirst);
    _pushedFor = id;
  }

  /// Keeps the badge current while the app is open, and says so when something arrives.
  Future<void> _checkNotifications() async {
    final phase = WidgetsBinding.instance.lifecycleState;
    if (_s.account == null || (phase != null && phase != AppLifecycleState.resumed)) return;
    final arrived = await _s.refreshUnread(), c = navigatorKey.currentContext;
    if (!arrived || c == null || !c.mounted) return;
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(c.t('new_notification')), action: SnackBarAction(label: c.t('open'), onPressed: () => navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => const NotificationsPage())))));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !_s.signedIn) return;
    _loadApp();
    _checkNotifications();
    _s.repo.flushProgress().ignore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _s.removeListener(_onSession);
    _links?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final min = ((_app['min_version'] as Map?)?['android'] as num?)?.toInt() ?? 1, maintenance = _app['maintenance'] as Map?;
    if (!kIsWeb && _build > 0 && _build < min) {
      return Scaffold(body: StateMessage(icon: Icons.system_update_rounded, title: context.t('update_required'), body: context.t('update_required_body'), action: context.t('update'), onAction: () => launchUrl(Uri.parse('https://play.google.com/store/apps/details?id=${AppConfig.scheme}'), mode: LaunchMode.externalApplication)));
    }
    if (s.signedIn && s.recovering) return const NewPasswordPage();
    if (!s.signedIn) return const AuthPage();
    if (s.account == null) {
      if (s.error == null) return const Scaffold(body: Center(child: BrandMark(size: 96)));
      return Scaffold(body: Column(children: [Expanded(child: StateMessage.error(context, s.error!, s.refresh)), SafeArea(child: TextButton(onPressed: s.signOut, child: Text(context.t('sign_out'))))]));
    }
    if (maintenance?['enabled'] == true && !s.account!.isAdmin) {
      final m = '${maintenance!['message'] ?? ''}';
      return Scaffold(body: StateMessage(icon: Icons.handyman_outlined, title: context.t('maintenance_title'), body: m.isEmpty ? context.t('maintenance_body') : m, action: context.t('retry'), onAction: _loadApp));
    }
    return Shell(key: ValueKey(s.account!.id));
  }
}

/// Accepts `com.kawn.library://book/ID` and `https://BACKEND/b/ID`.
String? bookIdFromLink(Uri u) {
  final id = u.scheme == AppConfig.scheme && u.host == 'book' ? u.pathSegments.firstOrNull : u.pathSegments.length == 2 && u.pathSegments.first == 'b' ? u.pathSegments[1] : null;
  return id != null && RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id) ? id : null;
}
