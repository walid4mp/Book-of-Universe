import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../account/account_page.dart' show askText;
import '../book/book_page.dart';
import 'book_editor.dart';

/// A writer's own works and where each stands in the review process.
class StudioPage extends StatefulWidget {
  const StudioPage({super.key});
  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  int _v = 0;
  Future<void> _edit(Book? b) async {
    await push(context, BookEditor(book: b));
    if (mounted) setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo, th = Theme.of(context);
    return Scaffold(
        appBar: AppBar(title: Text(context.t('studio'))),
        floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(null), icon: const Icon(Icons.add_rounded), label: Text(context.t('new_book'))),
        body: Loader(
            key: ValueKey(_v), load: repo.myBooks,
            builder: (c, books, reload) => books.isEmpty
                ? ListView(children: [SizedBox(height: 420, child: StateMessage(icon: Icons.history_edu_rounded, title: c.t('studio_empty'), body: c.t('studio_empty_body')))])
                : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
                    for (final b in books)
                      Centered(
                          child: BookTile(b,
                              onTap: () => b.isEditable ? _edit(b) : push(c, BookPage(book: b)),
                              below: Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text(c.t('status_${b.status}'), style: th.textTheme.labelMedium!.copyWith(color: b.status == 'revision_required' || b.status == 'rejected' ? th.colorScheme.error : th.colorScheme.primary, fontWeight: FontWeight.w600)),
                                    if (b.status == 'revision_required' || b.status == 'rejected')
                                      TextButton(
                                          onPressed: () async {
                                            Json? r;
                                            if (!await guard(c, () async => r = await repo.lastReview(b.id)) || !c.mounted) return;
                                            final reviews = r?['editorial_reviews'] as List? ?? const [];
                                            final report = reviews.isEmpty ? '' : '${reviews.last['report']}';
                                            showDialog<void>(context: c, builder: (d) => AlertDialog(title: Text(c.t('review_report')), content: SingleChildScrollView(child: SelectableText(report.trim().isEmpty ? c.t('no_report') : report)), actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(c.t('close')))]));
                                          },
                                          child: Text(c.t('review_report'))),
                                    if (b.isEditable)
                                      BusyButton(
                                          outlined: true, label: c.t('submit_review'), icon: Icons.send_rounded,
                                          onPressed: () async {
                                            final note = await askText(c, title: c.t('submit_review'), body: c.t('submit_review_body'), label: c.t('note_to_committee'), action: c.t('send'), maxLength: 1000, lines: 2);
                                            if (note != null && c.mounted && await guard(c, () => repo.submitBook(b.id, note), success: c.t('submitted_ok'))) await reload();
                                          }),
                                    if (b.status == 'approved')
                                      BusyButton(
                                          label: c.t('publish'), icon: Icons.public_rounded,
                                          onPressed: () async {
                                            if (await confirm(c, title: c.t('publish_q'), body: b.title, action: c.t('publish')) && c.mounted && await guard(c, () => repo.publishBook(b.id), success: c.t('published_ok'))) await reload();
                                          }),
                                  ])))),
                  ])));
  }
}
