import 'dart:async';
import 'package:provider/provider.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/downloads.dart';
import '../../data/models.dart';
import '../billing/subscription_page.dart';
import 'reader_common.dart';

/// Splits a chapter into paragraphs, remembering where each starts. Very long paragraphs are divided so that
/// only a screenful of text is ever laid out at once, however large the book is.
List<({int start, String text})> splitParagraphs(String content, {int max = 1800}) {
  final out = <({int start, String text})>[];
  var pos = 0;
  for (final raw in content.split('\n')) {
    var start = pos;
    pos += raw.length + 1;
    var rest = raw;
    while (rest.length > max) {
      var cut = rest.lastIndexOf(RegExp(r'[.!?؟۔]\s'), max);
      cut = cut < max ~/ 3 ? rest.lastIndexOf(' ', max) : cut + 1;
      if (cut <= 0) cut = max;
      if (rest.substring(0, cut).trim().isNotEmpty) out.add((start: start, text: rest.substring(0, cut).trimRight()));
      rest = rest.substring(cut);
      start += cut;
    }
    if (rest.trim().isNotEmpty) out.add((start: start, text: rest.trimRight()));
  }
  return out;
}

class TextReader extends StatefulWidget {
  const TextReader({super.key, required this.book, this.chapterId});
  final Book book;
  final String? chapterId;
  @override
  State<TextReader> createState() => _TextReaderState();
}

class _TextReaderState extends State<TextReader> with WidgetsBindingObserver {
  late final _repo = context.session.repo;
  var _scroll = ItemScrollController();
  var _positions = ItemPositionsListener.create();
  List<ChapterRef> _chapters = const [];
  final _texts = <String, String>{};
  List<({int start, String text})> _paras = const [];
  List<Mark> _marks = [];
  int _index = 0, _initial = 0, _top = 0;
  bool _loading = true, _chrome = true, _reachedEnd = false, _dirty = false;
  Object? _error;
  Timer? _saveTimer;
  // in-book search
  bool _searching = false, _searchBusy = false;
  final _query = TextEditingController();
  List<({int chapter, SearchHit hit})> _hits = const [];
  int _hit = 0;

  ChapterRef? get _chapter => _chapters.isEmpty ? null : _chapters[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _save();
    _query.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) _save();
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final offline = await context.read<Downloads>().offlineText(widget.book);
      if (offline != null) {
        _texts.addAll(offline.texts);
        _chapters = offline.chapters;
      } else {
        _chapters = await _repo.chapters(widget.book.id);
      }
      if (_chapters.isEmpty) throw const AppError('book_empty');
      // A position saved while offline is newer than the server's.
      final pending = _repo.pendingProgress(widget.book.id);
      String? chapter = pending?['p_chapter_id'];
      var offset = (pending?['p_offset'] as num?)?.toInt() ?? 0;
      if (pending == null) {
        try {
          final p = (await _repo.myBook(widget.book.id)).progress;
          chapter = p?.chapterId;
          offset = p?.offset ?? 0;
        } catch (e) {
          if (!isOffline(e)) rethrow;
        }
      }
      if (widget.chapterId != null && widget.chapterId != chapter) {
        chapter = widget.chapterId;
        offset = 0;
      }
      final i = _chapters.indexWhere((c) => c.id == chapter);
      unawaited(_repo.marks(widget.book.id).then((m) {
        if (mounted) setState(() => _marks = m);
      }, onError: (_) {}));
      await _show(i < 0 ? 0 : i, offset: i < 0 ? 0 : offset);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  Future<String> _text(ChapterRef c) async => _texts[c.id] ??= await _repo.chapterText(c.id);

  Future<void> _show(int i, {int offset = 0}) async {
    final c = _chapters[i];
    if (c.locked) {
      await push(context, const SubscriptionPage());
      if (mounted) await _open();
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final paras = splitParagraphs(await _text(c));
      if (!mounted) return;
      var at = 0;
      for (var p = 0; p < paras.length && paras[p].start <= offset; p++) {
        at = p;
      }
      _positions.itemPositions.removeListener(_onScroll);
      setState(() {
        _index = i;
        _paras = paras;
        _initial = offset == 0 ? 0 : at + 1; // item 0 is the chapter heading
        _top = _initial;
        _reachedEnd = false;
        _loading = false;
        _dirty = true;
        _scroll = ItemScrollController();
        _positions = ItemPositionsListener.create()..itemPositions.addListener(_onScroll);
      });
      _scheduleSave();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  void _onScroll() {
    final v = _positions.itemPositions.value.where((p) => p.itemTrailingEdge > 0.02);
    if (v.isEmpty) return;
    final top = v.map((p) => p.index).reduce((a, b) => a < b ? a : b);
    final end = v.any((p) => p.index == _paras.length + 1);
    if (top == _top && end == _reachedEnd) return;
    _top = top;
    _reachedEnd = end;
    _dirty = true;
    _percent.value = _computePercent();
    _scheduleSave();
  }

  final _percent = ValueNotifier<double>(0);
  int get _offset => _top <= 0 || _paras.isEmpty ? 0 : _paras[(_top - 1).clamp(0, _paras.length - 1)].start;

  double _computePercent() {
    final total = _chapters.fold(0, (a, c) => a + (c.wordCount < 1 ? 1 : c.wordCount));
    final before = _chapters.take(_index).fold(0, (a, c) => a + (c.wordCount < 1 ? 1 : c.wordCount));
    final len = _paras.isEmpty ? 1 : _paras.last.start + _paras.last.text.length;
    final here = _reachedEnd ? 1.0 : _offset / len;
    return ((before + here * (_chapter!.wordCount < 1 ? 1 : _chapter!.wordCount)) / total * 100).clamp(0, 100);
  }

  void _scheduleSave() {
    _percent.value = _computePercent();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _save);
  }

  void _save() {
    if (!_dirty || _chapter == null) return;
    _dirty = false;
    _repo.saveProgress(widget.book.id, chapterId: _chapter!.id, offset: _offset, percent: double.parse(_computePercent().toStringAsFixed(2))).ignore();
  }

  void _jump(int item) => _scroll.isAttached ? _scroll.scrollTo(index: item, alignment: .08, duration: const Duration(milliseconds: 300)) : null;

  Future<void> _mark(String kind, {int? para, String? note}) async {
    final p = para ?? (_top - 1).clamp(0, _paras.isEmpty ? 0 : _paras.length - 1);
    final text = _paras.isEmpty ? null : _paras[p].text;
    await guard(context, () async {
      final m = await _repo.addMark(widget.book.id, kind: kind, chapterId: _chapter!.id, offset: _paras.isEmpty ? 0 : _paras[p].start, note: note, text: text == null ? null : text.length > 300 ? text.substring(0, 300) : text);
      if (mounted) setState(() => _marks = [m, ..._marks]);
    }, success: context.t('mark_saved'));
  }

  Future<void> _runSearch(String q) async {
    if (q.trim().length < 2) return;
    setState(() => _searchBusy = true);
    final hits = <({int chapter, SearchHit hit})>[];
    try {
      for (var i = 0; i < _chapters.length && hits.length < 500; i++) {
        if (_chapters[i].locked) continue;
        final ps = [for (final p in splitParagraphs(await _text(_chapters[i]))) p.text];
        hits.addAll(findInParagraphs(ps, q, max: 500 - hits.length).map((h) => (chapter: i, hit: h)));
      }
    } catch (e) {
      if (mounted) toast(context, context.t(errorKey(e)));
    }
    if (!mounted) return;
    setState(() {
      _hits = hits;
      _searchBusy = false;
    });
    if (hits.isEmpty) return toast(context, context.t('no_matches'));
    final next = hits.indexWhere((h) => h.chapter > _index || (h.chapter == _index && h.hit.paragraph >= _top - 1));
    await _goHit(next < 0 ? 0 : next);
  }

  Future<void> _goHit(int i) async {
    if (_hits.isEmpty) return;
    _hit = i % _hits.length;
    final h = _hits[_hit];
    if (h.chapter != _index) await _show(h.chapter);
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _jump(h.hit.paragraph + 1));
  }

  void _closeSearch() => setState(() {
        _searching = false;
        _hits = const [];
        _query.clear();
      });

  void _paragraphMenu(int i) {
    final p = _paras[i];
    showModalBottomSheet<void>(
        context: context,
        builder: (sheet) {
          Widget item(IconData icon, String key, VoidCallback run) => ListTile(leading: Icon(icon), title: Text(context.t(key)), onTap: () {
                Navigator.pop(sheet);
                run();
              });
          return SafeArea(
              child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
            item(Icons.border_color_rounded, 'highlight', () => _mark('highlight', para: i)),
            item(Icons.sticky_note_2_outlined, 'add_note', () async {
              final n = await askNote(context, quote: p.text);
              if (n != null && mounted) await _mark('note', para: i, note: n);
            }),
            item(Icons.auto_awesome_outlined, 'explain_passage', () => _companion(selected: p.text)),
            if (widget.book.allowCopy) ...[
              item(Icons.copy_rounded, 'copy_paragraph', () => copyText(context, p.text)),
              item(Icons.text_fields_rounded, 'select_text', () => showDialog<void>(context: context, builder: (d) => AlertDialog(content: SingleChildScrollView(child: SelectableText(p.text, style: const TextStyle(fontSize: 18, height: 1.8))), actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.t('close')))]))),
            ],
          ])));
        });
  }

  Future<void> _companion({String? selected}) => openCompanion(context, book: widget.book, chapterId: _chapter!.id, selected: selected, passage: () async => selected ?? (_paras.isEmpty ? '' : _paras[(_top - 1).clamp(0, _paras.length - 1)].text));

  void _contents() => showModalBottomSheet<void>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (sheet) => DraggableScrollableSheet(
          expand: false, initialChildSize: .6,
          builder: (_, sc) => ListView.builder(
              controller: sc, itemCount: _chapters.length,
              itemBuilder: (_, i) => ListTile(
                  selected: i == _index, title: Text(_chapters[i].title), trailing: _chapters[i].locked ? const Icon(Icons.lock_outline_rounded, size: 20) : null,
                  onTap: () {
                    Navigator.pop(sheet);
                    _show(i);
                  }))));

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSettings>(), col = readerColors(effectiveTheme(context));
    final rtl = widget.book.language == 'ar';
    final dark = effectiveTheme(context) == ReaderTheme.night;
    return Theme(
        data: kawnTheme(dark ? Brightness.dark : Brightness.light),
        child: Builder(
            builder: (context) => Scaffold(
                backgroundColor: col.bg,
                appBar: !_chrome
                    ? null
                    : AppBar(
                        backgroundColor: col.bg, foregroundColor: col.fg,
                        title: _searching
                            ? TextField(controller: _query, autofocus: true, textInputAction: TextInputAction.search, onSubmitted: _runSearch, decoration: InputDecoration(hintText: context.t('search_in_book'), border: InputBorder.none, enabledBorder: InputBorder.none, filled: false))
                            : Text(widget.book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: 'Kufi', fontSize: 17, wordSpacing: 2, color: col.fg)),
                        actions: _searching
                            ? [
                                if (_searchBusy) const Padding(padding: EdgeInsets.all(14), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                                if (_hits.isNotEmpty) ...[
                                  Center(child: Text('${_hit + 1}/${_hits.length}', textDirection: TextDirection.ltr)),
                                  IconButton(tooltip: context.t('previous'), onPressed: () => _goHit(_hit - 1 + _hits.length), icon: const Icon(Icons.keyboard_arrow_up_rounded)),
                                  IconButton(tooltip: context.t('next'), onPressed: () => _goHit(_hit + 1), icon: const Icon(Icons.keyboard_arrow_down_rounded)),
                                ],
                                IconButton(tooltip: context.t('close'), onPressed: _closeSearch, icon: const Icon(Icons.close_rounded)),
                              ]
                            : [
                                IconButton(tooltip: context.t('search_in_book'), onPressed: _chapter == null ? null : () => setState(() => _searching = true), icon: const Icon(Icons.search_rounded)),
                                IconButton(tooltip: context.t('add_bookmark'), onPressed: _loading || _chapter == null ? null : () => _mark('bookmark'), icon: const Icon(Icons.bookmark_add_outlined)),
                              ]),
                body: SafeArea(
                    top: !_chrome, bottom: false,
                    child: _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _error != null
                            ? StateMessage.error(context, _error!, _open)
                            : GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () => setState(() => _chrome = !_chrome),
                                child: Directionality(
                                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                                    child: Center(
                                        child: ConstrainedBox(
                                            constraints: const BoxConstraints(maxWidth: 780),
                                            child: ScrollablePositionedList.builder(
                                                key: ValueKey(_chapter!.id), itemScrollController: _scroll, itemPositionsListener: _positions, initialScrollIndex: _initial,
                                                padding: EdgeInsets.symmetric(horizontal: s.margin), itemCount: _paras.length + 2,
                                                itemBuilder: (c, i) => i == 0 ? _heading(col, s) : i > _paras.length ? _end(col) : _paragraph(i - 1, s, col))))))),
                bottomNavigationBar: !_chrome || _chapter == null ? null : _bar(context, col))));
  }

  Widget _heading(ReaderColors col, AppSettings s) => Padding(padding: const EdgeInsets.only(top: 28, bottom: 24), child: Semantics(header: true, child: Text(_chapter!.title, style: TextStyle(fontFamily: 'Kufi', fontSize: s.fontSize * 1.35, wordSpacing: s.fontSize * .16, height: 1.4, color: col.accent, fontWeight: FontWeight.w600))));

  Widget _paragraph(int i, AppSettings s, ReaderColors col) {
    final p = _paras[i];
    final here = _marks.where((m) => m.chapterId == _chapter!.id && m.offset == p.start);
    final marked = here.any((m) => m.kind == 'highlight'), noted = here.any((m) => m.kind == 'note');
    final hits = _searching ? [for (var h = 0; h < _hits.length; h++) if (_hits[h].chapter == _index && _hits[h].hit.paragraph == i) h] : const <int>[];
    final style = TextStyle(fontFamily: s.serif ? 'Amiri' : 'Plex', fontSize: s.fontSize, height: s.lineHeight, color: col.fg, backgroundColor: marked ? col.accent.withValues(alpha: .18) : null);
    final spans = <TextSpan>[];
    var at = 0;
    for (final h in hits) {
      final x = _hits[h].hit;
      spans
        ..add(TextSpan(text: p.text.substring(at, x.start)))
        ..add(TextSpan(text: p.text.substring(x.start, x.end), style: TextStyle(backgroundColor: h == _hit ? const Color(0xFFFFC247) : const Color(0x66FFC247), color: h == _hit ? Colors.black : null)));
      at = x.end;
    }
    spans.add(TextSpan(text: p.text.substring(at)));
    return GestureDetector(
        onLongPress: () => _paragraphMenu(i),
        child: Padding(
            padding: EdgeInsets.only(bottom: s.fontSize * .7),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text.rich(TextSpan(children: spans), style: style, textAlign: TextAlign.start)),
              if (noted) Padding(padding: const EdgeInsets.only(top: 8), child: Icon(Icons.sticky_note_2_outlined, size: 18, color: col.accent, semanticLabel: context.t('note'))),
            ])));
  }

  Widget _end(ReaderColors col) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: _index < _chapters.length - 1
          ? FilledButton.tonal(onPressed: () => _show(_index + 1), child: Text(context.t(_chapters[_index + 1].locked ? 'unlock_premium' : 'next_chapter')))
          : Text(context.t('book_end'), textAlign: TextAlign.center, style: TextStyle(color: col.accent, fontFamily: 'Kufi', fontSize: 20, wordSpacing: 2.4)));

  Widget _bar(BuildContext context, ReaderColors col) => Material(
      color: col.bg,
      child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ValueListenableBuilder(valueListenable: _percent, builder: (_, v, _) => LinearProgressIndicator(value: v / 100, minHeight: 2, semanticsLabel: context.t('progress'))),
            IconTheme(
                data: IconThemeData(color: col.fg),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  IconButton(tooltip: context.t('contents'), onPressed: _contents, icon: const Icon(Icons.toc_rounded)),
                  IconButton(tooltip: context.t('reading_settings'), onPressed: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const ReaderSettingsSheet()), icon: const Icon(Icons.text_format_rounded)),
                  ValueListenableBuilder(valueListenable: _percent, builder: (_, v, _) => Text('${v.round()}%', style: TextStyle(color: col.fg))),
                  IconButton(
                      tooltip: context.t('marks'),
                      onPressed: () => showModalBottomSheet<void>(
                          context: context, isScrollControlled: true, useSafeArea: true,
                          builder: (_) => MarksSheet(
                              marks: _marks, place: (m) => _chapters.where((c) => c.id == m.chapterId).firstOrNull?.title ?? '',
                              onOpen: (m) {
                                final i = _chapters.indexWhere((c) => c.id == m.chapterId);
                                if (i >= 0) _show(i, offset: m.offset);
                              },
                              onDelete: (m) => guard(context, () async {
                                    await _repo.deleteMark(m.id);
                                    if (mounted) setState(() => _marks = [..._marks]..remove(m));
                                  }))),
                      icon: const Icon(Icons.bookmarks_outlined)),
                  IconButton(tooltip: context.t('companion'), onPressed: _loading ? null : _companion, icon: const Icon(Icons.auto_awesome_outlined)),
                ])),
          ])));
}
