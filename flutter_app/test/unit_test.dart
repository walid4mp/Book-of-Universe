import 'dart:convert';
import 'dart:io';
import 'dart:ui' show TextDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kawn_library/core/widgets.dart';
import 'package:kawn_library/core/app_config.dart';
import 'package:kawn_library/core/strings.dart';
import 'package:kawn_library/data/api.dart';
import 'package:kawn_library/features/account/account_page.dart' show imageType;
import 'package:kawn_library/features/ai/ai_widgets.dart';
import 'package:kawn_library/features/ai/assistant_page.dart';
import 'package:kawn_library/features/reader/reader_common.dart';
import 'package:kawn_library/features/reader/text_reader.dart';
import 'package:kawn_library/main.dart' show bookIdFromLink;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'helpers.dart';

void main() {
  group('translations', () {
    final source = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart') && !f.path.endsWith('strings.dart')).map((f) => f.readAsStringSync()).join('\n');
    test('every key used in the code exists', () {
      final missing = <String>{};
      // Every literal inside a t(...) call, including both sides of conditionals.
      for (final m in RegExp(r"\bt\(([^()]*(?:\([^()]*\)[^()]*)*)\)").allMatches(source)) {
        for (final k in RegExp(r"(?<![=!]= )'([a-z][A-Za-z0-9_]*)'(?!\s*[:\]])").allMatches(m[1]!.split('{').first)) {
          if (!Strings.has(k[1]!)) missing.add(k[1]!);
        }
      }
      missing.removeAll({'admin_grant', 'text', 'pdf', 'year'}); // compared values, not keys
      expect(missing, isEmpty);
    });
    test('dynamic families are complete', () {
      const families = {
        'tool_': [...writerTools, ...committeeTools, ...readerTools], 'status_': ['draft', 'submitted', 'under_review', 'revision_required', 'approved', 'published', 'rejected'], 'sub_': ['pending', 'active', 'grace_period', 'canceled', 'expired', 'revoked'],
        'role_': ['reader', 'writer', 'committee', 'admin'], 'rights_': ['all_rights_reserved', 'licensed', 'creative_commons', 'public_domain'], 'n_': ['new_book', 'recommendation', 'review_approve', 'review_reject', 'review_revision_required', 'subscription_expiring', 'subscription_expired'],
        'reason_': ['copyright', 'offensive', 'spam', 'wrong_info', 'other'], 'target_': ['book', 'review', 'user', 'post', 'comment', 'message', 'ai'], 'push_': ['unavailable', 'off', 'on', 'denied'], 'svc_': ['ai', 'aiFallback', 'push', 'billing', 'playWebhook'], 'decision_': ['approve', 'reject', 'revision_required'],
        'sort_': ['relevance', 'newest', 'popular', 'rating', 'title'], 'f_': ['name', 'bio', 'name_ar', 'name_fr', 'name_en', 'slug', 'sort_order', 'is_active'], 'theme_': ['paper', 'sepia', 'night'], 'mode_': ['system', 'light', 'dark'], 'ustatus_': ['active', 'suspended', 'banned'], 'rstatus_': ['open', 'reviewing', 'resolved', 'dismissed'],
      };
      for (final f in families.entries) {
        for (final v in f.value) {
          expect(Strings.has('${f.key}$v'), isTrue, reason: '${f.key}$v');
          if (f.key == 'tool_') expect(Strings.has('tool_${v}_d'), isTrue, reason: 'tool_${v}_d');
        }
      }
    });
    test('every backend error code has a message', () {
      final src = Directory('../backend/src').listSync().whereType<File>().map((f) => f.readAsStringSync()).join();
      const internal = {'not_found', 'invalid_book', 'invalid_action', 'invalid_question', 'invalid_count', 'invalid_history', 'invalid_settings', 'invalid_frequency', 'invalid_ai_limit', 'invalid_purchase', 'bad_json', 'invalid_json', 'bad_record', 'bad_message', 'unknown_task', 'confirmation_required', 'auth_provider_unavailable', 'auth_unavailable', 'fcm_not_configured'};
      final codes = RegExp(r"fail\(\d+, '([a-z_]+)'").allMatches(src).map((m) => m[1]!).toSet().difference(internal);
      expect(codes.length, greaterThan(20));
      expect(codes.where((c) => !Strings.has('err_$c')), isEmpty);
    });
    test('languages carry the same placeholders and no empty text', () {
      Set<String> holes(String s) => RegExp(r'\{\w+\}').allMatches(s).map((m) => m[0]!).toSet();
      for (final e in Strings.all.entries) {
        final (ar, fr, en) = e.value;
        expect([ar, fr, en].every((s) => s.isNotEmpty), isTrue, reason: e.key);
        expect(holes(fr), holes(ar), reason: e.key);
        expect(holes(en), holes(ar), reason: e.key);
      }
    });
    test('parameters are filled in', () => expect(Strings.get('en', 'quiz_score', {'n': '3', 'total': '5'}), 'You got 3 of 5'));
  });

  group('reader text', () {
    test('paragraph offsets point back into the chapter', () {
      final text = 'سطر أول\n\n${'جملة طويلة هنا. ' * 400}\nسطر أخير';
      final ps = splitParagraphs(text);
      expect(ps.length, greaterThan(4));
      for (final p in ps) {
        expect(text.substring(p.start, p.start + p.text.length), p.text);
        expect(p.text.length, lessThanOrEqualTo(1800));
      }
      expect(ps.map((p) => p.text).join().replaceAll(RegExp(r'\s'), ''), text.replaceAll(RegExp(r'\s'), ''));
    });
    test('a paragraph without spaces still splits', () => expect(splitParagraphs('x' * 5000).map((p) => p.text.length).reduce((a, b) => a + b), 5000));
    test('search ignores diacritics and letter variants and returns original offsets', () {
      const p = 'ذَهَبَ أَحْمَدُ إلى المدرسةِ';
      final h = findInParagraphs([p], 'احمد').single;
      expect(p.substring(h.start, h.end), 'أَحْمَد');
      expect(findInParagraphs([p], 'المدرسه'), hasLength(1));
      expect(findInParagraphs(['Le Livre'], 'livre'), hasLength(1));
      expect(findInParagraphs([p], '   '), isEmpty);
    });
  });

  test('proofreading JSON is parsed, prose is left alone', () {
    expect(parseCorrections('```json\n[{"original":"هاذا","suggestion":"هذا","reason":"إملاء"}]\n```')!.single.suggestion, 'هذا');
    expect(parseCorrections('نص عادي'), isNull);
    expect(parseCorrections('[غير صالح]'), isNull);
  });
  test('tools follow the account roles', () {
    expect(toolsFor({'reader'}), readerTools);
    expect(toolsFor({'reader', 'writer'}), contains('continue'));
    expect(toolsFor({'reader', 'committee'}), isNot(contains('continue')));
    expect(toolsFor({'admin'}), hasLength(16));
  });
  test('links open only well-formed book ids', () {
    expect(bookIdFromLink(Uri.parse('com.kawn.library://book/$bookId')), bookId);
    expect(AppConfig.legalUrl('privacy', 'ar'), 'https://whsto.com/apps/kawn-library/privacy/');
    expect(AppConfig.legalUrl('delete-account', 'fr'), 'https://whsto.com/fr/apps/kawn-library/delete-account/');
    expect(bookIdFromLink(Uri.parse('https://kawn-library-api.onrender.com/b/$bookId')), bookId);
    expect(bookIdFromLink(Uri.parse('com.kawn.library://login-callback?code=1')), isNull);
    expect(bookIdFromLink(Uri.parse('https://x/b/../../etc')), isNull);
  });
  test('images are recognised by content', () {
    expect(imageType([0xFF, 0xD8, 0xFF, 0xE0])!.$2, 'image/jpeg');
    expect(imageType(utf8.encode('<svg onload=alert(1)>')), isNull);
  });

  test('server errors become stable codes', () async {
    Future<Object> fail(int status, String body) async {
      try {
        await Api(token: () => null, client: MockClient((_) async => http.Response(body, status)), baseUrl: 'http://x').call('GET', '/');
      } catch (e) {
        return e;
      }
      return 'no error';
    }

    expect(errorKey(await fail(429, '{"error":"ai_quota_exceeded","quota":10}')), 'err_ai_quota_exceeded');
    expect(errorKey(await fail(502, '<html>bad gateway</html>')), 'err_server_unavailable');
    expect(errorKey(await fail(418, '{"error":"something_new"}')), 'err_generic');
    expect(errorKey(const SocketException('x')), 'err_offline');
    expect(errorKey(const AuthException('x', code: 'invalid_credentials')), 'err_auth_invalid_credentials');
    expect(errorKey(const PostgrestException(message: 'x', code: '42501')), 'err_forbidden');
  });

  test('progress saved offline is queued and sent later', () async {
    var online = false;
    final env = await testEnv(routes: {'save_progress': (_) => online ? null : throw const SocketException('down')});
    await env.repo.saveProgress(bookId, chapterId: chapter1, offset: 120, percent: 30);
    expect(env.repo.pendingProgress(bookId)!['p_offset'], 120);
    online = true;
    await env.repo.flushProgress();
    expect(env.repo.pendingProgress(bookId), isNull);
  });

  test('premium comes from the server and ads never show to premium readers', () async {
    final free = await testEnv(), paid = await testEnv(premium: true);
    await free.session.refreshEntitlement();
    await paid.session.refreshEntitlement();
    expect([free.session.isPremium, free.session.showAds], [false, true]);
    expect([paid.session.isPremium, paid.session.showAds], [true, false]);
  });

  test('text keeps its own direction in any interface language', () {
    expect(directionOf('«تجد سلمى رسالة.»'), TextDirection.rtl);
    expect(directionOf('12. Été à Alger'), TextDirection.ltr);
    expect(directionOf(''), TextDirection.ltr);
  });
}
