import 'dart:convert';
import 'package:http/http.dart' as http;
import '../core/app_config.dart';
import '../core/errors.dart';
import 'models.dart';

/// Client for the KAWN backend (AI, billing, protected files, account deletion).
class Api {
  Api({required this.token, http.Client? client, this.baseUrl = AppConfig.backendUrl}) : _http = client ?? http.Client();
  final String? Function() token;
  final http.Client _http;
  final String baseUrl;

  Future<Json> call(String method, String path, {Json? body, Duration timeout = const Duration(seconds: 75)}) async {
    // The first request can take a while: the free Render instance sleeps when idle.
    final req = http.Request(method, Uri.parse('$baseUrl$path'))..headers['content-type'] = 'application/json';
    final t = token();
    if (t != null) req.headers['authorization'] = 'Bearer $t';
    if (body != null) req.body = jsonEncode(body);
    final res = await http.Response.fromStream(await _http.send(req).timeout(timeout)).timeout(timeout);
    Json data = {};
    try {
      data = Json.from(jsonDecode(utf8.decode(res.bodyBytes)) as Map);
    } catch (_) {/* proxy error pages are not JSON */}
    if (res.statusCode >= 200 && res.statusCode < 300) return data;
    throw AppError('${data['error'] ?? (res.statusCode >= 502 && res.statusCode <= 504 ? 'server_unavailable' : 'generic')}', data: data);
  }

  Future<String> chat(String message, List<Json> history) async => '${(await call('POST', '/ai/assistant', body: {'message': message, 'history': _trim(history)}))['result'] ?? ''}';
  Future<String> tool(String task, String text, String language) async => '${(await call('POST', '/ai/$task', body: {'text': text, 'language': language}))['result'] ?? ''}';
  Future<String> bookAi({required String bookId, String? chapterId, String? passage, required String action, String question = '', List<Json> history = const [], required String language}) async =>
      '${(await call('POST', '/ai/book', body: {'bookId': bookId, 'chapterId': ?chapterId, 'passage': ?passage, 'action': action, 'question': question, 'history': _trim(history), 'language': language}))['result'] ?? ''}';
  Future<List<QuizQuestion>> quiz({required String bookId, String? chapterId, String? passage, required String language}) async {
    final r = await call('POST', '/ai/quiz', body: {'bookId': bookId, 'chapterId': ?chapterId, 'passage': ?passage, 'language': language, 'count': 5});
    return [for (final q in r['questions'] as List? ?? const []) QuizQuestion.fromJson(Json.from(q))];
  }

  Future<({String message, List<({Book book, String reason})> picks})> recommend(String message, String language) async {
    final r = await call('POST', '/ai/recommend', body: {'message': message, 'language': language});
    return (message: '${r['message'] ?? ''}', picks: [for (final p in r['picks'] as List? ?? const []) (book: Book.fromJson(Json.from(p['book'])), reason: '${p['reason']}')]);
  }

  Future<String> bookFileUrl(String bookId, {bool download = false}) async => (await call('GET', '/books/$bookId/file${download ? '?download=1' : ''}'))['url'] as String;
  Future<void> deleteAccount() => call('DELETE', '/account', body: {'confirm': 'DELETE'});

  static List<Json> _trim(List<Json> h) => [for (final m in h.length > 8 ? h.sublist(h.length - 8) : h) {'role': m['role'], 'content': '${m['content']}'.length > 2500 ? '${m['content']}'.substring(0, 2500) : m['content']}];
}
