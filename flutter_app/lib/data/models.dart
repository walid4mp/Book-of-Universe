double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
int _i(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime? _t(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;
typedef Json = Map<String, dynamic>;

class Category {
  Category.fromJson(Json j) : id = _i(j['id']), slug = j['slug'] ?? '', names = {'ar': '${j['name_ar']}', 'fr': '${j['name_fr']}', 'en': '${j['name_en']}'}, sortOrder = _i(j['sort_order']), isActive = j['is_active'] ?? true;
  final int id, sortOrder;
  final String slug;
  final Map<String, String> names;
  final bool isActive;
  String name(String lang) => names[lang] ?? names['en']!;
}

class Book {
  Book.fromJson(this.raw)
      : id = raw['id'], title = raw['title'] ?? '', authorId = raw['author_id'] ?? '', authorName = raw['author_name'] ?? '', description = raw['description'] ?? '', coverUrl = raw['cover_url'],
        categoryId = (raw['category_id'] as num?)?.toInt(), language = raw['language'] ?? 'ar', tags = List<String>.from(raw['tags'] ?? const []), status = raw['status'] ?? 'draft', isFree = raw['is_free'] ?? true,
        isFeatured = raw['is_featured'] ?? false, isEditorsPick = raw['is_editors_pick'] ?? false, isBookOfWeek = raw['is_book_of_week'] ?? false, readCount = _i(raw['read_count']), rating = _d(raw['rating_avg']), ratingCount = _i(raw['rating_count']),
        publisher = raw['publisher'] ?? '', pageCount = (raw['page_count'] as num?)?.toInt(), format = raw['format'] ?? 'text', filePath = raw['file_path'], allowDownload = raw['allow_download'] ?? false, allowCopy = raw['allow_copy'] ?? false,
        rights = raw['rights'] ?? 'all_rights_reserved', catalogAuthorId = raw['catalog_author_id'], publishedAt = _t(raw['published_at']);
  final Json raw;
  final String id, title, authorId, authorName, description, language, status, publisher, format, rights;
  final String? coverUrl, filePath, catalogAuthorId;
  final int? categoryId, pageCount;
  final List<String> tags;
  final bool isFree, isFeatured, isEditorsPick, isBookOfWeek, allowDownload, allowCopy;
  final int readCount, ratingCount;
  final double rating;
  final DateTime? publishedAt;
  bool get isPdf => format == 'pdf';
  bool get isEditable => status == 'draft' || status == 'revision_required';
}

class ChapterRef {
  ChapterRef.fromJson(Json j) : id = j['id'], position = _i(j['position']), title = j['title'] ?? '', wordCount = _i(j['word_count']), locked = j['is_locked'] ?? false;
  final String id, title;
  final int position, wordCount;
  final bool locked;
  Json toJson() => {'id': id, 'position': position, 'title': title, 'word_count': wordCount, 'is_locked': locked};
}

class Progress {
  Progress.fromJson(Json j) : bookId = j['book_id'], chapterId = j['chapter_id'], page = (j['page'] as num?)?.toInt(), offset = _i(j['char_offset']), percent = _d(j['percent']), updatedAt = _t(j['updated_at']);
  final String bookId;
  final String? chapterId;
  final int? page;
  final int offset;
  final double percent;
  final DateTime? updatedAt;
}

class Shelved {
  Shelved(this.book, this.progress);
  final Book book;
  final Progress? progress;
}

class Mark {
  Mark.fromJson(Json j) : id = j['id'], bookId = j['book_id'], chapterId = j['chapter_id'], page = (j['page'] as num?)?.toInt(), offset = _i(j['char_offset']), kind = j['kind'] ?? 'bookmark', note = j['note'], text = j['highlighted_text'], createdAt = _t(j['created_at']);
  final String id, bookId, kind;
  final String? chapterId, note, text;
  final int? page;
  final int offset;
  final DateTime? createdAt;
}

class Review {
  Review.fromJson(Json j) : id = j['id'], userId = j['user_id'], rating = _i(j['rating']), body = j['body'] ?? '', name = (j['profiles'] as Map?)?['display_name'] ?? '', avatarUrl = (j['profiles'] as Map?)?['avatar_url'], createdAt = _t(j['created_at']), hidden = j['is_hidden'] ?? false;
  final String id, userId, body, name;
  final String? avatarUrl;
  final int rating;
  final bool hidden;
  final DateTime? createdAt;
}

class HomeFeed {
  HomeFeed.fromJson(Json j)
      : sections = {for (final k in const ['featured', 'recommended', 'most_read', 'newest', 'top_rated', 'free', 'premium']) k: [for (final b in j[k] ?? const []) Book.fromJson(Json.from(b))]},
        reading = [for (final r in j['continue'] ?? const []) Shelved(Book.fromJson(Json.from(r['book'])), Progress.fromJson(Json.from(r['progress'])))],
        categories = [for (final c in j['categories'] ?? const []) Category.fromJson(Json.from(c))];
  final Map<String, List<Book>> sections;
  final List<Shelved> reading;
  final List<Category> categories;
  bool get isEmpty => sections.values.every((l) => l.isEmpty);
}

class Account {
  Account.fromJson(this.raw)
      : id = raw['id'], name = raw['display_name'] ?? '', username = raw['username'], bio = raw['bio'] ?? '', avatarUrl = raw['avatar_url'], language = raw['language'] ?? 'ar', status = raw['status'] ?? 'active', roles = Set<String>.from(raw['roles'] ?? const []), isPremium = raw['is_premium'] ?? false, createdAt = _t(raw['created_at']);
  final Json raw;
  final String id, name, bio, language, status;
  final String? username, avatarUrl;
  final Set<String> roles;
  final bool isPremium;
  final DateTime? createdAt;
  bool get isAdmin => roles.contains('admin');
  bool get isWriter => roles.contains('writer');
  bool get isCommittee => roles.contains('committee');
  bool pref(String key) => raw[key] ?? true;
}

class AppNotification {
  AppNotification.fromJson(Json j) : id = j['id'], type = j['type'] ?? '', title = j['title'] ?? '', body = j['body'] ?? '', data = Json.from(j['data'] ?? const {}), isRead = j['is_read'] ?? false, createdAt = _t(j['created_at']);
  final String id, type, title, body;
  final Json data;
  final bool isRead;
  final DateTime? createdAt;
}

class SearchFilter {
  const SearchFilter({this.query = '', this.category, this.language, this.free, this.format, this.sort = 'relevance'});
  final String query, sort;
  final int? category;
  final String? language, format;
  final bool? free;
  SearchFilter copyWith({String? query, int? Function()? category, String? Function()? language, bool? Function()? free, String? Function()? format, String? sort}) => SearchFilter(
      query: query ?? this.query, category: category != null ? category() : this.category, language: language != null ? language() : this.language, free: free != null ? free() : this.free, format: format != null ? format() : this.format, sort: sort ?? this.sort);
  int get activeCount => [category, language, free, format].where((v) => v != null).length;
}

class QuizQuestion {
  QuizQuestion.fromJson(Json j) : question = j['question'], options = List<String>.from(j['options']), answer = _i(j['answer']), explanation = j['explanation'] ?? '';
  final String question, explanation;
  final List<String> options;
  final int answer;
}
