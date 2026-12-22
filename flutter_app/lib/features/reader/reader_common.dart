import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../ai/book_companion.dart';

typedef ReaderColors = ({Color bg, Color fg, Color accent});
ReaderColors readerColors(ReaderTheme t) => switch (t) {
      ReaderTheme.paper => (bg: const Color(0xFFFDFDFB), fg: const Color(0xFF1D1F26), accent: Kawn.vermilion),
      ReaderTheme.sepia => (bg: const Color(0xFFF3E8D3), fg: const Color(0xFF3B2F22), accent: const Color(0xFF9A3A1E)),
      ReaderTheme.night => (bg: const Color(0xFF0D0F14), fg: const Color(0xFFC9CCD6), accent: Kawn.vermilionLight),
    };
ReaderTheme effectiveTheme(BuildContext c) => c.watch<AppSettings>().readerTheme ?? (Theme.of(c).brightness == Brightness.dark ? ReaderTheme.night : ReaderTheme.paper);

/// Strips Arabic diacritics and unifies letter forms so in-book search is forgiving. Keeps a map back to the original offsets.
({String text, List<int> map}) foldForSearch(String s) {
  final out = StringBuffer(), map = <int>[];
  for (var i = 0; i < s.length; i++) {
    final u = s.codeUnitAt(i);
    if ((u >= 0x064B && u <= 0x0652) || u == 0x0670 || u == 0x0640) continue;
    final ch = switch (s[i]) { 'أ' || 'إ' || 'آ' || 'ٱ' => 'ا', 'ى' => 'ي', 'ة' => 'ه', 'ؤ' => 'و', 'ئ' => 'ي', final c => c.toLowerCase() };
    out.write(ch.length == 1 ? ch : s[i]);
    map.add(i);
  }
  return (text: out.toString(), map: map);
}

class SearchHit {
  const SearchHit(this.paragraph, this.start, this.end);
  final int paragraph, start, end;
}

List<SearchHit> findInParagraphs(List<String> paragraphs, String query, {int max = 500}) {
  final q = foldForSearch(query.trim()).text;
  if (q.isEmpty) return const [];
  final hits = <SearchHit>[];
  for (var p = 0; p < paragraphs.length && hits.length < max; p++) {
    final f = foldForSearch(paragraphs[p]);
    for (var i = f.text.indexOf(q); i >= 0 && hits.length < max; i = f.text.indexOf(q, i + q.length)) {
      hits.add(SearchHit(p, f.map[i], f.map[i + q.length - 1] + 1));
    }
  }
  return hits;
}

class ReaderSettingsSheet extends StatelessWidget {
  const ReaderSettingsSheet({super.key, this.textOptions = true});
  final bool textOptions;
  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppSettings>(), cur = effectiveTheme(context);
    Widget slider(String key, double v, double min, double max, ValueChanged<double> set, {int divisions = 11}) => Row(children: [
          SizedBox(width: 104, child: Text(context.t(key))),
          Expanded(child: Semantics(label: context.t(key), child: Slider(value: v.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: set))),
        ]);
    return SafeArea(
        child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                for (final t in ReaderTheme.values)
                  Expanded(
                      child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Semantics(
                              selected: t == cur, button: true,
                              child: InkWell(
                                  borderRadius: BorderRadius.circular(12), onTap: () => s.readerTheme = t,
                                  child: Container(
                                      height: 64, alignment: Alignment.center,
                                      decoration: BoxDecoration(color: readerColors(t).bg, borderRadius: BorderRadius.circular(12), border: Border.all(width: t == cur ? 2.5 : 1, color: t == cur ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant)),
                                      child: Text(context.t('theme_${t.name}'), style: TextStyle(color: readerColors(t).fg))))))),
              ]),
              if (textOptions) ...[
                const SizedBox(height: 12),
                slider('font_size', s.fontSize, 14, 36, (v) => s.fontSize = v),
                slider('line_spacing', s.lineHeight, 1.4, 2.6, (v) => s.lineHeight = v, divisions: 6),
                slider('margins', s.margin, 8, 72, (v) => s.margin = v, divisions: 8),
                SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(context.t('book_font')), value: s.serif, onChanged: (v) => s.serif = v),
              ],
            ])));
  }
}

Future<String?> askNote(BuildContext context, {String? quote}) {
  final c = TextEditingController();
  return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
              title: Text(context.t('add_note')),
              content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (quote != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(quote, maxLines: 3, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall)),
                TextField(controller: c, autofocus: true, minLines: 3, maxLines: 6, maxLength: 2000, decoration: InputDecoration(hintText: context.t('note_hint'))),
              ])),
              actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.t('cancel'))), FilledButton(onPressed: () => c.text.trim().isEmpty ? null : Navigator.pop(d, c.text.trim()), child: Text(context.t('save')))]));
}

/// Bookmarks, highlights and notes of one book.
class MarksSheet extends StatefulWidget {
  const MarksSheet({super.key, required this.marks, required this.onOpen, required this.onDelete, required this.place});
  final List<Mark> marks;
  final void Function(Mark) onOpen;
  final Future<bool> Function(Mark) onDelete;
  final String Function(Mark) place;
  @override
  State<MarksSheet> createState() => _MarksSheetState();
}

class _MarksSheetState extends State<MarksSheet> {
  late final _marks = [...widget.marks];
  @override
  Widget build(BuildContext context) {
    if (_marks.isEmpty) return SizedBox(height: 280, child: StateMessage(icon: Icons.bookmarks_outlined, title: context.t('no_marks'), body: context.t('no_marks_body')));
    return DraggableScrollableSheet(
        expand: false,
        builder: (_, sc) => ListView(controller: sc, children: [
              for (final m in _marks)
                ListTile(
                    leading: Icon(switch (m.kind) { 'note' => Icons.sticky_note_2_outlined, 'highlight' => Icons.border_color_rounded, _ => Icons.bookmark_rounded }),
                    title: Text(m.note ?? m.text ?? widget.place(m), maxLines: 3, overflow: TextOverflow.ellipsis),
                    subtitle: Text([widget.place(m), shortDate(context, m.createdAt)].join(context.t('comma'))),
                    onTap: () {
                      Navigator.pop(context);
                      widget.onOpen(m);
                    },
                    trailing: IconButton(tooltip: context.t('delete'), icon: const Icon(Icons.delete_outline_rounded), onPressed: () async {
                      if (await widget.onDelete(m) && mounted) setState(() => _marks.remove(m));
                    })),
            ]));
  }
}

Future<void> openCompanion(BuildContext context, {required Book book, String? chapterId, required Future<String> Function() passage, String? selected}) =>
    showModalBottomSheet(context: context, isScrollControlled: true, useSafeArea: true, builder: (_) => BookCompanion(book: book, chapterId: chapterId, passage: passage, selected: selected));

Future<void> copyText(BuildContext c, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (c.mounted) toast(c, c.t('copied'));
}
