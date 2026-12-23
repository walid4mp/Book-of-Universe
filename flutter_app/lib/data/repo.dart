import 'dart:convert';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/errors.dart';
import 'models.dart';

/// All database access. Permissions are enforced by RLS and server functions, not here.
class Repo {
  Repo(this.db, this.prefs);
  final SupabaseClient db;
  final SharedPreferences prefs;
  static const pageSize = 20;
  String get uid => db.auth.currentUser!.id;

  Future<T> _rpc<T>(String fn, [Json args = const {}]) async => await db.rpc(fn, params: args).timeout(const Duration(seconds: 25)) as T;
  List<T> _list<T>(Object? rows, T Function(Json) f) => [for (final r in rows as List? ?? const []) f(Json.from(r as Map))];

  Future<void> signOut({bool everywhere = false}) => db.auth.signOut(scope: everywhere ? SignOutScope.global : SignOutScope.local);

  // ---- catalogue ----
  /// Network first; falls back to the last saved copy when offline. [stale] tells the page to say so.
  Future<({HomeFeed feed, bool stale})> home() async {
    final key = 'home_$uid';
    try {
      final j = await _rpc<Map>('home_feed');
      await prefs.setString(key, jsonEncode(j));
      return (feed: HomeFeed.fromJson(Json.from(j)), stale: false);
    } catch (e) {
      final saved = prefs.getString(key);
      if (saved == null || !isOffline(e)) rethrow;
      return (feed: HomeFeed.fromJson(Json.from(jsonDecode(saved))), stale: true);
    }
  }

  Future<List<Category>> categories({bool all = false}) async {
    final rows = _list(await db.from('categories').select().order('sort_order', ascending: true), Category.fromJson);
    return all ? rows : rows.where((c) => c.isActive).toList();
  }

  Future<List<Book>> search(SearchFilter f, {int offset = 0}) async => _list(
      await _rpc('search_books', {'p_query': f.query, 'p_category': f.category, 'p_language': f.language, 'p_free': f.free, 'p_format': f.format, 'p_sort': f.sort, 'p_limit': pageSize, 'p_offset': offset}), Book.fromJson);

  Future<Book> book(String id) async {
    final row = await db.from('books').select().eq('id', id).maybeSingle();
    if (row == null) throw const AppError('book_not_found');
    return Book.fromJson(row);
  }

  Future<bool> canRead(String id) => _rpc<bool>('can_read_book', {'p_book_id': id});
  Future<List<ChapterRef>> chapters(String bookId) async => _list(await _rpc('book_chapters', {'p_book_id': bookId}), ChapterRef.fromJson);
  Future<String> chapterText(String id) async {
    final row = await db.from('chapters').select('content').eq('id', id).maybeSingle();
    if (row == null) throw const AppError('premium_required');
    return row['content'] as String? ?? '';
  }

  // ---- my library ----
  Future<({bool saved, bool favorite, Progress? progress})> myBook(String bookId) async {
    final r = await Future.wait([
      db.from('library_items').select().eq('user_id', uid).eq('book_id', bookId).maybeSingle(),
      db.from('reading_progress').select().eq('user_id', uid).eq('book_id', bookId).maybeSingle(),
    ]);
    return (saved: r[0] != null, favorite: r[0]?['is_favorite'] == true, progress: r[1] == null ? null : Progress.fromJson(r[1]!));
  }

  Future<void> setLibrary(String bookId, {required bool saved, required bool favorite}) async {
    if (!saved) {
      await db.from('library_items').delete().eq('user_id', uid).eq('book_id', bookId);
    } else {
      await db.from('library_items').upsert({'user_id': uid, 'book_id': bookId, 'is_favorite': favorite});
    }
  }

  Future<List<Book>> libraryBooks({bool favorites = false, int offset = 0}) async {
    var q = db.from('library_items').select('created_at, books(*)').eq('user_id', uid);
    if (favorites) q = q.eq('is_favorite', true);
    return _joined(await q.order('created_at').range(offset, offset + pageSize - 1)).map((r) => Book.fromJson(Json.from(r['books']))).toList();
  }

  Future<List<Shelved>> history({int offset = 0}) async => _joined(await db.from('reading_progress').select('*, books(*)').eq('user_id', uid).order('updated_at').range(offset, offset + pageSize - 1))
      .map((r) => Shelved(Book.fromJson(Json.from(r['books'])), Progress.fromJson(r))).toList();
  // A saved book may since have been withdrawn; RLS then returns null for it.
  Iterable<Json> _joined(List<dynamic> rows) => rows.map((r) => Json.from(r)).where((r) => r['books'] != null);
  Future<Json> readingStats() async => Json.from(await _rpc<Map>('reading_stats'));

  /// Saves reading position. When offline it is queued and sent on the next successful save or launch.
  Future<void> saveProgress(String bookId, {String? chapterId, int? page, int offset = 0, required double percent}) async {
    final args = {'p_book_id': bookId, 'p_chapter_id': chapterId, 'p_page': page, 'p_offset': offset, 'p_percent': percent};
    final key = 'pending_$uid';
    final pending = Json.from(jsonDecode(prefs.getString(key) ?? '{}'))..[bookId] = args;
    await prefs.setString(key, jsonEncode(pending));
    await flushProgress();
  }

  Json? pendingProgress(String bookId) => (jsonDecode(prefs.getString('pending_$uid') ?? '{}') as Map)[bookId] as Json?;

  Future<void> flushProgress() async {
    final key = 'pending_$uid';
    final pending = Json.from(jsonDecode(prefs.getString(key) ?? '{}'));
    for (final e in pending.entries) {
      try {
        await _rpc<dynamic>('save_progress', Json.from(e.value));
      } catch (err) {
        if (isOffline(err)) return;
      }
      final now = Json.from(jsonDecode(prefs.getString(key) ?? '{}'));
      if (jsonEncode(now[e.key]) == jsonEncode(e.value)) now.remove(e.key);
      await prefs.setString(key, jsonEncode(now));
    }
  }

  Future<List<Mark>> marks(String bookId) async => _list(await db.from('bookmarks').select().eq('user_id', uid).eq('book_id', bookId).order('created_at'), Mark.fromJson);
  Future<Mark> addMark(String bookId, {required String kind, String? chapterId, int? page, int offset = 0, String? note, String? text}) async => Mark.fromJson(await db
      .from('bookmarks')
      .insert({'user_id': uid, 'book_id': bookId, 'kind': kind, 'chapter_id': chapterId, 'page': page, 'char_offset': offset, 'note': note, 'highlighted_text': text})
      .select()
      .single());
  Future<void> deleteMark(String id) => db.from('bookmarks').delete().eq('id', id);

  // ---- reviews and reports ----
  Future<List<Review>> reviews(String bookId, {int offset = 0}) async =>
      _list(await db.from('reviews').select('id,user_id,rating,body,created_at,is_hidden,profiles(display_name,avatar_url)').eq('book_id', bookId).order('created_at').range(offset, offset + 9), Review.fromJson);
  Future<void> saveReview(String bookId, int rating, String body, {String? existingId}) => existingId == null
      ? db.from('reviews').insert({'book_id': bookId, 'user_id': uid, 'rating': rating, 'body': body})
      : db.from('reviews').update({'rating': rating, 'body': body}).eq('id', existingId);
  Future<void> deleteReview(String id) => db.from('reviews').delete().eq('id', id);
  Future<void> report(String type, String id, String reason) => db.from('reports').insert({'reporter_id': uid, 'target_type': type, 'target_id': id, 'reason': reason});
  Future<bool> isFollowing(String authorId) async => await db.from('follows').select('following_id').eq('follower_id', uid).eq('following_id', authorId).maybeSingle() != null;
  Future<void> setFollowing(String authorId, bool on) =>
      on ? db.from('follows').upsert({'follower_id': uid, 'following_id': authorId}) : db.from('follows').delete().eq('follower_id', uid).eq('following_id', authorId);

  // ---- blocked people ----
  String get _blockedKey => 'blocked_$uid';

  /// Kept on the phone too, so that lists stay filtered offline.
  Set<String> get blocked => (prefs.getStringList(_blockedKey) ?? const []).toSet();
  bool hides(Book b) => b.catalogAuthorId == null && blocked.contains(b.authorId);
  Future<List<Json>> blockedPeople() async {
    final rows = _list(await db.from('blocks').select('blocked_id,profiles!blocks_blocked_id_fkey(display_name,avatar_url)').eq('blocker_id', uid).order('created_at'), (j) => j);
    await prefs.setStringList(_blockedKey, [for (final r in rows) r['blocked_id'] as String]);
    return rows;
  }

  Future<void> setBlocked(String id, bool on) async {
    if (on) {
      await db.from('blocks').upsert({'blocker_id': uid, 'blocked_id': id});
    } else {
      await db.from('blocks').delete().eq('blocker_id', uid).eq('blocked_id', id);
    }
    await prefs.setStringList(_blockedKey, [...blocked.where((x) => x != id), if (on) id]);
  }

  // ---- account ----
  Future<Account> account() async {
    final j = await _rpc<Map?>('my_account');
    if (j == null) throw const AppError('unauthorized');
    return Account.fromJson(Json.from(j));
  }

  Future<void> updateProfile(Json values) => db.from('profiles').update(values).eq('id', uid);
  Future<void> becomeWriter() => _rpc<dynamic>('become_writer');
  Future<void> acceptInvite(String token) => _rpc<dynamic>('accept_committee_invite', {'p_token': token});
  Future<List<Json>> subscriptions() async =>
      _list(await db.from('user_subscriptions').select('id,plan_id,provider,status,started_at,expires_at,auto_renewing,subscription_plans(name_ar,name_fr,name_en)').eq('user_id', uid).order('created_at'), (j) => j);
  Future<List<Json>> payments() async => _list(await db.from('subscription_payments').select().eq('user_id', uid).order('paid_at').limit(50), (j) => j);

  // ---- notifications ----
  Future<List<AppNotification>> notifications({int offset = 0}) async => _list(await _rpc('my_notifications', {'p_limit': 30, 'p_offset': offset}), AppNotification.fromJson);
  Future<int> unread() => _rpc<int>('unread_notifications');
  Future<void> markRead([List<String>? ids]) => _rpc<dynamic>('mark_notifications_read', {'p_ids': ids});
  Future<void> registerDevice(String token) => _rpc<dynamic>('register_device', {'p_token': token, 'p_platform': 'android'});
  Future<void> unregisterDevice(String token) => _rpc<dynamic>('unregister_device', {'p_token': token});

  // ---- files ----
  /// Uploads into the caller's own folder and returns the object path.
  Future<String> upload(String bucket, String extension, Uint8List bytes, String mime) async {
    final path = '$uid/${DateTime.now().microsecondsSinceEpoch}.$extension';
    await db.storage.from(bucket).uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mime));
    return path;
  }

  String publicUrl(String bucket, String path) => db.storage.from(bucket).getPublicUrl(path);

  // ---- writing ----
  Future<List<Book>> myBooks() async => _list(await db.from('books').select().eq('author_id', uid).order('updated_at'), Book.fromJson);
  Future<Book> saveBook(Json values, {String? id}) async => Book.fromJson(id == null
      ? await db.from('books').insert({...values, 'author_id': uid}).select().single()
      : await db.from('books').update(values).eq('id', id).select().single());
  Future<void> deleteBook(String id) => db.from('books').delete().eq('id', id);
  Future<void> saveChapter(String bookId, {String? id, required int position, required String title, required String content}) => id == null
      ? db.from('chapters').insert({'book_id': bookId, 'position': position, 'title': title, 'content': content})
      : db.from('chapters').update({'title': title, 'content': content}).eq('id', id);
  Future<void> deleteChapter(String id) => db.from('chapters').delete().eq('id', id);
  Future<void> submitBook(String id, String note) => _rpc<dynamic>('submit_book_for_review', {'p_book_id': id, 'p_note': note});
  Future<void> publishBook(String id) => _rpc<dynamic>('publish_approved_book', {'p_book_id': id});
  Future<Json?> lastReview(String bookId) async {
    final rows = await db.from('book_submissions').select('status,created_at,editorial_reviews(decision,report)').eq('book_id', bookId).order('created_at').limit(1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Json>> submissions() async => _list(await _rpc('admin_list_submissions'), (j) => j);
  Future<void> claim(String id) => _rpc<dynamic>('committee_claim_submission', {'p_submission_id': id});
  Future<void> decide(String id, String decision, String report) => _rpc<dynamic>('committee_decide', {'p_submission_id': id, 'p_decision': decision, 'p_report': report});

  // ---- administration (each call is authorised again on the server) ----
  Future<Json> adminStats() async => Json.from(await _rpc<Map>('admin_stats'));
  Future<List<Json>> adminUsers(String q, {int offset = 0}) async => _list(await _rpc('admin_list_users', {'p_query': q, 'p_limit': 30, 'p_offset': offset}), (j) => j);
  Future<void> adminSetStatus(String user, String status) => _rpc<dynamic>('admin_set_account_status', {'p_user': user, 'p_status': status});
  Future<void> adminSetRole(String user, String role, bool grant) => _rpc<dynamic>('admin_set_role', {'p_user': user, 'p_role': role, 'p_grant': grant});
  Future<void> adminGrant(String user, String plan, int days) => _rpc<dynamic>('admin_grant_subscription', {'p_user': user, 'p_plan': plan, 'p_days': days});
  Future<void> adminRevokeGrant(String id) => _rpc<dynamic>('admin_revoke_grant', {'p_subscription': id});
  Future<String> adminInvite(String email) => _rpc<String>('admin_create_committee_invite', {'p_email': email});
  Future<void> adminNotify(String title, String body, String type) => _rpc<dynamic>('admin_send_notification', {'p_title': title, 'p_body': body, 'p_type': type});
  Future<List<Book>> adminBooks({String q = '', String? status, int offset = 0}) async {
    var query = db.from('books').select();
    if (status != null) query = query.eq('status', status);
    if (q.isNotEmpty) query = query.ilike('title', '%${q.replaceAll(RegExp(r'[%_\\]'), '')}%');
    return _list(await query.order('updated_at').range(offset, offset + 29), Book.fromJson);
  }

  Future<List<Json>> adminReports() async => _list(await db.from('reports').select('*, profiles!reports_reporter_id_fkey(display_name)').order('created_at').limit(100), (j) => j);
  Future<void> adminHandleReport(String id, String status) => _rpc<dynamic>('admin_handle_report', {'p_id': id, 'p_status': status});
  Future<void> adminHide(String type, String id, bool hidden) => _rpc<dynamic>('admin_set_hidden', {'p_type': type, 'p_id': id, 'p_hidden': hidden});
  Future<List<Json>> adminSubscriptions({int offset = 0}) async =>
      _list(await db.from('user_subscriptions').select('id,plan_id,provider,status,expires_at,auto_renewing,profiles(display_name)').order('created_at').range(offset, offset + 29), (j) => j);
  Future<List<Json>> plans() async => _list(await db.from('subscription_plans').select().order('sort_order', ascending: true), (j) => j);
  Future<List<Json>> authors() async => _list(await db.from('authors').select().order('name', ascending: true).limit(1000), (j) => j);
  Future<void> saveRow(String table, Json values, {Object? id}) => id == null ? db.from(table).insert(values) : db.from(table).update(values).eq('id', id);
  Future<void> deleteRow(String table, Object id) => db.from(table).delete().eq('id', id);
  Future<List<Json>> auditLog() async => _list(await db.from('admin_audit_log').select('*, profiles(display_name)').order('created_at').limit(100), (j) => j);
  Future<Json> appSettings() async => {for (final r in await db.from('app_settings').select()) r['key'] as String: r['value']};
  Future<void> saveSetting(String key, Object value) => db.from('app_settings').upsert({'key': key, 'value': value, 'updated_at': DateTime.now().toUtc().toIso8601String()});
}
