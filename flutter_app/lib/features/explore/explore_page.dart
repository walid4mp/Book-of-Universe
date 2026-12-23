import 'dart:async';
import 'package:provider/provider.dart';
import '../../core/session.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../book/book_page.dart';

/// Looks like a field, opens the real search. Kept separate so Home stays light.
class SearchLaunch extends StatelessWidget {
  const SearchLaunch({super.key, required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Semantics(
        button: true,
        child: Material(
            color: s.surfaceContainerLow,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Kawn.radius), side: BorderSide(color: s.outlineVariant)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.all(15), child: Row(children: [Icon(Icons.search_rounded, color: s.onSurfaceVariant), const SizedBox(width: 10), Expanded(child: Text(context.t('search_hint'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: s.onSurfaceVariant)))])))));
  }
}

class ExploreController extends ChangeNotifier {
  SearchFilter filter = const SearchFilter();
  bool focus = false;
  void open(SearchFilter f, {bool focus = false}) {
    filter = f;
    this.focus = focus;
    notifyListeners();
  }
}

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key, required this.controller});
  final ExploreController controller;
  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final _text = TextEditingController(), _focus = FocusNode();
  late SearchFilter _f = widget.controller.filter;
  List<Category> _cats = const [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_external);
    context.session.repo.categories().then((v) {
      if (mounted) setState(() => _cats = v);
    }, onError: (_) {});
    if (widget.controller.focus) WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _external() {
    setState(() {
      _f = widget.controller.filter;
      _text.text = _f.query;
    });
    if (widget.controller.focus) _focus.requestFocus();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_external);
    _debounce?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _set(SearchFilter f) => setState(() => _f = f);

  @override
  Widget build(BuildContext context) {
    final lang = context.watch<AppSettings>().lang;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('explore'))),
        body: Column(children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(Kawn.gap, 4, Kawn.gap, 8),
              child: TextField(
                  controller: _text, focusNode: _focus, textInputAction: TextInputAction.search,
                  onChanged: (v) {
                    _debounce?.cancel();
                    _debounce = Timer(const Duration(milliseconds: 400), () => mounted ? _set(_f.copyWith(query: v.trim())) : null);
                  },
                  onSubmitted: (v) {
                    _debounce?.cancel();
                    _set(_f.copyWith(query: v.trim()));
                  },
                  decoration: InputDecoration(
                      hintText: context.t('search_hint'), prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (_f.query.isNotEmpty)
                          IconButton(
                              tooltip: context.t('clear'),
                              onPressed: () {
                                _text.clear();
                                _set(_f.copyWith(query: ''));
                              },
                              icon: const Icon(Icons.close_rounded)),
                        IconButton(tooltip: context.t('filters'), onPressed: () => _filters(lang), icon: Badge(isLabelVisible: _f.activeCount > 0, label: Text('${_f.activeCount}'), child: const Icon(Icons.tune_rounded))),
                      ])))),
          if (_cats.isNotEmpty)
            SizedBox(
                height: 48,
                child: ListView.separated(
                    scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Kawn.gap), itemCount: _cats.length, separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => ChoiceChip(label: Text(_cats[i].name(lang)), selected: _f.category == _cats[i].id, onSelected: (on) => _set(_f.copyWith(category: () => on ? _cats[i].id : null))))),
          Expanded(
              child: PagedList<Book>(
                  pairWhenWide: true,
                  key: ValueKey((_f.query, _f.category, _f.language, _f.free, _f.format, _f.sort)), load: (o) => context.session.repo.search(_f, offset: o), item: (c, b, _) => c.watch<Session>().repo.hides(b) ? const SizedBox.shrink() : BookTile(b, onTap: () => push(c, BookPage(book: b))),
                  empty: StateMessage(icon: Icons.search_off_rounded, title: context.t('no_results'), body: context.t('no_results_body'), action: _f.activeCount > 0 || _f.query.isNotEmpty ? context.t('clear_filters') : null, onAction: () {
                    _text.clear();
                    _set(const SearchFilter());
                  }))),
        ]));
  }

  Future<void> _filters(String lang) async {
    final r = await showModalBottomSheet<SearchFilter>(context: context, isScrollControlled: true, builder: (_) => _FilterSheet(_f));
    if (r != null) _set(r);
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet(this.initial);
  final SearchFilter initial;
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late SearchFilter _f = widget.initial;
  Widget _group<T>(String title, Map<T, String> options, T value, SearchFilter Function(T) apply) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
        Wrap(spacing: 8, runSpacing: 4, children: [for (final o in options.entries) ChoiceChip(label: Text(o.value), selected: value == o.key, onSelected: (_) => setState(() => _f = apply(o.key)))]),
      ]);

  @override
  Widget build(BuildContext context) => SafeArea(
      child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _group(context.t('sort'), {for (final k in ['relevance', 'newest', 'popular', 'rating', 'title']) k: context.t('sort_$k')}, _f.sort, (v) => _f.copyWith(sort: v)),
            _group<String?>(context.t('book_language'), {null: context.t('all'), ...AppSettings.languages}, _f.language, (v) => _f.copyWith(language: () => v)),
            _group<bool?>(context.t('access'), {null: context.t('all'), true: context.t('free'), false: context.t('premium')}, _f.free, (v) => _f.copyWith(free: () => v)),
            _group<String?>(context.t('format'), {null: context.t('all'), 'text': context.t('format_text'), 'pdf': 'PDF'}, _f.format, (v) => _f.copyWith(format: () => v)),
            const SizedBox(height: 22),
            FilledButton(onPressed: () => Navigator.pop(context, _f), child: Text(context.t('show_results'))),
          ])));
}
