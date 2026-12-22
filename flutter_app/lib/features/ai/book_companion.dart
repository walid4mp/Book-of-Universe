import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import 'ai_widgets.dart';

/// Chat tied to the open book: the server reads the passage with the reader's own permissions.
class BookCompanion extends StatefulWidget {
  const BookCompanion({super.key, required this.book, this.chapterId, required this.passage, this.selected});
  final Book book;
  final String? chapterId, selected;
  final Future<String> Function() passage;
  @override
  State<BookCompanion> createState() => _BookCompanionState();
}

class _BookCompanionState extends State<BookCompanion> {
  final _text = TextEditingController(), _scroll = ScrollController();
  final _turns = <ChatTurn>[];
  bool _busy = false;
  Object? _error;
  VoidCallback? _retry;

  @override
  void initState() {
    super.initState();
    if (widget.selected != null) WidgetsBinding.instance.addPostFrameCallback((_) => _run('explain', question: widget.selected!.length > 1500 ? widget.selected!.substring(0, 1500) : widget.selected!, label: context.t('explain_passage')));
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run(String action, {String question = '', required String label, bool again = false}) async {
    if (_busy) return;
    final api = context.session.api, lang = langOf(context);
    final history = [for (final t in _turns) {'role': t.mine ? 'user' : 'assistant', 'content': t.text}];
    if (again && history.isNotEmpty) history.removeLast();
    setState(() {
      if (!again) _turns.add((mine: true, text: label));
      _busy = true;
      _error = null;
    });
    _toEnd();
    try {
      final passage = await widget.passage();
      final r = await api.bookAi(bookId: widget.book.id, chapterId: widget.chapterId, passage: passage, action: action, question: question, history: action == 'ask' ? history : const [], language: lang);
      if (mounted) setState(() => _turns.add((mine: false, text: r)));
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e;
          _retry = () => _run(action, question: question, label: label, again: true);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
      _toEnd();
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
      });

  void _send() {
    final q = _text.text.trim();
    if (q.isEmpty) return;
    _text.clear();
    _run('ask', question: q, label: q);
  }

  @override
  Widget build(BuildContext context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .78,
          child: Column(children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Text(context.t('companion_title', {'book': widget.book.title}), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium)),
            const SizedBox(height: 10),
            SingleChildScrollView(
                scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  for (final a in const [('summarize', Icons.short_text_rounded), ('key_points', Icons.format_list_bulleted_rounded)]) Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: ActionChip(avatar: Icon(a.$2, size: 18), label: Text(context.t('ai_${a.$1}')), onPressed: _busy ? null : () => _run(a.$1, label: context.t('ai_${a.$1}')))),
                  ActionChip(
                      avatar: const Icon(Icons.quiz_outlined, size: 18), label: Text(context.t('quiz')),
                      onPressed: () {
                        final api = context.session.api, lang = langOf(context);
                        push(context, QuizPage(title: widget.book.title, load: () async => api.quiz(bookId: widget.book.id, chapterId: widget.chapterId, passage: await widget.passage(), language: lang)));
                      }),
                ])),
            Expanded(
                child: _turns.isEmpty
                    ? StateMessage(icon: Icons.auto_awesome_outlined, title: context.t('companion_empty'), body: context.t('ai_disclaimer'))
                    : ListView(controller: _scroll, padding: const EdgeInsets.all(16), children: [for (final t in _turns) ChatBubble(t), if (_busy) const Thinking(), if (_error != null) AiError(_error!, onRetry: () => _retry?.call())])),
            PromptField(controller: _text, hint: context.t('ask_about_book'), onSend: _busy ? null : _send),
          ])));
}
