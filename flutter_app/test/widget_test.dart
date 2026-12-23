import 'dart:convert';
import 'dart:io' show SocketException;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kawn_library/core/settings.dart';
import 'package:kawn_library/core/ui.dart';
import 'package:kawn_library/core/widgets.dart';
import 'package:kawn_library/data/models.dart';
import 'package:kawn_library/features/account/account_page.dart';
import 'package:kawn_library/features/admin/admin_catalog.dart';
import 'package:kawn_library/features/admin/admin_page.dart';
import 'package:kawn_library/features/admin/admin_people.dart';
import 'package:kawn_library/features/admin/admin_system.dart';
import 'package:kawn_library/features/ai/ai_widgets.dart';
import 'package:kawn_library/features/ai/assistant_page.dart';
import 'package:kawn_library/features/auth/auth_page.dart';
import 'package:kawn_library/features/billing/subscription_page.dart';
import 'package:kawn_library/features/book/book_page.dart';
import 'package:kawn_library/features/explore/explore_page.dart';
import 'package:kawn_library/features/home/home_page.dart';
import 'package:kawn_library/features/notifications/notifications_page.dart';
import 'package:kawn_library/features/reader/text_reader.dart';
import 'package:kawn_library/features/review/committee_page.dart';
import 'package:kawn_library/features/shell/shell.dart';
import 'package:kawn_library/features/writing/book_editor.dart';
import 'package:kawn_library/features/writing/studio_page.dart';
import 'package:kawn_library/main.dart';
import 'helpers.dart';

void size(WidgetTester t, Size s, {double text = 1}) {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
}

void main() {
  setUpAll(loadFonts);

  // Any overflow, missing translation or build error fails these.
  final pages = <String, Widget Function()>{
    'shell': () => const Shell(), 'book': () => BookPage(book: Book.fromJson(bookJson(download: true))), 'reader': () => TextReader(book: Book.fromJson(bookJson())), 'assistant': () => const AssistantPage(), 'account': () => const AccountPage(), 'settings': () => const SettingsPage(),
    'security': () => const SecurityPage(), 'blocked': () => const BlockedPage(), 'activity': () => const ActivityPage(), 'subscription': () => const SubscriptionPage(), 'billing history': () => const BillingHistoryPage(), 'notifications': () => const NotificationsPage(), 'studio': () => const StudioPage(),
    'book editor': () => BookEditor(book: Book.fromJson(bookJson()), admin: true), 'committee': () => const CommitteePage(), 'admin': () => const AdminPage(), 'admin books': () => const AdminBooksPage(), 'admin categories': () => const AdminCategoriesPage(), 'admin authors': () => const AdminAuthorsPage(),
    'admin users': () => const AdminUsersPage(), 'admin subscriptions': () => const AdminSubscriptionsPage(), 'admin reports': () => const AdminReportsPage(), 'admin notify': () => const AdminNotifyPage(), 'admin ads': () => const AdminMonetizationPage(), 'admin settings': () => const AdminSettingsPage(), 'admin audit': () => const AdminAuditPage(),
  };
  const variants = [('ar', Size(360, 720), 1.0), ('fr', Size(320, 640), 1.5), ('en', Size(1100, 800), 1.0)];
  for (final p in pages.entries) {
    for (final v in variants) {
      testWidgets('${p.key} renders in ${v.$1} at ${v.$2.width.toInt()}px, text x${v.$3}', (t) async {
        size(t, v.$2, text: v.$3);
        final env = (await t.runAsync(() => testEnv(lang: v.$1, roles: const ['reader', 'writer', 'committee', 'admin'])))!;
        await t.pumpWidget(env.wrap(p.value()));
        await settle(t);
        if (p.key == 'subscription') await t.pump(const Duration(seconds: 9));
        await settle(t, 3);
        expect(find.byType(ListSkeleton), findsNothing);
        expect(find.byType(StateMessage).evaluate().map((e) => (e.widget as StateMessage).icon), isNot(contains(Icons.error_outline_rounded)));
        final scroll = find.byWidgetPredicate((w) => w is Scrollable && axisDirectionToAxis(w.axisDirection) == Axis.vertical);
        if (scroll.evaluate().isNotEmpty) {
          for (var i = 0; i < 4; i++) {
            await t.drag(scroll.first, const Offset(0, -500), warnIfMissed: false);
            await settle(t, 3);
          }
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 3));
      });
    }
  }

  testWidgets('language switch flips direction and text at once', (t) async {
    size(t, const Size(400, 800));
    final env = (await t.runAsync(testEnv))!;
    await t.pumpWidget(env.wrap(const SettingsPage()));
    await settle(t);
    expect(Directionality.of(t.element(find.byType(ListView))), TextDirection.rtl);
    await t.tap(find.text('Français'));
    await settle(t);
    expect(Directionality.of(t.element(find.byType(ListView))), TextDirection.ltr);
    expect(find.text('Réglages'), findsOneWidget);
    expect(AppSettings(env.prefs).lang, 'fr');
  });

  testWidgets('admin entry is hidden from readers', (t) async {
    size(t, const Size(400, 1400));
    final env = (await t.runAsync(testEnv))!;
    await t.pumpWidget(env.wrap(const AccountPage()));
    await settle(t);
    expect(find.text('لوحة الإدارة'), findsNothing);
    expect(find.text('انشر أعمالك'), findsOneWidget);
  });

  testWidgets('sign-in validates, reports wrong credentials, and sign-up asks to confirm the e-mail', (t) async {
    size(t, const Size(400, 1000));
    final env = (await t.runAsync(() => testEnv(signedIn: false, routes: {
          '/auth/v1/token': (_) => http.Response(jsonEncode({'code': 400, 'error_code': 'invalid_credentials', 'msg': 'Invalid'}), 400),
          '/auth/v1/signup': (r) => {'id': uid, 'aud': 'authenticated', 'email': 'a@b.co', 'app_metadata': <String, dynamic>{}, 'user_metadata': jsonDecode(r.body)['data'], 'created_at': '2026-01-01T00:00:00Z'},
        })))!;
    await t.pumpWidget(env.wrap(const AuthPage()));
    await settle(t);
    await t.tap(find.widgetWithText(FilledButton, 'تسجيل الدخول'));
    await settle(t);
    expect(find.text('أدخل بريداً صحيحاً'), findsOneWidget);
    await t.enterText(find.byType(TextFormField).at(0), 'a@b.co');
    await t.enterText(find.byType(TextFormField).at(1), 'wrong');
    await t.tap(find.widgetWithText(FilledButton, 'تسجيل الدخول'));
    await settle(t);
    expect(find.text('البريد أو كلمة المرور غير صحيحة.'), findsOneWidget);
    await t.tap(find.text('ليس لديك حساب؟ أنشئ حساباً'));
    await settle(t);
    await t.enterText(find.byType(TextFormField).at(0), 'سارة');
    await t.enterText(find.byType(TextFormField).at(1), 'a@b.co');
    await t.enterText(find.byType(TextFormField).at(2), 'long-password');
    await t.tap(find.widgetWithText(FilledButton, 'إنشاء حساب'));
    await settle(t);
    expect(find.text('تحقّق من بريدك'), findsOneWidget);
  });

  testWidgets('a reader can report and block a reviewer, and unblock from Security', (t) async {
    size(t, const Size(400, 1600));
    final blocks = <Map<String, dynamic>>[];
    final env = (await t.runAsync(() => testEnv(routes: {
          'GET http://test.local/rest/v1/blocks': (_) => blocks, 'POST http://test.local/rest/v1/blocks': (r) {
            blocks.add({'blocked_id': jsonDecode(r.body)['blocked_id'], 'profiles': {'display_name': 'سارة', 'avatar_url': null}});
            return null;
          }, 'DELETE http://test.local/rest/v1/blocks': (_) {
            blocks.clear();
            return null;
          }, 'POST http://test.local/rest/v1/reports': (_) => null,
        })))!;
    await t.pumpWidget(env.wrap(BookPage(book: Book.fromJson(bookJson()))));
    await settle(t);
    Future<void> menu(String item) async {
      final more = find.descendant(of: find.byType(Reviews), matching: find.byType(PopupMenuButton<String>));
      await t.ensureVisible(more);
      await settle(t, 3);
      await t.tap(more);
      await settle(t);
      await t.tap(find.text(item));
      await settle(t);
    }

    expect(find.text('كتاب جميل'), findsOneWidget);
    await menu('الإبلاغ عن الشخص');
    await t.tap(find.text('إرسال'));
    await settle(t);
    final report = jsonDecode(env.log.lastWhere((r) => r.method == 'POST' && r.url.path.endsWith('/reports')).body);
    expect((report['target_type'], report['target_id'], report['reason']), ('user', 'x', 'copyright: «سارة»'));
    await menu('حظر');
    expect(find.text('حظر سارة؟'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'حظر'));
    await settle(t);
    expect(find.text('كتاب جميل'), findsNothing);
    expect(env.repo.blocked, {'x'});
    await t.pumpWidget(env.wrap(const BlockedPage()));
    await settle(t);
    await t.tap(find.text('إلغاء الحظر'));
    await settle(t);
    expect(find.text('لم تحظر أحداً'), findsOneWidget);
    expect(env.repo.blocked, isEmpty);
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('books of a blocked writer leave Home and search, but library authors stay', (t) async {
    size(t, const Size(400, 1600));
    final env = (await t.runAsync(() => testEnv(routes: {'rest/v1/blocks': (_) => [{'blocked_id': uid, 'profiles': null}]})))!;
    await t.runAsync(env.repo.blockedPeople);
    expect(env.repo.hides(Book.fromJson(bookJson())), isTrue);
    expect(env.repo.hides(Book.fromJson({...bookJson(), 'catalog_author_id': 'a1'})), isFalse);
    await t.pumpWidget(env.wrap(HomePage(onExplore: (_, {focus = false}) {})));
    await settle(t);
    expect(find.byType(BookShelf), findsNothing);
    await t.pumpWidget(env.wrap(ExplorePage(controller: ExploreController())));
    await settle(t);
    expect(find.byType(BookTile), findsNothing);
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('reader saves its place, bookmarks, and searches without diacritics', (t) async {
    size(t, const Size(400, 800));
    final env = (await t.runAsync(testEnv))!;
    await t.pumpWidget(env.wrap(TextReader(book: Book.fromJson(bookJson()))));
    await settle(t);
    expect(find.text('البداية'), findsOneWidget);
    await t.drag(find.textContaining('رقم 1 '), const Offset(0, -900));
    await settle(t);
    await t.pump(const Duration(seconds: 3));
    final saved = env.log.lastWhere((r) => r.url.path.endsWith('save_progress'));
    expect(jsonDecode(saved.body)['p_offset'], greaterThan(0));
    expect(jsonDecode(saved.body)['p_percent'], inInclusiveRange(1, 50));
    await t.tap(find.byTooltip('إضافة إشارة'));
    await settle(t);
    expect(env.log.any((r) => r.method == 'POST' && r.url.path.endsWith('/bookmarks')), isTrue);
    await t.tap(find.byTooltip('بحث داخل الكتاب'));
    await settle(t);
    await t.enterText(find.byType(TextField), 'الفقرة رقم 33');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await settle(t);
    expect(find.text('1/1'), findsOneWidget);
    expect(find.textContaining('رقم 33 ', findRichText: true), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('copy is offered only when the rights holder allows it', (t) async {
    size(t, const Size(400, 800));
    for (final allow in [false, true]) {
      final env = (await t.runAsync(testEnv))!;
      await t.pumpWidget(env.wrap(TextReader(key: ValueKey(allow), book: Book.fromJson(bookJson(copy: allow)))));
      await settle(t);
      await t.longPress(find.textContaining('رقم 1 ', findRichText: true));
      await settle(t);
      expect(find.text('نسخ الفقرة'), allow ? findsOneWidget : findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    }
  });

  testWidgets('a premium book is locked for free readers and offers the preview', (t) async {
    size(t, const Size(400, 1600));
    final env = (await t.runAsync(() => testEnv(routes: {'can_read_book': (_) => false})))!;
    await t.pumpWidget(env.wrap(BookPage(book: Book.fromJson(bookJson(free: false, download: true)))));
    await settle(t);
    expect(find.text('افتح الكتاب مع Premium'), findsOneWidget);
    expect(find.text('اقرأ الفصل الأول مجاناً'), findsOneWidget);
    expect(find.text('تنزيل'), findsNothing);
  });

  testWidgets('nothing is offered for sale until Google Play has the plans', (t) async {
    size(t, const Size(400, 1800));
    final env = (await t.runAsync(testEnv))!;
    await t.pumpWidget(env.wrap(const SubscriptionPage()));
    await settle(t);
    await t.pump(const Duration(seconds: 9));
    await settle(t);
    expect(find.widgetWithText(FilledButton, 'اشترك'), findsNothing);
    expect(find.text('لا توجد اشتراكات معروضة الآن'), findsOneWidget);
    expect(find.text('استعادة المشتريات'), findsOneWidget);
    await t.pumpWidget(env.wrap(HomePage(onExplore: (_, {focus = false}) {})));
    await settle(t);
    expect(find.byType(PremiumPrompt, skipOffstage: false), findsNothing);
  });

  testWidgets('plans can be bought with their Play price once the store has them', (t) async {
    size(t, const Size(400, 1800));
    final env = (await t.runAsync(() => testEnv(store: true)))!;
    await t.runAsync(env.session.refreshEntitlement);
    expect(env.session.canSubscribe, isTrue);
    await t.pumpWidget(env.wrap(const SubscriptionPage()));
    await settle(t);
    final buttons = t.widgetList<FilledButton>(find.widgetWithText(FilledButton, 'اشترك'));
    expect(buttons, hasLength(2));
    expect(buttons.every((b) => b.onPressed != null), isTrue);
    expect(find.textContaining('4.99 €'), findsNWidgets(2));
  });

  testWidgets('chat shows the answer, and the plans when the quota is used up', (t) async {
    size(t, const Size(400, 900));
    var quota = false;
    final env = (await t.runAsync(() => testEnv(store: true, routes: {'/ai/assistant': (_) => quota ? http.Response('{"error":"ai_quota_exceeded"}', 429) : {'result': 'إجابة **واضحة**'}})))!;
    await t.runAsync(env.session.refreshEntitlement);
    await t.pumpWidget(env.wrap(const AssistantPage()));
    await settle(t);
    await t.enterText(find.byType(TextField), 'سؤال');
    await t.tap(find.byTooltip('إرسال'));
    await settle(t);
    expect(find.textContaining('إجابة واضحة', findRichText: true), findsWidgets);
    quota = true;
    await t.enterText(find.byType(TextField), 'سؤال آخر');
    await t.tap(find.byTooltip('إرسال'));
    await settle(t);
    expect(find.text('عرض الخطط'), findsOneWidget);
  });

  testWidgets('quiz marks answers and gives a score', (t) async {
    size(t, const Size(400, 1200));
    final env = (await t.runAsync(testEnv))!;
    await t.pumpWidget(env.wrap(QuizPage(title: 'كتاب', load: () async => [for (var i = 0; i < 2; i++) QuizQuestion.fromJson({'question': 'س$i', 'options': ['أ$i', 'ب$i', 'ج$i', 'د$i'], 'answer': 1, 'explanation': ''})])));
    await settle(t);
    await t.tap(find.text('ب0'));
    await t.tap(find.text('أ1'));
    await settle(t);
    expect(find.text('أجبت عن 1 من 2'), findsOneWidget);
  });

  testWidgets('home keeps working offline from the saved copy', (t) async {
    size(t, const Size(400, 900));
    var online = true;
    final good = (await t.runAsync(testEnv))!;
    final feed = (await t.runAsync(() => good.repo.db.rpc<dynamic>('home_feed')))!;
    final env = (await t.runAsync(() => testEnv(routes: {'home_feed': (_) => online ? feed : throw const SocketException('down')})))!;
    await t.runAsync(env.repo.home);
    online = false;
    await t.pumpWidget(env.wrap(HomePage(onExplore: (_, {focus = false}) {})));
    await settle(t);
    expect(find.textContaining('آخر نسخة محفوظة'), findsOneWidget);
    expect(find.text('كتاب مميز'), findsWidgets);
  });

  testWidgets('a notification arriving while the app is open is announced and opens', (t) async {
    size(t, const Size(400, 900));
    for (final n in ['com.llfbandit.app_links/events', 'com.llfbandit.app_links/messages']) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel(n), (_) async => null);
    }
    var unread = 0;
    final env = (await t.runAsync(() => testEnv(roles: ['reader', 'admin'], routes: {
          'unread_notifications': (_) => unread,
          'my_notifications': (_) => [{'id': 'n1', 'type': 'new_submission', 'title': 'رواية', 'body': '', 'data': {'book_id': bookId}, 'is_read': false, 'created_at': '2026-01-01T00:00:00Z'}],
        })))!;
    await t.runAsync(env.session.refresh);
    await t.pumpWidget(env.wrap(const AppGate(), nav: navigatorKey));
    await settle(t);
    await t.pump(const Duration(seconds: 46));
    await settle(t);
    expect(find.text('لديك إشعار جديد'), findsNothing);
    unread = 1;
    await t.pump(const Duration(seconds: 46));
    await settle(t);
    expect(find.text('لديك إشعار جديد'), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(SnackBar), matching: find.text('فتح')));
    await settle(t);
    expect(find.text('عمل جديد ينتظر المراجعة'), findsOneWidget);
    await t.tap(find.text('عمل جديد ينتظر المراجعة'));
    await settle(t);
    expect(find.byType(CommitteePage), findsOneWidget);
  });

  testWidgets('an AI answer can be reported, with its text attached', (t) async {
    size(t, const Size(400, 900));
    Map<String, dynamic>? sent;
    final env = (await t.runAsync(() => testEnv(routes: {'rest/v1/reports': (r) {
          sent = jsonDecode(r.body) as Map<String, dynamic>;
          return null;
        }})))!;
    await t.pumpWidget(env.wrap(Scaffold(body: SingleChildScrollView(child: ChatBubble((mine: false, text: 'إجابة خاطئة ${'س' * 2000}'))))));
    await settle(t);
    await t.ensureVisible(find.byTooltip('إبلاغ'));
    await t.tap(find.byTooltip('إبلاغ'));
    await settle(t);
    await t.tap(find.text('إرسال'));
    await settle(t);
    expect(sent!['target_type'], 'ai');
    expect(sent!['reason'], contains('إجابة خاطئة'));
    expect((sent!['reason'] as String).length, lessThanOrEqualTo(1000));
  });

  testWidgets('an administrator adds a category by its names alone', (t) async {
    size(t, const Size(400, 1000));
    Map<String, dynamic>? sent;
    final env = (await t.runAsync(() => testEnv(roles: ['reader', 'admin'], routes: {'rest/v1/categories': (r) {
          if (r.method == 'GET') return [categoryJson(1)];
          final b = jsonDecode(r.body);
          sent = Map<String, dynamic>.from(b is List ? b.first as Map : b as Map);
          return null;
        }})))!;
    await t.pumpWidget(env.wrap(const AdminCategoriesPage()));
    await settle(t);
    await t.tap(find.text('إضافة'));
    await settle(t);
    final fields = find.byType(TextField);
    await t.enterText(fields.at(0), 'الأطفال');
    await t.enterText(fields.at(1), 'Jeunesse');
    await t.enterText(fields.at(2), 'Children');
    await t.tap(find.text('حفظ'));
    await settle(t);
    expect(sent!['name_ar'], 'الأطفال');
    expect(sent!['slug'], startsWith('children-'));
  });
}
