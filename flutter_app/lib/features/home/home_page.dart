import 'package:provider/provider.dart';
import '../../core/session.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../billing/ad_banner.dart';
import '../billing/subscription_page.dart';
import '../book/book_page.dart';
import '../explore/explore_page.dart';
import '../notifications/notifications_page.dart';
import '../reader/open_reader.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.onExplore});
  final void Function(SearchFilter filter, {bool focus}) onExplore;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>(), th = Theme.of(context);
    final hour = DateTime.now().hour;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('app_name')), actions: [
          IconButton(
              tooltip: context.t('notifications'),
              onPressed: () => push(context, const NotificationsPage()),
              icon: Badge(isLabelVisible: s.unread > 0, label: Text('${s.unread > 99 ? '99+' : s.unread}'), child: const Icon(Icons.notifications_none_rounded))),
          const SizedBox(width: 8),
        ]),
        body: Column(children: [
          Expanded(
              child: Loader(
                  key: ValueKey(s.account?.id),
                  load: s.repo.home,
                  skeleton: const _HomeSkeleton(),
                  builder: (c, r, reload) {
                    final f = r.feed;
                    List<Book> of(String k) => [for (final b in f.sections[k]!) if (!s.repo.hides(b)) b];
                    final hero = of('featured').firstOrNull;
                    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                      Padding(
                          padding: const EdgeInsets.fromLTRB(Kawn.gap, 8, Kawn.gap, 16),
                          child: Text('${c.t(hour < 12 ? 'good_morning' : 'good_evening')}${(s.account?.name ?? '').isEmpty ? '' : (c.t('comma') + s.account!.name)}', style: th.textTheme.headlineSmall)),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: Kawn.gap), child: SearchLaunch(onTap: () => onExplore(const SearchFilter(), focus: true))),
                      if (r.stale) Padding(padding: const EdgeInsets.fromLTRB(Kawn.gap, 12, Kawn.gap, 0), child: Row(children: [const Icon(Icons.wifi_off_rounded, size: 18), const SizedBox(width: 8), Expanded(child: Text(c.t('offline_copy'), style: th.textTheme.bodySmall))])),
                      if (f.reading.isNotEmpty) ...[SectionTitle(c.t('continue_reading')), for (final x in f.reading.take(2)) ContinueCard(x)],
                      if (hero != null) ...[const SizedBox(height: 28), FeaturedCard(hero)],
                      if (f.isEmpty) SizedBox(height: 340, child: StateMessage(icon: Icons.auto_stories_outlined, title: c.t('catalog_empty'), body: c.t('catalog_empty_body'))),
                      _shelf(c, 'featured_more', of('featured').skip(1).toList(), null),
                      _shelf(c, 'recommended', of('recommended'), null),
                      _shelf(c, 'most_read', of('most_read'), const SearchFilter(sort: 'popular')),
                      if (f.categories.isNotEmpty) ...[
                        SectionTitle(c.t('categories')),
                        Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Kawn.gap),
                            child: Wrap(spacing: 8, runSpacing: 4, children: [for (final cat in f.categories) ActionChip(label: Text(cat.name(c.watch<AppSettings>().lang)), onPressed: () => onExplore(SearchFilter(category: cat.id)))])),
                      ],
                      _shelf(c, 'newest', of('newest'), const SearchFilter(sort: 'newest')),
                      _shelf(c, 'top_rated', of('top_rated'), const SearchFilter(sort: 'rating')),
                      if (s.canSubscribe && !s.isPremium && s.account != null) const PremiumPrompt(),
                      _shelf(c, 'premium_books', of('premium'), const SearchFilter(free: false)),
                      _shelf(c, 'free_books', of('free'), const SearchFilter(free: true)),
                    ]);
                  })),
          const KawnAdBanner(),
        ]));
  }

  Widget _shelf(BuildContext c, String key, List<Book> books, SearchFilter? more) => books.isEmpty ? const SizedBox.shrink() : BookShelf(title: c.t(key), id: key, books: books, onMore: more == null ? null : () => onExplore(more));
}

class BookShelf extends StatelessWidget {
  const BookShelf({super.key, required this.title, required this.id, required this.books, this.onMore});
  final String title, id;
  final List<Book> books;
  final VoidCallback? onMore;
  static const w = 124.0;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), scale = MediaQuery.textScalerOf(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionTitle(title, onMore: onMore),
      SizedBox(
          height: w * 1.48 + 14 + scale.scale(74),
          child: ListView.separated(
              scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: Kawn.gap), itemCount: books.length, separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (c, i) {
                final b = books[i];
                return Semantics(
                    button: true,
                    child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => push(c, BookPage(book: b, hero: '$id${b.id}')),
                        child: SizedBox(
                            width: w,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              BookCover(b, width: w, hero: '$id${b.id}'),
                              const SizedBox(height: 8),
                              BookTitle(b, maxLines: 1, style: th.textTheme.titleSmall),
                              Text(b.authorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)),
                              Row(children: [RatingLabel(b), if (b.ratingCount > 0 && !b.isFree) const SizedBox(width: 8), if (!b.isFree) const Flexible(child: PremiumTag())]),
                            ]))));
              })),
    ]);
  }
}

class ContinueCard extends StatelessWidget {
  const ContinueCard(this.item, {super.key});
  final Shelved item;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), p = item.progress?.percent ?? 0;
    return Padding(
        padding: const EdgeInsets.fromLTRB(Kawn.gap, 0, Kawn.gap, 10),
        child: Card(
            child: InkWell(
                onTap: () => openReader(context, item.book),
                child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      BookCover(item.book, width: 54),
                      const SizedBox(width: 14),
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(item.book.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: th.textTheme.titleMedium),
                        Text(item.book.authorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)),
                        const SizedBox(height: 10),
                        Row(children: [Expanded(child: LinearProgressIndicator(value: p / 100, borderRadius: BorderRadius.circular(4), semanticsLabel: context.t('progress'))), const SizedBox(width: 10), Text('${p.round()}%', style: th.textTheme.labelMedium)]),
                      ])),
                      const SizedBox(width: 6),
                      Icon(Icons.play_circle_fill_rounded, size: 36, color: th.colorScheme.primary),
                    ])))));
  }
}

class FeaturedCard extends StatelessWidget {
  const FeaturedCard(this.book, {super.key});
  final Book book;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    final label = book.isBookOfWeek ? 'book_of_week' : book.isEditorsPick ? 'editors_pick' : 'featured_book';
    return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Kawn.gap),
        child: Card(
            color: Kawn.lapisDeep,
            child: InkWell(
                onTap: () => push(context, BookPage(book: book, hero: 'hero${book.id}')),
                child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      BookCover(book, width: 112, hero: 'hero${book.id}'),
                      const SizedBox(width: 18),
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(context.t(label), style: th.textTheme.labelLarge!.copyWith(color: Kawn.vermilionLight)),
                        const SizedBox(height: 4),
                        BookTitle(book, maxLines: 2, style: th.textTheme.headlineSmall!.copyWith(color: Colors.white)),
                        Text(book.authorName, maxLines: 1, overflow: TextOverflow.ellipsis, style: th.textTheme.bodyMedium!.copyWith(color: Colors.white.withValues(alpha: .85))),
                        const SizedBox(height: 8),
                        Text(book.description, textDirection: directionOf(book.description), textAlign: startOf(context), maxLines: 3, overflow: TextOverflow.ellipsis, style: th.textTheme.bodySmall!.copyWith(color: Colors.white.withValues(alpha: .8))),
                      ])),
                    ])))));
  }
}

class PremiumPrompt extends StatelessWidget {
  const PremiumPrompt({super.key});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(Kawn.gap, 28, Kawn.gap, 0),
      child: Card(
          child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10), leading: Icon(Icons.workspace_premium_outlined, size: 30, color: Theme.of(context).colorScheme.secondary), title: Text(context.t('premium_prompt')), subtitle: Text(context.t('premium_prompt_body')),
              onTap: () => push(context, const SubscriptionPage()))));
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();
  @override
  Widget build(BuildContext context) => Semantics(
      label: context.t('loading'),
      child: ListView(physics: const NeverScrollableScrollPhysics(), padding: const EdgeInsets.all(Kawn.gap), children: [
        const Skeleton(width: 200, height: 26),
        const SizedBox(height: 20),
        const Skeleton(height: 52, radius: 14),
        const SizedBox(height: 32),
        const Skeleton(height: 190, radius: 14),
        for (var i = 0; i < 2; i++) ...[
          const SizedBox(height: 32),
          const Skeleton(width: 140, height: 20),
          const SizedBox(height: 14),
          SizedBox(height: 184, child: ListView.separated(scrollDirection: Axis.horizontal, physics: const NeverScrollableScrollPhysics(), itemCount: 5, separatorBuilder: (_, _) => const SizedBox(width: 14), itemBuilder: (_, _) => const Skeleton(width: 124, height: 184))),
        ],
      ]));
}
