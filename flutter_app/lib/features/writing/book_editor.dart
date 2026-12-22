import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:provider/provider.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../account/account_page.dart' show pickImageUrl;
import '../ai/assistant_page.dart' show ToolPage;

const bookRights = ['all_rights_reserved', 'licensed', 'creative_commons', 'public_domain'];
const bookStatuses = ['draft', 'submitted', 'under_review', 'revision_required', 'approved', 'published', 'rejected'];

/// Creates or edits a work. Administrators also get catalogue, visibility and promotion fields.
class BookEditor extends StatefulWidget {
  const BookEditor({super.key, this.book, this.admin = false});
  final Book? book;
  final bool admin;
  @override
  State<BookEditor> createState() => _BookEditorState();
}

class _BookEditorState extends State<BookEditor> {
  final _form = GlobalKey<FormState>();
  late Book? _book = widget.book;
  late final _title = TextEditingController(text: _book?.title), _desc = TextEditingController(text: _book?.description), _publisher = TextEditingController(text: _book?.publisher), _tags = TextEditingController(text: _book?.tags.join('، ')), _pages = TextEditingController(text: _book?.pageCount?.toString());
  late String _language = _book?.language ?? context.read<AppSettings>().lang, _format = _book?.format ?? 'text', _rights = _book?.rights ?? 'all_rights_reserved', _status = _book?.status ?? 'draft';
  late int? _category = _book?.categoryId;
  late String? _cover = _book?.coverUrl, _file = _book?.filePath, _author = _book?.catalogAuthorId;
  late bool _free = _book?.isFree ?? true, _download = _book?.allowDownload ?? false, _copy = _book?.allowCopy ?? false, _featured = _book?.isFeatured ?? false, _pick = _book?.isEditorsPick ?? false, _week = _book?.isBookOfWeek ?? false;
  List<Category> _cats = const [];
  List<Json> _authors = const [];
  bool _dirty = false, _uploading = false;
  int _chaptersVersion = 0;

  @override
  void initState() {
    super.initState();
    final repo = context.session.repo;
    repo.categories().then((v) => mounted ? setState(() => _cats = v) : null, onError: (_) => null);
    if (widget.admin) repo.authors().then((v) => mounted ? setState(() => _authors = v) : null, onError: (_) => null);
    for (final c in [_title, _desc, _publisher, _tags, _pages]) {
      c.addListener(_touch);
    }
  }

  void _touch() {
    if (!_dirty) setState(() => _dirty = true);
  }

  @override
  void dispose() {
    for (final c in [_title, _desc, _publisher, _tags, _pages]) {
      c.dispose();
    }
    super.dispose();
  }

  void _set(VoidCallback f) => setState(() {
        f();
        _dirty = true;
      });

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_rights == 'all_rights_reserved' && _download && !widget.admin) {
      if (!await confirm(context, title: context.t('allow_download'), body: context.t('allow_download_confirm'), action: context.t('confirm'))) return;
    }
    if (!mounted) return;
    final repo = context.session.repo;
    final values = {
      'title': _title.text.trim(), 'description': _desc.text.trim(), 'publisher': _publisher.text.trim(), 'tags': [for (final t in _tags.text.split(RegExp('[,،]'))) if (t.trim().isNotEmpty) t.trim()], 'page_count': int.tryParse(_pages.text.trim()),
      'language': _language, 'category_id': _category, 'format': _format, 'rights': _rights, 'cover_url': _cover, 'file_path': _format == 'pdf' ? _file : null, 'is_free': _free, 'allow_download': _download, 'allow_copy': _copy,
      if (widget.admin) ...{'catalog_author_id': _author, 'status': _status, 'is_featured': _featured, 'is_editors_pick': _pick, 'is_book_of_week': _week},
    };
    if (await guard(context, () async => _book = await repo.saveBook(values, id: _book?.id), success: context.t('saved_ok')) && mounted) setState(() => _dirty = false);
  }

  Future<void> _coverPick() => guard(context, () async {
        final repo = context.session.repo;
        final url = await pickImageUrl((e, b, m) => repo.upload('covers', e, b, m), (p) => repo.publicUrl('covers', p), 900);
        if (url != null && mounted) _set(() => _cover = url);
      });

  Future<void> _pdfPick() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf']);
    if (f == null || !mounted) return;
    final repo = context.session.repo;
    setState(() => _uploading = true);
    await guard(context, () async {
      final Uint8List bytes = await f.readAsBytes();
      if (bytes.length > 50 * 1024 * 1024) throw const AppError('file_too_large');
      if (bytes.length < 5 || String.fromCharCodes(bytes.take(4)) != '%PDF') throw const AppError('pdf');
      int? pages;
      try {
        final doc = await PdfDocument.openData(bytes);
        pages = doc.pages.length;
        await doc.dispose();
      } catch (_) {
        throw const AppError('pdf');
      }
      final path = await repo.upload('book-files', 'pdf', bytes, 'application/pdf');
      if (!mounted) return;
      _set(() => _file = path);
      _pages.text = '$pages';
    }, success: context.t('file_uploaded'));
    if (mounted) setState(() => _uploading = false);
  }

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<AppSettings>().lang;
    Widget pick<T>(String label, T value, Map<T, String> items, ValueChanged<T> set) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: DropdownButtonFormField<T>(initialValue: items.containsKey(value) ? value : null, isExpanded: true, decoration: InputDecoration(labelText: context.t(label)), items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))], onChanged: (v) => _set(() => set(v as T))));
    Widget flag(String label, bool v, ValueChanged<bool> set, {String? sub}) => SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(context.t(label)), subtitle: sub == null ? null : Text(context.t(sub)), value: v, onChanged: (x) => _set(() => set(x)));
    return PopScope(
        canPop: !_dirty,
        onPopInvokedWithResult: (did, _) async {
          if (did) return;
          if (await confirm(context, title: context.t('discard_q'), body: context.t('discard_body'), action: context.t('discard'), danger: true) && context.mounted) {
            setState(() => _dirty = false);
            WidgetsBinding.instance.addPostFrameCallback((_) => context.mounted ? Navigator.pop(context) : null);
          }
        },
        child: Scaffold(
            appBar: AppBar(title: Text(context.t(_book == null ? 'new_book' : 'edit_book')), actions: [
              if (_book != null)
                IconButton(
                    tooltip: context.t('delete'), icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () async {
                      if (!await confirm(context, title: context.t('delete_book_q'), body: context.t('delete_book_body'), action: context.t('delete'), danger: true) || !context.mounted) return;
                      if (await guard(context, () => context.session.repo.deleteBook(_book!.id), success: context.t('deleted')) && context.mounted) {
                        setState(() => _dirty = false);
                        WidgetsBinding.instance.addPostFrameCallback((_) => context.mounted ? Navigator.pop(context) : null);
                      }
                    }),
            ]),
            bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: BusyButton(label: context.t('save'), onPressed: _dirty && !_uploading ? _save : null))),
            body: Form(
                key: _form,
                child: ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
                  Centered(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      BookCover(Book.fromJson({'id': _book?.id ?? 'new', 'title': _title.text, 'cover_url': _cover, 'language': _language}), width: 92),
                      const SizedBox(width: 16),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(context.t('cover_hint')), TextButton(onPressed: _coverPick, child: Text(context.t('choose_cover'))), if (_cover != null) TextButton(onPressed: () => _set(() => _cover = null), child: Text(context.t('remove')))])),
                    ]),
                    const SizedBox(height: 16),
                    TextFormField(controller: _title, maxLength: 200, decoration: InputDecoration(labelText: context.t('title')), validator: (v) => (v ?? '').trim().isEmpty ? context.t('required') : null),
                    const SizedBox(height: 8),
                    TextFormField(controller: _desc, maxLength: 4000, minLines: 4, maxLines: 10, decoration: InputDecoration(labelText: context.t('description'), alignLabelWithHint: true)),
                    if (widget.admin) pick<String?>('author', _author, {null: context.t('me_as_author'), for (final a in _authors) a['id'] as String: '${a['name']}'}, (v) => _author = v),
                    pick<int?>('category', _category, {null: context.t('none'), for (final c in _cats) c.id: c.name(lang)}, (v) => _category = v),
                    pick<String>('book_language', _language, AppSettings.languages, (v) => _language = v),
                    const SizedBox(height: 14),
                    TextFormField(controller: _publisher, maxLength: 120, decoration: InputDecoration(labelText: context.t('publisher'), counterText: '')),
                    const SizedBox(height: 14),
                    TextFormField(controller: _tags, maxLength: 200, decoration: InputDecoration(labelText: context.t('tags'), helperText: context.t('tags_hint'), counterText: '')),
                    const SizedBox(height: 14),
                    TextFormField(controller: _pages, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: context.t('pages')), validator: (v) => (v ?? '').trim().isEmpty || (int.tryParse(v!.trim()) ?? 0) > 0 ? null : context.t('invalid_number')),
                    pick<String>('format', _format, {'text': context.t('format_text'), 'pdf': 'PDF'}, (v) => _format = v),
                    pick<String>('rights', _rights, {for (final r in bookRights) r: context.t('rights_$r')}, (v) => _rights = v),
                    const SizedBox(height: 8),
                    flag('is_free', _free, (v) => _free = v, sub: 'is_free_body'), flag('allow_download', _download, (v) => _download = v, sub: 'allow_download_body'), flag('allow_copy', _copy, (v) => _copy = v),
                    if (widget.admin) ...[
                      pick<String>('status', _status, {for (final s in bookStatuses) s: context.t('status_$s')}, (v) => _status = v),
                      const SizedBox(height: 8),
                      flag('is_featured', _featured, (v) => _featured = v), flag('editors_pick', _pick, (v) => _pick = v), flag('book_of_week', _week, (v) => _week = v),
                    ],
                    const SizedBox(height: 12),
                    if (_format == 'pdf')
                      Card(child: ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: Text(context.t(_file == null ? 'pdf_missing' : 'pdf_ready')), subtitle: Text(context.t('pdf_limit')), trailing: _uploading ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2)) : TextButton(onPressed: _pdfPick, child: Text(context.t(_file == null ? 'choose_file' : 'replace')))))
                    else if (_book == null)
                      Text(context.t('save_before_chapters'), style: Theme.of(context).textTheme.bodySmall)
                    else
                      _Chapters(key: ValueKey(_chaptersVersion), book: _book!, onChanged: () => setState(() => _chaptersVersion++)),
                  ])),
                ]))));
  }
}

class _Chapters extends StatelessWidget {
  const _Chapters({super.key, required this.book, required this.onChanged});
  final Book book;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: context.session.repo.chapters(book.id),
      builder: (c, s) {
        final list = s.data ?? const <ChapterRef>[];
        Future<void> open(ChapterRef? ch) async {
          final next = list.isEmpty ? 1 : list.last.position + 1;
          if (await push<bool>(c, ChapterEditor(book: book, chapter: ch, position: ch?.position ?? next)) == true) onChanged();
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(c.t('chapters'), style: Theme.of(c).textTheme.titleLarge),
          if (s.hasError) Text(c.t(errorKey(s.error!))),
          for (final ch in list) ListTile(contentPadding: EdgeInsets.zero, title: Text(ch.title), subtitle: Text(c.t('words', {'n': '${ch.wordCount}'})), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => open(ch)),
          if (s.hasData) OutlinedButton.icon(onPressed: () => open(null), icon: const Icon(Icons.add_rounded), label: Text(c.t('add_chapter'))),
        ]);
      });
}

class ChapterEditor extends StatefulWidget {
  const ChapterEditor({super.key, required this.book, this.chapter, required this.position});
  final Book book;
  final ChapterRef? chapter;
  final int position;
  @override
  State<ChapterEditor> createState() => _ChapterEditorState();
}

class _ChapterEditorState extends State<ChapterEditor> {
  late final _title = TextEditingController(text: widget.chapter?.title);
  final _text = TextEditingController();
  late bool _loading = widget.chapter != null;
  Object? _error;
  String _saved = '';
  @override
  void initState() {
    super.initState();
    _saved = _key;
    if (_loading) _load();
  }

  String get _key => '${_title.text}\u0000${_text.text}';
  Future<void> _load() async {
    setState(() => _error = null);
    try {
      _text.text = await context.session.repo.chapterText(widget.chapter!.id);
      _saved = _key;
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Future<void> _leave([bool changed = false]) async => Navigator.of(context).pop(changed);

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        if (_key == _saved || await confirm(context, title: context.t('discard_q'), body: context.t('discard_body'), action: context.t('discard'), danger: true)) {
          if (mounted) await _leave();
        }
      },
      child: Scaffold(
          appBar: AppBar(title: Text(context.t(widget.chapter == null ? 'add_chapter' : 'edit_chapter')), actions: [
            PopupMenuButton<String>(tooltip: context.t('tab_tools'), icon: const Icon(Icons.auto_awesome_outlined), onSelected: (t) => push(context, ToolPage(task: t, initial: _text.text.length > 30000 ? _text.text.substring(0, 30000) : _text.text)), itemBuilder: (_) => [for (final t in const ['proofread', 'style', 'repetition', 'contradictions', 'continue']) PopupMenuItem(value: t, child: Text(context.t('tool_$t')))]),
            if (widget.chapter != null)
              IconButton(
                  tooltip: context.t('delete'), icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () async {
                    if (await confirm(context, title: context.t('delete_chapter_q'), body: widget.chapter!.title, action: context.t('delete'), danger: true) && context.mounted && await guard(context, () => context.session.repo.deleteChapter(widget.chapter!.id)) && mounted) await _leave(true);
                  }),
          ]),
          body: _error != null
              ? StateMessage.error(context, _error!, _load)
              : _loading
                  ? const Center(child: CircularProgressIndicator())
                  : Centered(
                      child: Padding(
                          padding: const EdgeInsets.all(Kawn.gap),
                          child: Column(children: [
                            TextField(controller: _title, maxLength: 200, decoration: InputDecoration(labelText: context.t('chapter_title'), counterText: '')),
                            const SizedBox(height: 12),
                            Expanded(child: TextField(controller: _text, expands: true, maxLines: null, textAlignVertical: TextAlignVertical.top, textDirection: widget.book.language == 'ar' ? TextDirection.rtl : TextDirection.ltr, style: const TextStyle(fontFamily: 'Amiri', fontSize: 19, height: 1.9), decoration: InputDecoration(hintText: context.t('chapter_hint')))),
                            const SizedBox(height: 12),
                            SafeArea(
                                child: SizedBox(
                                    width: double.infinity,
                                    child: BusyButton(
                                        label: context.t('save'),
                                        onPressed: () async {
                                          if (_title.text.trim().isEmpty) return toast(context, context.t('chapter_title_required'));
                                          if (await guard(context, () => context.session.repo.saveChapter(widget.book.id, id: widget.chapter?.id, position: widget.position, title: _title.text.trim(), content: _text.text), success: context.t('saved_ok')) && mounted) await _leave(true);
                                        }))),
                          ])))));
}
