import 'package:provider/provider.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../book/book_page.dart';

/// An author is either a registered writer (followable) or a catalogue entry managed by the library.
class AuthorPage extends StatelessWidget {
  const AuthorPage({super.key, required this.book});
  final Book book;
  @override
  Widget build(BuildContext context) {
    final repo = context.watch<Session>().repo, catalog = book.catalogAuthorId != null, person = !catalog && book.authorId != repo.uid, blocked = repo.hides(book);
    return Scaffold(
        appBar: AppBar(title: Text(book.authorName), actions: [
          if (person)
            PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'report_user') {
                    reportDialog(context, 'user', book.authorId, quote: book.authorName);
                  } else if (blocked) {
                    guard(context, () => context.session.setBlocked(book.authorId, false));
                  } else {
                    blockPerson(context, book.authorId, book.authorName);
                  }
                },
                itemBuilder: (_) => [for (final k in ['report_user', blocked ? 'unblock' : 'block']) PopupMenuItem(value: k, child: Text(context.t(k)))]),
        ]),
        body: Loader(
            load: () async {
              final person = catalog ? await repo.db.from('authors').select().eq('id', book.catalogAuthorId!).maybeSingle() : await repo.db.from('profiles').select('display_name,bio,avatar_url').eq('id', book.authorId).maybeSingle();
              final books = await repo.db.from('books').select().eq(catalog ? 'catalog_author_id' : 'author_id', catalog ? book.catalogAuthorId! : book.authorId).eq('status', 'published').order('published_at').limit(100);
              final follows = !catalog && book.authorId != repo.uid && await repo.isFollowing(book.authorId);
              return (bio: '${person?['bio'] ?? ''}', photo: (person?['photo_url'] ?? person?['avatar_url']) as String?, follows: follows, books: [for (final b in books.map(Book.fromJson)) if (catalog || b.catalogAuthorId == null) b]);
            },
            builder: (c, d, reload) => ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                  Centered(
                      child: Column(children: [
                    const SizedBox(height: 16),
                    Avatar(name: book.authorName, url: d.photo, size: 92),
                    const SizedBox(height: 12),
                    Text(book.authorName, style: Theme.of(c).textTheme.headlineSmall, textAlign: TextAlign.center),
                    if (d.bio.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 0), child: Text(d.bio, textDirection: directionOf(d.bio), textAlign: TextAlign.center)),
                    if (person && !blocked)
                      Padding(padding: const EdgeInsets.only(top: 14), child: BusyButton(outlined: d.follows, icon: d.follows ? Icons.check_rounded : Icons.person_add_alt_rounded, label: c.t(d.follows ? 'following' : 'follow'), onPressed: () async {
                        if (await guard(c, () => repo.setFollowing(book.authorId, !d.follows))) await reload();
                      })),
                    SectionTitle(c.t('books')),
                    if (blocked) Padding(padding: const EdgeInsets.all(Kawn.gap), child: Text(c.t('blocked_note'), textAlign: TextAlign.center)) else for (final b in d.books) BookTile(b, onTap: () => push(c, BookPage(book: b))),
                  ])),
                ])));
  }
}
