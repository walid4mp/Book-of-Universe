import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:in_app_purchase/in_app_purchase.dart' show ProductDetails;
import 'package:kawn_library/core/session.dart';
import 'package:kawn_library/core/settings.dart';
import 'package:kawn_library/core/ui.dart';
import 'package:kawn_library/data/api.dart';
import 'package:kawn_library/data/downloads.dart';
import 'package:kawn_library/data/models.dart';
import 'package:kawn_library/data/repo.dart';
import 'package:kawn_library/features/billing/monetization_service.dart';
import 'package:kawn_library/features/billing/purchases.dart';
import 'package:kawn_library/features/notifications/push_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

const uid = '11111111-1111-4111-8111-111111111111', bookId = '22222222-2222-4222-8222-222222222222', chapter1 = '33333333-3333-4333-8333-333333333331', chapter2 = '33333333-3333-4333-8333-333333333332';

Json bookJson({String id = bookId, String title = 'رحلة إلى مدن بعيدة جداً في أطراف المجرة', bool free = true, String format = 'text', bool copy = false, bool download = false}) => {
      'id': id, 'title': title, 'author_id': uid, 'author_name': 'كاتب تجريبي طويل الاسم', 'description': 'وصف ' * 80, 'language': 'ar', 'status': 'published', 'is_free': free, 'format': format, 'read_count': 12, 'rating_avg': 4.5, 'rating_count': 3, 'tags': ['مغامرة'],
      'publisher': 'دار', 'rights': 'public_domain', 'allow_copy': copy, 'allow_download': download, 'category_id': 1, 'page_count': 200, 'published_at': '2026-01-01T00:00:00Z',
    };
Json accountJson({List<String> roles = const ['reader'], bool premium = false}) => {'id': uid, 'display_name': 'قارئ', 'username': null, 'bio': '', 'avatar_url': null, 'language': 'ar', 'status': 'active', 'created_at': '2026-01-01T00:00:00Z', 'roles': roles, 'is_premium': premium, 'notify_new_books': true};
Json categoryJson(int i) => {'id': i, 'slug': 'c$i', 'name_ar': 'تصنيف $i', 'name_fr': 'Catégorie $i', 'name_en': 'Category $i', 'sort_order': i, 'is_active': true};

/// A real Repo/Session on top of recorded server answers. [routes] maps "METHOD path-fragment" to a body.
class TestEnv {
  TestEnv(this.repo, this.api, this.session, this.settings, this.prefs, this.log);
  final Repo repo;
  final Api api;
  final Session session;
  final AppSettings settings;
  final SharedPreferences prefs;
  final List<http.Request> log;

  Widget wrap(Widget page, {GlobalKey<NavigatorState>? nav}) => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: settings), ChangeNotifierProvider.value(value: session), ChangeNotifierProvider(create: (_) => Purchases(session)), ChangeNotifierProvider(create: (_) => Downloads(repo, api, prefs)), ChangeNotifierProvider(create: (_) => PushService(session)),
      ],
      child: Consumer<AppSettings>(
          builder: (_, s, _) => MaterialApp(navigatorKey: nav,
              theme: kawnTheme(Brightness.light), darkTheme: kawnTheme(Brightness.dark), themeMode: s.themeMode, locale: s.locale, supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
              // ignore: deprecated_member_use
              localizationsDelegates: GlobalMaterialLocalizations.delegates, home: page)));
}

Future<TestEnv> testEnv({Map<String, Object? Function(http.Request)> routes = const {}, List<String> roles = const ['reader'], bool premium = false, bool signedIn = true, String lang = 'ar', bool store = false}) async {
  SharedPreferences.setMockInitialValues({'lang': lang});
  final prefs = await SharedPreferences.getInstance();
  final log = <http.Request>[];
  final free = [for (var i = 0; i < 5; i++) bookJson(id: '22222222-2222-4222-8222-22222222222$i', title: 'كتاب رقم $i')];
  final defaults = <String, Object? Function(http.Request)>{
    'my_account': (_) => accountJson(roles: roles, premium: premium), 'unread_notifications': (_) => 3, 'my_notifications': (_) => [{'id': 'n1', 'type': 'new_book', 'title': 'عنوان', 'body': 'كاتب', 'data': {'book_id': bookId}, 'is_read': false, 'created_at': '2026-01-01T00:00:00Z'}],
    'home_feed': (_) => {for (final k in ['recommended', 'most_read', 'newest', 'top_rated', 'free']) k: free, 'featured': free, 'premium': [bookJson(free: false)], 'continue': [{'book': bookJson(), 'progress': {'book_id': bookId, 'percent': 42, 'updated_at': '2026-01-01T00:00:00Z'}}], 'categories': [for (var i = 1; i < 6; i++) categoryJson(i)]},
    'search_books': (_) => free, 'can_read_book': (_) => true, 'reading_stats': (_) => {'started': 3, 'finished': 1, 'favorites': 2, 'notes': 4, 'days_30': 9},
    'book_chapters': (_) => [{'id': chapter1, 'position': 1, 'title': 'البداية', 'word_count': 400, 'is_locked': false}, {'id': chapter2, 'position': 2, 'title': 'النهاية', 'word_count': 400, 'is_locked': !premium && roles.length == 1}],
    'rest/v1/chapters': (_) => {'content': [for (var i = 0; i < 40; i++) 'الفَقْرَةُ رقم $i وفيها كلامٌ عن المدينةِ القديمة والنجوم.'].join('\n')},
    'rest/v1/books': (r) => _single(r) ? bookJson() : [bookJson()], 'rest/v1/categories': (_) => [for (var i = 1; i < 6; i++) categoryJson(i)], 'rest/v1/reviews': (_) => [{'id': 'r1', 'user_id': 'x', 'rating': 4, 'body': 'كتاب جميل', 'created_at': '2026-01-01T00:00:00Z', 'is_hidden': false, 'profiles': {'display_name': 'سارة', 'avatar_url': null}}],
    'rest/v1/bookmarks': (r) => r.method == 'POST' ? {...jsonDecode(r.body) as Map, 'id': 'm1', 'created_at': '2026-01-01T00:00:00Z'} : [],
    'rest/v1/library_items': (r) => _single(r) ? null : [], 'rest/v1/reading_progress': (r) => _single(r) ? null : [{'book_id': bookId, 'percent': 42, 'updated_at': '2026-01-01T00:00:00Z', 'books': bookJson()}], 'rest/v1/follows': (_) => null, 'rest/v1/blocks': (_) => [], 'save_progress': (_) => null,
    'admin_stats': (_) => {'users': 12, 'users_30d': 3, 'active_readers_7d': 4, 'books': 9, 'books_published': 7, 'books_pending': 2, 'reads': 321, 'subscriptions_active': 1, 'reports_open': 1, 'ai_requests_30d': 44, 'revenue': [{'currency': 'DZD', 'total': 1200.5, 'last_30d': 600}], 'reads_by_day': [for (var i = 1; i < 15; i++) {'day': '2026-01-${'$i'.padLeft(2, '0')}', 'reads': i}], 'signups_by_day': [for (var i = 1; i < 15; i++) {'day': '2026-01-${'$i'.padLeft(2, '0')}', 'count': 0}], 'top_books': [bookJson()]},
    'admin_list_users': (_) => [{'id': uid, 'email': 'reader@example.com', 'display_name': 'قارئ', 'avatar_url': null, 'status': 'active', 'roles': ['reader', 'writer'], 'is_premium': true, 'created_at': '2026-01-01T00:00:00Z'}],
    'admin_list_submissions': (_) => [{'id': 's1', 'book_id': bookId, 'title': 'عمل للمراجعة', 'author_name': 'كاتب', 'status': 'submitted', 'author_note': 'ملاحظة', 'assigned_to': null, 'created_at': '2026-01-01T00:00:00Z'}],
    'rest/v1/reports': (_) => [{'id': 'p1', 'target_type': 'book', 'target_id': bookId, 'reason': 'copyright: نص', 'status': 'open', 'created_at': '2026-01-01T00:00:00Z', 'profiles': {'display_name': 'قارئ'}}],
    'rest/v1/app_settings': (_) => [{'key': 'maintenance', 'value': {'enabled': false, 'message': ''}}, {'key': 'min_version', 'value': {'android': 1}}], 'rest/v1/authors': (_) => [{'id': 'a1', 'name': 'مؤلف', 'bio': 'نبذة', 'photo_url': null}], 'rest/v1/admin_audit_log': (_) => [{'id': 1, 'action': 'update', 'target_type': 'books', 'target_id': bookId, 'created_at': '2026-01-01T00:00:00Z', 'profiles': {'display_name': 'مدير'}}],
    'rest/v1/user_subscriptions': (_) => [{'id': 'u1', 'plan_id': 'plus_monthly', 'provider': 'admin_grant', 'status': 'active', 'started_at': '2026-01-01T00:00:00Z', 'expires_at': '2027-01-01T00:00:00Z', 'auto_renewing': false, 'subscription_plans': {'name_ar': 'KAWN Plus', 'name_fr': 'KAWN Plus', 'name_en': 'KAWN Plus'}, 'profiles': {'display_name': 'قارئ'}}],
    'rest/v1/subscription_payments': (_) => [{'order_id': 'GPA.1234-5678', 'amount_micros': 4990000, 'currency': 'EUR', 'paid_at': '2026-01-01T00:00:00Z', 'is_test': true}],
    '/monetization/config': (_) => {'settings': {'ads_enabled': true, 'banner_ads_enabled': true, 'free_ai_daily_limit': 10}, 'plans': [for (final p in [('free', 'month', 30, false), ('plus_monthly', 'month', 1000, true), ('pro_monthly', 'month', 5000, true), ('plus_yearly', 'year', 1000, true)]) {'id': p.$1, 'name_ar': 'KAWN ${p.$1}', 'name_fr': 'KAWN', 'name_en': 'KAWN', 'billing_period': p.$2, 'ai_monthly_limit': p.$3, 'removes_ads': p.$4, 'google_play_product_id': p.$1 == 'free' ? null : 'kawn_${p.$1}'}]},
    '/billing/me': (_) => {'isPremium': premium, 'removesAds': premium, 'plan': null, 'subscription': null}, '/admin/monetization/settings': (_) => {'settings': {'ads_enabled': true, 'banner_ads_enabled': true, 'free_ai_daily_limit': 10}}, '/admin/health': (_) => {'ai': true, 'push': false},
  };
  Future<http.Response> handler(http.Request r) async {
    log.add(r);
    final all = {...defaults, ...routes};
    // Longest fragment wins so '/ai/book' beats a shorter match.
    final key = (all.keys.where((k) => '${r.method} ${r.url}'.contains(k)).toList()..sort((a, b) => b.length - a.length)).firstOrNull;
    if (key == null) return http.Response(jsonEncode({'message': 'no route ${r.url}'}), 404, request: r, headers: _json);
    final v = all[key]!(r);
    if (v is http.Response) return http.Response.bytes(v.bodyBytes, v.statusCode, request: r, headers: _json);
    return http.Response.bytes(utf8.encode(jsonEncode(v is Map && r.url.path.contains('/rest/v1/') && !r.url.path.contains('/rpc/') && !_single(r) ? [v] : v)), 200, request: r, headers: _json);
  }

  final db = SupabaseClient('http://test.local', 'key', httpClient: MockClient(handler), authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit));
  if (signedIn) {
    String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final exp = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
    await db.auth.recoverSession(jsonEncode({'access_token': '${part({'alg': 'HS256'})}.${part({'sub': uid, 'exp': exp})}.x', 'token_type': 'bearer', 'refresh_token': 'r', 'expires_in': 86400, 'expires_at': exp, 'user': {'id': uid, 'aud': 'authenticated', 'email': 'reader@example.com', 'app_metadata': <String, dynamic>{}, 'user_metadata': <String, dynamic>{}, 'created_at': '2026-01-01T00:00:00Z', 'email_confirmed_at': '2026-01-01T00:00:00Z'}}));
  }
  final repo = Repo(db, prefs), api = Api(token: () => 'token', client: MockClient(handler), baseUrl: 'http://backend.local');
  final session = Session(repo, api, TestStore(api, store));
  if (signedIn) await session.refresh();
  return TestEnv(repo, api, session, AppSettings(prefs), prefs, log);
}

/// Google Play selling every plan, or none.
class TestStore extends MonetizationService {
  TestStore(Api api, this.open) : super(api, () => uid);
  final bool open;
  @override
  Future<Map<String, ProductDetails>> products(Set<String> ids) async => {if (open) for (final id in ids) id: ProductDetails(id: id, title: id, description: '', price: '4.99 €', rawPrice: 4.99, currencyCode: 'EUR')};
}

const _json = {'content-type': 'application/json; charset=utf-8'};
bool _single(http.Request r) => (r.headers['accept'] ?? r.headers['Accept'] ?? '').contains('vnd.pgrst.object') || r.url.queryParameters['id']?.startsWith('eq.') == true && r.method == 'GET' || r.url.queryParameters['limit'] == '2';

Future<void> loadFonts() async {
  for (final (family, files) in const [('Plex', ['IBMPlexSansArabic-Regular', 'IBMPlexSansArabic-SemiBold']), ('Kufi', ['ReemKufi']), ('Amiri', ['Amiri-Regular'])]) {
    final l = FontLoader(family);
    for (final f in files) {
      l.addFont(rootBundle.load('assets/fonts/$f.ttf'));
    }
    await l.load();
  }
}

/// pumpAndSettle would never finish while a skeleton or progress ring is on screen.
Future<void> settle(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    // Large answers are decoded in a real isolate, which fake time does not advance.
    if (i < 5) await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 60));
  }
}
