import 'dart:async';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/app_config.dart';
import '../../core/session.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/downloads.dart';
import '../../data/models.dart';
import '../billing/subscription_page.dart';
import '../explore/author_page.dart';
import '../reader/open_reader.dart';

class BookPage extends StatefulWidget {
  const BookPage({super.key, required this.book, this.hero});
  final Book book;
  final Object? hero;
  @override
  State<BookPage> createState() => _BookPageState();
}

/// Resolves a shared link or notification that only carries an id.
class BookByIdPage extends StatelessWidget {
  const BookByIdPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) => FutureBuilder(
      future: context.session.repo.book(id),
      builder: (c, s) => s.hasData ? BookPage(book: s.data!) : Scaffold(appBar: AppBar(), body: s.hasError ? StateMessage(icon: Icons.link_off_rounded, title: c.t(errorKey(s.error!))) : const ListSkeleton(count: 3)));
}

class _BookPageState extends State<BookPage> {
  late Book _book = widget.book;
  bool? _canRead;
  bool _saved = false, _favorite = false;
  Progress? _progress;
  List<ChapterRef> _chapters = const [];
  Object? _error;
  int _reviewsVersion = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = context.session.repo;
    try {
      final r = await (repo.book(_book.id), repo.canRead(_book.id), repo.myBook(_book.id), widget.book.isPdf ? Future.value(<ChapterRef>[]) : repo.chapters(_book.id)).wait;
      if (!mounted) return;
      setState(() {
        _book = r.$1;
        _canRead = r.$2;
        _saved = r.$3.saved;
        _favorite = r.$3.favorite;
        _progress = r.$3.progress;
        _chapters = r.$4;
        _error = null;
      });
    } catch (e) {
      final inner = e is ParallelWaitError ? _first(e) : e;
      if (mounted) setState(() => _error = inner);
    }
  }

  Object _first(ParallelWaitError e) {
    final errs = e.errors as (AsyncError?, AsyncError?, AsyncError?, AsyncError?);
    return (errs.$1 ?? errs.$2 ?? errs.$3 ?? errs.$4)?.error ?? e;
  }

  Future<void> _shelf({bool? saved, bool? favorite}) async {
    final old = (_saved, _favorite);
    setState(() {
      _saved = saved ?? _saved;
      _favorite = favorite ?? _favorite;
      if (_favorite && favorite == true) _saved = true;
      if (!_saved) _favorite = false;
    });
    if (!await guard(context, () => context.session.repo.setLibrary(_book.id, saved: _saved, favorite: _favorite)) && mounted) {
      setState(() {
        _saved = old.$1;
        _favorite = old.$2;
      });
    }
  }

  Future<void> _open({ChapterRef? at}) async {
    await openReader(context, _book, chapterId: at?.id);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), b = _book, premium = context.watch<Session>().isPremium;
    final locked = _canRead == false && !premium;
    final meta = <(String, String)>[
      if (b.publisher.isNotEmpty) ('publisher', b.publisher),
      ('book_language', AppSettings.languages[b.language] ?? b.language),
      if (b.pageCount != null) ('pages', '${b.pageCount}'),
      if (!b.isPdf && _chapters.isNotEmpty) ('chapters', '${_chapters.length}'),
      ('format', b.isPdf ? 'PDF' : context.t('format_text')),
      ('reads', '${b.readCount}'),
      ('rights', context.t('rights_${b.rights}')),
    ];
    return Scaffold(
        appBar: AppBar(actions: [
          IconButton(tooltip: context.t(_favorite ? 'unfavorite' : 'favorite'), onPressed: _canRead == null ? null : () => _shelf(favorite: !_favorite), icon: Icon(_favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: _favorite ? th.colorScheme.secondary : null)),
          if (b.status == 'published')
            IconButton(tooltip: context.t('share'), icon: const Icon(Icons.ios_share_rounded), onPressed: () => SharePlus.instance.share(ShareParams(text: '${b.title} — ${b.authorName}\n${AppConfig.backendUrl}/b/${b.id}', subject: b.title))),
          PopupMenuButton<String>(onSelected: (_) => reportDialog(context, 'book', b.id), itemBuilder: (_) => [PopupMenuItem(value: 'r', child: Text(context.t('report_book')))]),
        ]),
        body: RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
              Centered(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                    padding: const EdgeInsets.fromLTRB(Kawn.gap, 8, Kawn.gap, 0),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      BookCover(b, width: 132, hero: widget.hero),
                      const SizedBox(width: 18),
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        BookTitle(b, style: th.textTheme.headlineSmall),
                        if (b.authorName.isNotEmpty)
                          InkWell(onTap: () => push(context, AuthorPage(book: b)), child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(b.authorName, style: th.textTheme.titleSmall!.copyWith(color: th.colorScheme.primary)))),
                        Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [RatingLabel(b), if (b.ratingCount > 0) Text('(${b.ratingCount})', style: th.textTheme.bodySmall), b.isFree ? Text(context.t('free'), style: th.textTheme.labelMedium) : const PremiumTag()]),
                      ])),
                    ])),
                Padding(
                    padding: const EdgeInsets.fromLTRB(Kawn.gap, 20, Kawn.gap, 0),
                    child: _error != null && _canRead == null
                        ? Row(children: [Expanded(child: Text(context.t(errorKey(_error!)))), TextButton(onPressed: _load, child: Text(context.t('retry')))])
                        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            if (_progress != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Row(children: [Expanded(child: LinearProgressIndicator(value: _progress!.percent / 100, borderRadius: BorderRadius.circular(4))), const SizedBox(width: 10), Text('${_progress!.percent.round()}%')])),
                            if (locked) ...[
                              FilledButton.icon(onPressed: () => push(context, const SubscriptionPage()).then((_) => _load()), icon: const Icon(Icons.workspace_premium_outlined), label: Text(context.t('unlock_premium'))),
                              if (!b.isPdf && _chapters.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: OutlinedButton(onPressed: _open, child: Text(context.t('read_preview')))),
                            ] else
                              FilledButton.icon(onPressed: _canRead == null || (!b.isPdf && _chapters.isEmpty) ? null : _open, icon: const Icon(Icons.menu_book_rounded), label: Text(context.t(_progress == null ? 'start_reading' : 'continue_reading'))),
                            const SizedBox(height: 10),
                            Row(children: [
                              Expanded(child: OutlinedButton.icon(onPressed: _canRead == null ? null : () => _shelf(saved: !_saved), icon: Icon(_saved ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined), label: Text(context.t(_saved ? 'saved' : 'save_to_list'), maxLines: 1, overflow: TextOverflow.ellipsis))),
                              if (b.allowDownload && !locked) ...[const SizedBox(width: 10), Expanded(child: _DownloadButton(b))],
                            ]),
                          ])),
                if (b.description.isNotEmpty) ...[SectionTitle(context.t('about_book')), Padding(padding: const EdgeInsets.symmetric(horizontal: Kawn.gap), child: _Expandable(b.description))],
                SectionTitle(context.t('details')),
                for (final m in meta) Padding(padding: const EdgeInsets.symmetric(horizontal: Kawn.gap, vertical: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 130, child: Text(context.t(m.$1), style: TextStyle(color: th.colorScheme.onSurfaceVariant))), Expanded(child: Text(m.$2))])),
                if (b.tags.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(Kawn.gap, 10, Kawn.gap, 0), child: Wrap(spacing: 8, runSpacing: 6, children: [for (final t in b.tags) Chip(label: Text(t))])),
                if (_chapters.isNotEmpty) ...[
                  SectionTitle(context.t('contents')),
                  for (final c in _chapters.take(60))
                    ListTile(
                        title: Text(c.title), subtitle: c.wordCount > 0 ? Text(context.t('minutes', {'n': '${(c.wordCount / 200).ceil()}'})) : null, trailing: c.locked ? Icon(Icons.lock_outline_rounded, size: 20, semanticLabel: context.t('premium')) : null,
                        onTap: () => c.locked ? push(context, const SubscriptionPage()).then((_) => _load()) : _open(at: c)),
                ],
                if (b.status == 'published') Reviews(key: ValueKey(_reviewsVersion), book: b, onChanged: () {
                  _reviewsVersion++;
                  _load();
                }),
              ])),
            ])));
  }
}

class _Expandable extends StatefulWidget {
  const _Expandable(this.text);
  final String text;
  @override
  State<_Expandable> createState() => _ExpandableState();
}

class _ExpandableState extends State<_Expandable> {
  bool _open = false;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AnimatedSize(duration: const Duration(milliseconds: 200), alignment: Alignment.topCenter, child: Text(widget.text, textDirection: directionOf(widget.text), textAlign: startOf(context), maxLines: _open ? null : 5, overflow: _open ? null : TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge)),
        if (widget.text.length > 260) TextButton(onPressed: () => setState(() => _open = !_open), child: Text(context.t(_open ? 'show_less' : 'show_more'))),
      ]);
}

class _DownloadButton extends StatelessWidget {
  const _DownloadButton(this.book);
  final Book book;
  @override
  Widget build(BuildContext context) {
    final d = context.watch<Downloads>(), p = d.active[book.id];
    if (p != null) return OutlinedButton(onPressed: null, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, value: p > 0 ? p : null)), const SizedBox(width: 8), Text('${(p * 100).round()}%')]));
    if (d.has(book.id)) return OutlinedButton.icon(onPressed: () => d.remove(book), icon: const Icon(Icons.download_done_rounded), label: Text(context.t('downloaded'), maxLines: 1, overflow: TextOverflow.ellipsis));
    return OutlinedButton.icon(onPressed: () => guard(context, () => d.download(book), success: context.t('download_done')), icon: const Icon(Icons.download_rounded), label: Text(context.t('download'), maxLines: 1, overflow: TextOverflow.ellipsis));
  }
}

/// Hides a person's reviews and books from this reader. Returns whether it was done.
Future<bool> blockPerson(BuildContext context, String id, String name) async =>
    await confirm(context, title: context.t('block_q', {'name': name}), body: context.t('block_body'), action: context.t('block'), danger: true) &&
    context.mounted &&
    await guard(context, () => context.session.setBlocked(id, true), success: context.t('blocked_done'));

/// [quote] is attached for reports about text that is stored nowhere, such as an AI answer.
Future<void> reportDialog(BuildContext context, String type, String id, {String quote = ''}) async {
  const reasons = ['copyright', 'offensive', 'spam', 'wrong_info', 'other'];
  final details = TextEditingController();
  var reason = reasons.first;
  final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
          builder: (d, set) => AlertDialog(
                  title: Text(context.t('report')),
                  content: SingleChildScrollView(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                    DropdownButtonFormField(initialValue: reason, isExpanded: true, items: [for (final r in reasons) DropdownMenuItem(value: r, child: Text(context.t('reason_$r')))], onChanged: (v) => set(() => reason = v!)),
                    const SizedBox(height: 12),
                    TextField(controller: details, maxLines: 3, maxLength: 800, decoration: InputDecoration(labelText: context.t('details_optional'))),
                  ])),
                  actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.t('cancel'))), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.t('send')))])));
  final text = [details.text.trim(), if (quote.isNotEmpty) '«${quote.trim()}»'].where((x) => x.isNotEmpty).join('\n').characters.take(900).toString();
  if (ok == true && context.mounted) await guard(context, () => context.session.repo.report(type, id, text.isEmpty ? reason : '$reason: $text'), success: context.t('report_sent'));
}

class Reviews extends StatefulWidget {
  const Reviews({super.key, required this.book, required this.onChanged});
  final Book book;
  final VoidCallback onChanged;
  @override
  State<Reviews> createState() => _ReviewsState();
}

class _ReviewsState extends State<Reviews> {
  final _list = <Review>[];
  bool _loading = true, _more = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await context.session.repo.reviews(widget.book.id, offset: _list.length);
      if (mounted) {
        setState(() {
          _list.addAll(r);
          _more = r.length == 10;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _more = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _write(Review? mine) async {
    final text = TextEditingController(text: mine?.body);
    var stars = mine?.rating ?? 0;
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
            builder: (d, set) => AlertDialog(
                    title: Text(context.t('your_review')),
                    content: SingleChildScrollView(
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                      FittedBox(child: Row(children: [for (var i = 1; i <= 5; i++) IconButton(tooltip: '$i/5', isSelected: i <= stars, onPressed: () => set(() => stars = i), icon: Icon(i <= stars ? Icons.star_rounded : Icons.star_border_rounded, size: 34, color: Theme.of(context).colorScheme.secondary))])),
                      const SizedBox(height: 10),
                      TextField(controller: text, minLines: 3, maxLines: 6, maxLength: 1500, decoration: InputDecoration(hintText: context.t('review_hint'))),
                    ])),
                    actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.t('cancel'))), FilledButton(onPressed: stars == 0 ? null : () => Navigator.pop(d, true), child: Text(context.t('save')))])));
    if (ok != true || !mounted) return;
    if (await guard(context, () => context.session.repo.saveReview(widget.book.id, stars, text.text.trim(), existingId: mine?.id))) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), s = context.session, uid = s.repo.uid;
    final mine = _list.where((r) => r.userId == uid).firstOrNull, blocked = context.watch<Session>().repo.blocked;
    final shown = [for (final r in _list) if (!blocked.contains(r.userId)) r];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(context.t('reviews')),
      Padding(padding: const EdgeInsets.symmetric(horizontal: Kawn.gap), child: OutlinedButton.icon(onPressed: _loading && _list.isEmpty ? null : () => _write(mine), icon: const Icon(Icons.rate_review_outlined), label: Text(context.t(mine == null ? 'write_review' : 'edit_review')))),
      if (!_loading && shown.isEmpty && !_more) Padding(padding: const EdgeInsets.all(Kawn.gap), child: Text(context.t('no_reviews'), style: TextStyle(color: th.colorScheme.onSurfaceVariant))),
      for (final r in shown)
        Padding(
            padding: const EdgeInsets.fromLTRB(Kawn.gap, 16, 4, 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Avatar(name: r.name, url: r.avatarUrl, size: 38),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.name, style: th.textTheme.titleSmall),
                Row(children: [
                  Semantics(label: '${r.rating}/5', child: Row(children: [for (var i = 1; i <= 5; i++) Icon(i <= r.rating ? Icons.star_rounded : Icons.star_border_rounded, size: 15, color: th.colorScheme.secondary)])),
                  const SizedBox(width: 8),
                  Flexible(child: Text(shortDate(context, r.createdAt), style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)))
                ]),
                if (r.body.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(r.body, textDirection: directionOf(r.body), textAlign: startOf(context))),
                if (r.hidden) Text(context.t('hidden_by_admin'), style: TextStyle(color: th.colorScheme.error)),
              ])),
              PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'report') return reportDialog(context, 'review', r.id);
                    if (v == 'report_user') return reportDialog(context, 'user', r.userId, quote: r.name);
                    if (v == 'block') {
                      await blockPerson(context, r.userId, r.name);
                      return;
                    }
                    if (v == 'delete') {
                      if (await guard(context, () => s.repo.deleteReview(r.id))) widget.onChanged();
                    } else if (await guard(context, () => s.repo.adminHide('review', r.id, !r.hidden))) {
                      widget.onChanged();
                    }
                  },
                  itemBuilder: (_) => [
                        if (r.userId == uid || s.account?.isAdmin == true) PopupMenuItem(value: 'delete', child: Text(context.t('delete'))),
                        if (r.userId != uid) for (final k in const ['report', 'report_user', 'block']) PopupMenuItem(value: k, child: Text(context.t(k == 'report' ? 'report_review' : k))),
                        if (s.account?.isAdmin == true) PopupMenuItem(value: 'hide', child: Text(context.t(r.hidden ? 'unhide' : 'hide'))),
                      ]),
            ])),
      if (_loading) const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator())),
      if (_more && !_loading) Center(child: TextButton(onPressed: _load, child: Text(context.t('load_more')))),
    ]);
  }
}
