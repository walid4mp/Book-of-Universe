import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/errors.dart';
import 'api.dart';
import 'models.dart';
import 'repo.dart';

/// Offline copies, kept in app-private storage and only for books whose rights allow it.
class Downloads extends ChangeNotifier {
  Downloads(this._repo, this._api, this._prefs);
  final Repo _repo;
  final Api _api;
  final SharedPreferences _prefs;
  final Map<String, double> active = {};

  String get _key => 'downloads_${_repo.uid}';
  Map<String, dynamic> get _index => Json.from(jsonDecode(_prefs.getString(_key) ?? '{}'));
  List<Book> get books => [for (final v in _index.values) Book.fromJson(Json.from(v))];
  bool has(String id) => _index.containsKey(id);

  Future<File> _file(Book b) async => File('${(await getApplicationSupportDirectory()).path}/books/${_repo.uid}/${b.id}.${b.isPdf ? 'pdf' : 'json'}');

  Future<void> download(Book b) async {
    if (kIsWeb || !b.allowDownload) throw const AppError('download_not_allowed');
    if (active.containsKey(b.id)) return;
    _progress(b.id, 0);
    final file = await _file(b);
    final part = File('${file.path}.part');
    try {
      await file.parent.create(recursive: true);
      if (b.isPdf) {
        final client = http.Client();
        try {
          final res = await client.send(http.Request('GET', Uri.parse(await _api.bookFileUrl(b.id, download: true)))).timeout(const Duration(seconds: 60));
          if (res.statusCode != 200) throw const AppError('download_failed');
          final sink = part.openWrite();
          var got = 0;
          try {
            await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
              sink.add(chunk);
              got += chunk.length;
              if ((res.contentLength ?? 0) > 0) _progress(b.id, got / res.contentLength!);
            }
          } finally {
            await sink.close();
          }
          if (res.contentLength != null && got != res.contentLength) throw const AppError('download_failed');
        } finally {
          client.close();
        }
      } else {
        if (!await _repo.canRead(b.id)) throw const AppError('premium_required');
        final list = await _repo.chapters(b.id);
        final texts = <String, String>{};
        for (final c in list) {
          texts[c.id] = await _repo.chapterText(c.id);
          _progress(b.id, texts.length / list.length);
        }
        await part.writeAsString(jsonEncode({'chapters': [for (final c in list) c.toJson()], 'texts': texts}));
      }
      await part.rename(file.path);
      await _prefs.setString(_key, jsonEncode(_index..[b.id] = b.raw));
    } catch (_) {
      if (await part.exists()) await part.delete();
      rethrow;
    } finally {
      active.remove(b.id);
      notifyListeners();
    }
  }

  Future<void> remove(Book b) async {
    final f = await _file(b);
    if (await f.exists()) await f.delete();
    await _prefs.setString(_key, jsonEncode(_index..remove(b.id)));
    notifyListeners();
  }

  /// Deletes every offline file of the signed-in reader (used when the account is deleted).
  Future<void> clear() async {
    for (final b in books) {
      await remove(b);
    }
  }

  Future<String?> pdfPath(Book b) async {
    if (kIsWeb || !has(b.id)) return null;
    final f = await _file(b);
    return await f.exists() ? f.path : null;
  }

  Future<({List<ChapterRef> chapters, Map<String, String> texts})?> offlineText(Book b) async {
    if (kIsWeb || !has(b.id)) return null;
    final f = await _file(b);
    if (!await f.exists()) return null;
    final j = jsonDecode(await f.readAsString()) as Map;
    return (chapters: [for (final c in j['chapters']) ChapterRef.fromJson(Json.from(c))], texts: Map<String, String>.from(j['texts']));
  }

  void _progress(String id, double v) {
    active[id] = v;
    notifyListeners();
  }
}
