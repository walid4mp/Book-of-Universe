import 'dart:async';
import 'package:pdfrx/pdfrx.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/downloads.dart';
import '../../data/models.dart';
import 'package:provider/provider.dart';
import 'reader_common.dart';

class PdfReader extends StatefulWidget {
  const PdfReader({super.key, required this.book});
  final Book book;
  @override
  State<PdfReader> createState() => _PdfReaderState();
}

class _PdfReaderState extends State<PdfReader> with WidgetsBindingObserver {
  late final _repo = context.session.repo;
  final _pdf = PdfViewerController();
  late final _search = PdfTextSearcher(_pdf)..addListener(_refresh);
  final _query = TextEditingController();
  String? _path, _url;
  Object? _error;
  int _page = 1, _count = 0, _start = 1;
  bool _chrome = true, _searching = false, _dirty = false;
  List<Mark> _marks = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _save();
    _search
      ..removeListener(_refresh)
      ..dispose();
    _query.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) _save();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      final path = await context.read<Downloads>().pdfPath(widget.book);
      final pending = _repo.pendingProgress(widget.book.id);
      var page = (pending?['p_page'] as num?)?.toInt();
      if (page == null) {
        try {
          page = (await _repo.myBook(widget.book.id)).progress?.page;
        } catch (e) {
          if (path == null || !isOffline(e)) rethrow;
        }
      }
      final url = path == null && mounted ? await context.session.api.bookFileUrl(widget.book.id) : null;
      if (!mounted) return;
      setState(() {
        _start = _page = page ?? 1;
        _path = path;
        _url = url;
      });
      final marks = await _repo.marks(widget.book.id);
      if (mounted) setState(() => _marks = marks);
    } catch (e) {
      if (mounted && _path == null && _url == null) setState(() => _error = e);
    }
  }

  void _changed(int? page) {
    if (page == null || !mounted) return;
    setState(() => _page = page);
    _dirty = true;
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), _save);
  }

  void _save() {
    if (!_dirty || _count == 0) return;
    _dirty = false;
    _repo.saveProgress(widget.book.id, page: _page, percent: double.parse((_page / _count * 100).toStringAsFixed(2))).ignore();
  }

  Future<String> _pageText() async {
    if (!_pdf.isReady) return '';
    final out = StringBuffer();
    // The page in view plus its neighbours gives the assistant enough context.
    for (var p = (_page - 1).clamp(1, _count); p <= (_page + 1).clamp(1, _count); p++) {
      out.writeln((await _pdf.document.pages[p - 1].loadStructuredText()).fullText);
    }
    if (out.toString().trim().isEmpty) throw const AppError('pdf_no_text');
    return out.toString();
  }

  Future<void> _mark(String kind, {String? note}) => guard(context, () async {
        final m = await _repo.addMark(widget.book.id, kind: kind, page: _page, note: note);
        if (mounted) setState(() => _marks = [m, ..._marks]);
      }, success: context.t('mark_saved'));

  Future<void> _goTo() async {
    final c = TextEditingController(text: '$_page');
    final v = await showDialog<int>(
        context: context,
        builder: (d) {
          void submit() {
            final n = int.tryParse(c.text.trim());
            if (n != null && n >= 1 && n <= _count) Navigator.pop(d, n);
          }

          return AlertDialog(title: Text(context.t('go_to_page')), content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, onSubmitted: (_) => submit(), decoration: InputDecoration(helperText: '1 – $_count')), actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.t('cancel'))), FilledButton(onPressed: submit, child: Text(context.t('go')))]);
        });
    if (v != null) await _pdf.goToPage(pageNumber: v);
  }

  void _closeSearch() {
    _search.resetTextSearch();
    _query.clear();
    setState(() => _searching = false);
  }

  /// Inverts luminance for night reading and warms the page for sepia.
  ColorFilter? _filter(ReaderTheme t) => switch (t) {
        ReaderTheme.paper => null,
        ReaderTheme.sepia => const ColorFilter.mode(Color(0xFFF3E8D3), BlendMode.multiply),
        ReaderTheme.night => const ColorFilter.matrix([-.82, 0, 0, 0, 222, 0, -.82, 0, 0, 224, 0, 0, -.82, 0, 230, 0, 0, 0, 1, 0]),
      };

  @override
  Widget build(BuildContext context) {
    final theme = effectiveTheme(context), col = readerColors(theme);
    final params = PdfViewerParams(
        // The filter below inverts this too, so start from its opposite at night.
        backgroundColor: theme == ReaderTheme.night ? const Color(0xFFFFFFFF) : const Color(0xFFE7E8EC),
        textSelectionParams: PdfTextSelectionParams(enabled: widget.book.allowCopy),
        onViewerReady: (doc, _) => setState(() => _count = doc.pages.length),
        onPageChanged: _changed,
        pagePaintCallbacks: [_search.pageTextMatchPaintCallback],
        loadingBannerBuilder: (c, got, total) => Center(child: CircularProgressIndicator(value: total == null || total == 0 ? null : got / total)),
        errorBannerBuilder: (c, e, _, _) => StateMessage(icon: Icons.picture_as_pdf_outlined, title: c.t(isOffline(e) ? 'err_offline' : 'err_pdf'), action: c.t('retry'), onAction: () {
          setState(() => _url = _path = null);
          _open();
        }));
    Widget? viewer;
    if (_path != null) viewer = PdfViewer.file(_path!, controller: _pdf, initialPageNumber: _start, params: params);
    // Range access streams large files page by page instead of downloading everything first.
    if (_url != null) viewer = PdfViewer.uri(Uri.parse(_url!), controller: _pdf, initialPageNumber: _start, params: params, preferRangeAccess: true);
    final f = _filter(theme);
    return Scaffold(
        backgroundColor: col.bg,
        appBar: !_chrome
            ? null
            : AppBar(
                title: _searching
                    ? TextField(controller: _query, autofocus: true, textInputAction: TextInputAction.search, onSubmitted: (v) => v.trim().length < 2 ? null : _search.startTextSearch(v.trim(), caseInsensitive: true), decoration: InputDecoration(hintText: context.t('search_in_book'), border: InputBorder.none, enabledBorder: InputBorder.none, filled: false))
                    : Text(widget.book.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                actions: _searching
                    ? [
                        if (_search.isSearching) const Padding(padding: EdgeInsets.all(14), child: SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))),
                        if (_search.matches.isNotEmpty) ...[
                          Center(child: Text('${(_search.currentIndex ?? 0) + 1}/${_search.matches.length}', textDirection: TextDirection.ltr)),
                          IconButton(tooltip: context.t('previous'), onPressed: _search.goToPrevMatch, icon: const Icon(Icons.keyboard_arrow_up_rounded)),
                          IconButton(tooltip: context.t('next'), onPressed: _search.goToNextMatch, icon: const Icon(Icons.keyboard_arrow_down_rounded)),
                        ],
                        IconButton(tooltip: context.t('close'), onPressed: _closeSearch, icon: const Icon(Icons.close_rounded)),
                      ]
                    : [
                        IconButton(tooltip: context.t('search_in_book'), onPressed: _count == 0 ? null : () => setState(() => _searching = true), icon: const Icon(Icons.search_rounded)),
                        IconButton(tooltip: context.t('add_bookmark'), onPressed: _count == 0 ? null : () => _mark('bookmark'), icon: const Icon(Icons.bookmark_add_outlined)),
                      ]),
        body: _error != null
            ? StateMessage.error(context, _error!, _open)
            : viewer == null
                ? const Center(child: CircularProgressIndicator())
                : f == null
                    ? viewer
                    : ColorFiltered(colorFilter: f, child: viewer),
        floatingActionButton: _count == 0 ? null : FloatingActionButton.small(tooltip: context.t(_chrome ? 'full_screen' : 'show_controls'), onPressed: () => setState(() => _chrome = !_chrome), child: Icon(_chrome ? Icons.fullscreen_rounded : Icons.fullscreen_exit_rounded)),
        bottomNavigationBar: !_chrome || _count == 0
            ? null
            : BottomAppBar(
                height: 60, padding: EdgeInsets.zero,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  TextButton(onPressed: _goTo, child: Text('$_page / $_count', textDirection: TextDirection.ltr, semanticsLabel: '${context.t('page')} $_page / $_count')),
                  IconButton(tooltip: context.t('reading_settings'), onPressed: () => showModalBottomSheet<void>(context: context, builder: (_) => const ReaderSettingsSheet(textOptions: false)), icon: const Icon(Icons.brightness_6_outlined)),
                  IconButton(tooltip: context.t('add_note'), onPressed: () async {
                    final n = await askNote(context);
                    if (n != null && mounted) await _mark('note', note: n);
                  }, icon: const Icon(Icons.note_add_outlined)),
                  IconButton(
                      tooltip: context.t('marks'),
                      onPressed: () => showModalBottomSheet<void>(
                          context: context, isScrollControlled: true, useSafeArea: true,
                          builder: (_) => MarksSheet(
                              marks: _marks, place: (m) => '${context.t('page')} ${m.page ?? 1}', onOpen: (m) => _pdf.goToPage(pageNumber: m.page ?? 1),
                              onDelete: (m) => guard(context, () async {
                                    await _repo.deleteMark(m.id);
                                    if (mounted) setState(() => _marks = [..._marks]..remove(m));
                                  }))),
                      icon: const Icon(Icons.bookmarks_outlined)),
                  IconButton(tooltip: context.t('companion'), onPressed: () => openCompanion(context, book: widget.book, passage: _pageText), icon: const Icon(Icons.auto_awesome_outlined)),
                ])));
  }
}
