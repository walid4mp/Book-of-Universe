import 'package:provider/provider.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/downloads.dart';
import '../../data/models.dart';
import '../book/book_page.dart';
import '../reader/open_reader.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key, required this.onExplore});
  final VoidCallback onExplore;
  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo;
    Widget empty(IconData i, String k) => StateMessage(icon: i, title: context.t(k), body: context.t('${k}_body'), action: context.t('explore_books'), onAction: onExplore);
    return DefaultTabController(
        length: 4,
        child: Scaffold(
            appBar: AppBar(title: Text(context.t('my_library')), bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [for (final k in ['tab_reading', 'tab_saved', 'tab_favorites', 'tab_downloads']) Tab(text: context.t(k))])),
            body: TabBarView(children: [
              PagedList<Shelved>(load: (o) => repo.history(offset: o), empty: empty(Icons.menu_book_rounded, 'empty_reading'), item: (c, x, _) => ProgressTile(x)),
              PagedList<Book>(load: (o) => repo.libraryBooks(offset: o), empty: empty(Icons.bookmark_border_rounded, 'empty_saved'), item: (c, b, reload) => BookTile(b, onTap: () => push(c, BookPage(book: b)).then((_) => reload()))),
              PagedList<Book>(load: (o) => repo.libraryBooks(favorites: true, offset: o), empty: empty(Icons.favorite_border_rounded, 'empty_favorites'), item: (c, b, reload) => BookTile(b, onTap: () => push(c, BookPage(book: b)).then((_) => reload()))),
              const _DownloadsTab(),
            ])));
  }
}

class ProgressTile extends StatelessWidget {
  const ProgressTile(this.item, {super.key});
  final Shelved item;
  @override
  Widget build(BuildContext context) {
    final p = item.progress!;
    return BookTile(item.book,
        onTap: () => openReader(context, item.book),
        trailing: IconButton(tooltip: context.t('details'), onPressed: () => push(context, BookPage(book: item.book)), icon: const Icon(Icons.info_outline_rounded)),
        below: Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [Expanded(child: LinearProgressIndicator(value: p.percent / 100, borderRadius: BorderRadius.circular(4))), const SizedBox(width: 10), Text(p.percent >= 100 ? context.t('finished') : '${p.percent.round()}%', style: Theme.of(context).textTheme.labelMedium)])));
  }
}

class _DownloadsTab extends StatelessWidget {
  const _DownloadsTab();
  @override
  Widget build(BuildContext context) {
    final d = context.watch<Downloads>(), list = d.books;
    if (list.isEmpty) return StateMessage(icon: Icons.download_for_offline_outlined, title: context.t('empty_downloads'), body: context.t('empty_downloads_body'));
    return ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
      for (final b in list)
        BookTile(b,
            onTap: () => openReader(context, b),
            trailing: IconButton(
                tooltip: context.t('remove_download'),
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  if (await confirm(context, title: context.t('remove_download_q'), body: b.title, action: context.t('remove'), danger: true)) await d.remove(b);
                })),
    ]);
  }
}
