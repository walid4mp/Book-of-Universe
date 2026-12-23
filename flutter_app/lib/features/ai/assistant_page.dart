import '../../core/session.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import 'package:provider/provider.dart';
import '../billing/ad_banner.dart';
import '../book/book_page.dart';
import '../reader/reader_common.dart' show copyText;
import 'ai_widgets.dart';

/// Literary tools by role, mirroring the server, which makes the final decision.
const writerTools = ['proofread', 'style', 'summarize', 'characters', 'contradictions', 'plot', 'ideas', 'repetition', 'continue', 'outline', 'title', 'synopsis'];
const committeeTools = ['proofread', 'style', 'summarize', 'characters', 'contradictions', 'plot', 'ideas', 'repetition', 'outline', 'synopsis'];
const readerTools = ['summarize', 'explain', 'translate', 'study_questions', 'reading_guide'];
List<String> toolsFor(Set<String> roles) => {
      if (roles.contains('reader') || roles.contains('admin')) ...readerTools,
      if (roles.contains('writer') || roles.contains('admin')) ...writerTools,
      if (roles.contains('committee')) ...committeeTools,
    }.toList();

class AssistantPage extends StatelessWidget {
  const AssistantPage({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
      length: 3,
      child: Scaffold(
          appBar: AppBar(title: Text(context.t('assistant')), bottom: TabBar(tabs: [Tab(text: context.t('tab_chat')), Tab(text: context.t('tab_recommend')), Tab(text: context.t('tab_tools'))])),
          body: const Column(children: [Expanded(child: TabBarView(children: [_ChatTab(), _RecommendTab(), _ToolsTab()])), KawnAdBanner()])));
}

class _ChatTab extends StatefulWidget {
  const _ChatTab();
  @override
  State<_ChatTab> createState() => _ChatTabState();
}

class _ChatTabState extends State<_ChatTab> with AutomaticKeepAliveClientMixin {
  final _text = TextEditingController(), _scroll = ScrollController();
  final _turns = <ChatTurn>[];
  bool _busy = false;
  Object? _error;
  @override
  bool get wantKeepAlive => true;
  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send([String? preset]) {
    final m = (preset ?? _text.text).trim();
    if (m.isEmpty || _busy) return;
    if (preset == null) _text.clear();
    _turns.add((mine: true, text: m));
    _ask();
  }

  Future<void> _ask() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    _end();
    try {
      final r = await context.session.api.chat(_turns.last.text, [for (final t in _turns.take(_turns.length - 1)) {'role': t.mine ? 'user' : 'assistant', 'content': t.text}]);
      if (mounted) setState(() => _turns.add((mine: false, text: r)));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
      _end();
    }
  }

  void _end() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      Expanded(
          child: _turns.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(children: [
                        Icon(Icons.forum_outlined, size: 44, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(height: 12),
                        Text(context.t('chat_empty'), style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        for (final k in const ['chat_try_1', 'chat_try_2', 'chat_try_3']) Padding(padding: const EdgeInsets.only(bottom: 8), child: ActionChip(label: Text(context.t(k)), onPressed: () => _send(context.t(k)))),
                        const SizedBox(height: 8),
                        Text(context.t('ai_disclaimer'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                      ])))
              : ListView(controller: _scroll, padding: const EdgeInsets.all(16), children: [
                  Centered(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final t in _turns) ChatBubble(t), if (_busy) const Thinking(), if (_error != null) AiError(_error!, onRetry: _ask)])),
                ])),
      Centered(child: PromptField(controller: _text, hint: context.t('chat_hint'), maxLength: 8000, onSend: _busy ? null : _send)),
    ]);
  }
}

class _RecommendTab extends StatefulWidget {
  const _RecommendTab();
  @override
  State<_RecommendTab> createState() => _RecommendTabState();
}

class _RecommendTabState extends State<_RecommendTab> with AutomaticKeepAliveClientMixin {
  final _text = TextEditingController();
  bool _busy = false;
  Object? _error;
  ({String message, List<({Book book, String reason})> picks})? _r;
  @override
  bool get wantKeepAlive => true;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_text.text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await context.session.api.recommend(_text.text.trim(), langOf(context));
      if (mounted) setState(() => _r = r);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(padding: const EdgeInsets.symmetric(vertical: 16), children: [
      Centered(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: Kawn.gap),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(context.t('recommend_intro'), style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: 12),
              TextField(controller: _text, minLines: 3, maxLines: 5, maxLength: 1000, decoration: InputDecoration(hintText: context.t('recommend_hint'))),
              FilledButton.icon(onPressed: _busy ? null : _go, icon: const Icon(Icons.search_rounded), label: Text(context.t('find_books'))),
              if (_busy) const Thinking(),
              if (_error != null) AiError(_error!, onRetry: _go),
              if (_r != null && !_busy) Padding(padding: const EdgeInsets.only(top: 20), child: Text(_r!.message)),
            ])),
        if (_r != null && !_busy) for (final p in _r!.picks) BookTile(p.book, onTap: () => push(context, BookPage(book: p.book)), below: Padding(padding: const EdgeInsets.only(top: 6), child: Text(p.reason, style: Theme.of(context).textTheme.bodySmall))),
      ])),
    ]);
  }
}

class _ToolsTab extends StatelessWidget {
  const _ToolsTab();
  static const icons = {
    'proofread': Icons.spellcheck_rounded, 'style': Icons.brush_outlined, 'summarize': Icons.short_text_rounded, 'characters': Icons.groups_2_outlined, 'contradictions': Icons.rule_rounded, 'plot': Icons.timeline_rounded, 'ideas': Icons.lightbulb_outline_rounded, 'repetition': Icons.repeat_rounded,
    'explain': Icons.school_outlined, 'translate': Icons.translate_rounded, 'continue': Icons.edit_note_rounded, 'outline': Icons.account_tree_outlined, 'title': Icons.title_rounded, 'synopsis': Icons.article_outlined, 'study_questions': Icons.quiz_outlined, 'reading_guide': Icons.map_outlined,
  };
  @override
  Widget build(BuildContext context) {
    final roles = context.watch<Session>().account?.roles ?? const {'reader'};
    return ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
      Centered(child: Column(children: [for (final t in toolsFor(roles)) ListTile(leading: Icon(icons[t]), title: Text(context.t('tool_$t')), subtitle: Text(context.t('tool_${t}_d')), onTap: () => push(context, ToolPage(task: t)))])),
    ]);
  }
}

class ToolPage extends StatefulWidget {
  const ToolPage({super.key, required this.task, this.initial = ''});
  final String task, initial;
  @override
  State<ToolPage> createState() => _ToolPageState();
}

class _ToolPageState extends State<ToolPage> {
  late final _text = TextEditingController(text: widget.initial);
  late String _lang = langOf(context);
  bool _busy = false;
  Object? _error;
  String? _result;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_text.text.trim().isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await context.session.api.tool(widget.task, _text.text, _lang);
      if (mounted) setState(() => _result = r);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('tool_${widget.task}'))),
      body: ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
        Centered(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.t('tool_${widget.task}_d')),
          const SizedBox(height: 14),
          TextField(controller: _text, minLines: 6, maxLines: 14, maxLength: 30000, decoration: InputDecoration(hintText: context.t('tool_hint'))),
          DropdownButtonFormField(initialValue: _lang, decoration: InputDecoration(labelText: context.t('result_language')), items: [for (final l in AppSettings.languages.entries) DropdownMenuItem(value: l.key, child: Text(l.value))], onChanged: (v) => _lang = v!),
          const SizedBox(height: 14),
          FilledButton(onPressed: _busy ? null : _go, child: Text(context.t('run_tool'))),
          if (_busy) const Thinking(),
          if (_error != null) AiError(_error!, onRetry: _go),
          if (_result != null) ...[
            const SizedBox(height: 24),
            Text(context.t('result'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            _ResultView(widget.task, _result!),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              TextButton.icon(onPressed: () => copyText(context, _result!), icon: const Icon(Icons.copy_rounded), label: Text(context.t('copy'))),
              TextButton.icon(onPressed: () => setState(() => _text.text = _result!), icon: const Icon(Icons.edit_note_rounded), label: Text(context.t('use_as_input'))),
              TextButton.icon(onPressed: () => reportDialog(context, 'ai', context.session.repo.uid, quote: _result!), icon: const Icon(Icons.flag_outlined), label: Text(context.t('report'))),
            ]),
            Text(context.t('ai_disclaimer'), style: Theme.of(context).textTheme.bodySmall!.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ])),
      ]));
}

/// Proofreading returns a JSON list of corrections; everything else is prose.
class _ResultView extends StatelessWidget {
  const _ResultView(this.task, this.text);
  final String task, text;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), fixes = task == 'proofread' ? parseCorrections(text) : null;
    if (fixes == null) return SelectableText.rich(TextSpan(children: markdownSpans(text)), style: th.textTheme.bodyLarge);
    if (fixes.isEmpty) return Text(context.t('no_corrections'));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final f in fixes)
        Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SelectableText(f.original, style: TextStyle(decoration: TextDecoration.lineThrough, color: th.colorScheme.error)),
              SelectableText(f.suggestion, style: th.textTheme.titleSmall!.copyWith(color: th.colorScheme.primary)),
              if (f.reason.isNotEmpty) Text(f.reason, style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)),
            ])),
    ]);
  }
}
