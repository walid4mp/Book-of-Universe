import 'package:provider/provider.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../account/account_page.dart' show pickImageUrl;
import '../writing/book_editor.dart';

class AdminBooksPage extends StatefulWidget {
  const AdminBooksPage({super.key});
  @override
  State<AdminBooksPage> createState() => _AdminBooksPageState();
}

class _AdminBooksPageState extends State<AdminBooksPage> {
  String _q = '';
  String? _status;
  int _v = 0;
  Future<void> _edit(Book? b) async {
    await push(context, BookEditor(book: b, admin: true));
    if (mounted) setState(() => _v++);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('admin_books'))),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(null), icon: const Icon(Icons.add_rounded), label: Text(context.t('new_book'))),
      body: PagedList<Book>(
          key: ValueKey((_q, _status, _v)), pageSize: 30, load: (o) => context.session.repo.adminBooks(q: _q, status: _status, offset: o),
          header: Padding(
              padding: const EdgeInsets.fromLTRB(Kawn.gap, 4, Kawn.gap, 4),
              child: Row(children: [
                Expanded(child: TextFormField(initialValue: _q, textInputAction: TextInputAction.search, onFieldSubmitted: (v) => setState(() => _q = v.trim()), decoration: InputDecoration(hintText: context.t('search_title'), prefixIcon: const Icon(Icons.search_rounded)))),
                PopupMenuButton<String>(tooltip: context.t('status'), icon: Badge(isLabelVisible: _status != null, child: const Icon(Icons.filter_list_rounded)), onSelected: (v) => setState(() => _status = v.isEmpty ? null : v), itemBuilder: (_) => [PopupMenuItem(value: '', child: Text(context.t('all'))), for (final s in bookStatuses) PopupMenuItem(value: s, child: Text(context.t('status_$s')))]),
              ])),
          empty: StateMessage(icon: Icons.menu_book_outlined, title: context.t('no_results')),
          item: (c, b, _) => BookTile(b, onTap: () => _edit(b), below: Text([c.t('status_${b.status}'), if (b.isFeatured) c.t('is_featured')].join(c.t('comma')), style: Theme.of(c).textTheme.labelMedium!.copyWith(color: Theme.of(c).colorScheme.primary)))));
}

/// Small edit form for catalogue rows. Returns true when saved.
class RowForm extends StatefulWidget {
  const RowForm({super.key, required this.title, required this.fields, required this.initial, required this.save, this.numeric = const {}, this.optional = const {}, this.flags = const [], this.photo, this.multiline = const {}});
  final String title;
  final List<String> fields, flags;
  final Set<String> numeric, optional, multiline;
  final String? photo;
  final Json initial;
  final Future<void> Function(Json) save;
  @override
  State<RowForm> createState() => _RowFormState();
}

class _RowFormState extends State<RowForm> {
  final _form = GlobalKey<FormState>();
  late final _c = {for (final f in widget.fields) f: TextEditingController(text: '${widget.initial[f] ?? ''}')};
  late final _flags = {for (final f in widget.flags) f: widget.initial[f] as bool? ?? true};
  late String? _photo = widget.photo == null ? null : widget.initial[widget.photo] as String?;
  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
            Centered(
                maxWidth: 560,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (widget.photo != null) ...[
                    Center(child: Avatar(name: _c.values.first.text, url: _photo, size: 96)),
                    TextButton(
                        onPressed: () => guard(context, () async {
                              final repo = context.session.repo;
                              final u = await pickImageUrl((e, b, m) => repo.upload('avatars', e, b, m), (p) => repo.publicUrl('avatars', p), 512);
                              if (u != null && mounted) setState(() => _photo = u);
                            }),
                        child: Text(context.t('change_photo'))),
                  ],
                  for (final f in widget.fields)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: TextFormField(
                            controller: _c[f], keyboardType: widget.numeric.contains(f) ? TextInputType.number : null, minLines: widget.multiline.contains(f) ? 4 : 1, maxLines: widget.multiline.contains(f) ? 10 : 1, decoration: InputDecoration(labelText: context.t('f_$f')),
                            validator: (v) => (v ?? '').trim().isEmpty && !widget.optional.contains(f) ? context.t('required') : widget.numeric.contains(f) && int.tryParse(v!.trim()) == null ? context.t('invalid_number') : f == 'slug' && !RegExp(r'^[a-z0-9-]+$').hasMatch(v!.trim()) ? context.t('slug_hint') : null)),
                  for (final f in widget.flags) SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(context.t('f_$f')), value: _flags[f]!, onChanged: (v) => setState(() => _flags[f] = v)),
                  const SizedBox(height: 8),
                  BusyButton(
                      label: context.t('save'),
                      onPressed: () async {
                        if (!_form.currentState!.validate()) return;
                        final v = {for (final f in widget.fields) f: widget.numeric.contains(f) ? int.parse(_c[f]!.text.trim()) : _c[f]!.text.trim(), ..._flags, if (widget.photo != null) widget.photo!: _photo};
                        if (await guard(context, () => widget.save(v), success: context.t('saved_ok')) && context.mounted) Navigator.pop(context, true);
                      }),
                ])),
          ])));
}

/// The unique identifier the database wants: administrators should not have to invent it.
String categorySlug(String name) {
  final base = name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return '${base.isEmpty ? 'category' : base}-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}';
}

class AdminCategoriesPage extends StatelessWidget {
  const AdminCategoriesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo, lang = context.watch<AppSettings>().lang;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('categories'))),
        body: Loader(
            load: () => repo.categories(all: true),
            builder: (c, cats, reload) {
              Future<void> edit(Category? x) async {
                final j = x == null ? <String, dynamic>{'sort_order': cats.length + 1} : <String, dynamic>{'name_ar': x.names['ar'], 'name_fr': x.names['fr'], 'name_en': x.names['en'], 'slug': x.slug, 'sort_order': x.sortOrder, 'is_active': x.isActive};
                if (await push<bool>(c, RowForm(title: c.t(x == null ? 'add' : 'edit'), fields: const ['name_ar', 'name_fr', 'name_en', 'sort_order'], numeric: const {'sort_order'}, flags: const ['is_active'], initial: j, save: (v) => repo.saveRow('categories', {...v, if (x == null) 'slug': categorySlug('${v['name_en'] ?? ''}')}, id: x?.id))) == true) await reload();
              }

              return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                ListTile(leading: const Icon(Icons.add_rounded), title: Text(c.t('add')), onTap: () => edit(null)),
                for (final x in cats)
                  ListTile(
                      title: Text(x.name(lang)), subtitle: x.isActive ? null : Text(c.t('inactive')), onTap: () => edit(x),
                      trailing: IconButton(
                          tooltip: c.t('delete'), icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () async {
                            if (await confirm(c, title: c.t('delete_category_q'), body: c.t('delete_category_body'), action: c.t('delete'), danger: true) && c.mounted && await guard(c, () => repo.deleteRow('categories', x.id))) await reload();
                          })),
              ]);
            }));
  }
}

class AdminAuthorsPage extends StatelessWidget {
  const AdminAuthorsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('authors'))),
        body: Loader(
            load: repo.authors,
            builder: (c, rows, reload) {
              Future<void> edit(Json? x) async {
                if (await push<bool>(c, RowForm(title: c.t(x == null ? 'add' : 'edit'), fields: const ['name', 'bio'], optional: const {'bio'}, multiline: const {'bio'}, photo: 'photo_url', initial: x ?? const {}, save: (v) => repo.saveRow('authors', v, id: x?['id']))) == true) await reload();
              }

              return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                ListTile(leading: const Icon(Icons.add_rounded), title: Text(c.t('add')), onTap: () => edit(null)),
                for (final x in rows)
                  ListTile(
                      leading: Avatar(name: '${x['name']}', url: x['photo_url'] as String?), title: Text('${x['name']}'), subtitle: '${x['bio']}'.isEmpty ? null : Text('${x['bio']}', maxLines: 1, overflow: TextOverflow.ellipsis), onTap: () => edit(x),
                      trailing: IconButton(
                          tooltip: c.t('delete'), icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () async {
                            if (await confirm(c, title: c.t('delete_author_q'), body: c.t('delete_author_body'), action: c.t('delete'), danger: true) && c.mounted && await guard(c, () => repo.deleteRow('authors', x['id']))) await reload();
                          })),
              ]);
            }));
  }
}
