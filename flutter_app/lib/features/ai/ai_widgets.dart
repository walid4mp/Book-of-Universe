import 'dart:convert';
import '../../core/session.dart';
import 'package:provider/provider.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../billing/subscription_page.dart';
import '../book/book_page.dart' show reportDialog;
import '../reader/reader_common.dart' show copyText;

typedef ChatTurn = ({bool mine, String text});

/// Renders the small Markdown subset models use (**bold**, headings, bullets) without another dependency.
List<InlineSpan> markdownSpans(String text) {
  final out = <InlineSpan>[];
  final lines = text.trim().split('\n');
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i];
    final heading = RegExp(r'^\s*#{1,6}\s+').firstMatch(line);
    if (heading != null) line = line.substring(heading.end);
    line = line.replaceFirstMapped(RegExp(r'^(\s*)[*\-]\s+'), (m) => '${m[1]}• ');
    var at = 0;
    for (final m in RegExp(r'\*\*(.+?)\*\*').allMatches(line)) {
      out
        ..add(TextSpan(text: line.substring(at, m.start)))
        ..add(TextSpan(text: m[1], style: const TextStyle(fontWeight: FontWeight.w700)));
      at = m.end;
    }
    out.add(TextSpan(text: line.substring(at) + (i < lines.length - 1 ? '\n' : ''), style: heading != null ? const TextStyle(fontWeight: FontWeight.w700) : null));
  }
  return out;
}

class ChatBubble extends StatelessWidget {
  const ChatBubble(this.turn, {super.key});
  final ChatTurn turn;
  @override
  Widget build(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return Align(
        alignment: turn.mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
            margin: EdgeInsetsDirectional.only(bottom: 12, start: turn.mine ? 48 : 0, end: turn.mine ? 0 : 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: turn.mine ? s.primary : s.surfaceContainer, borderRadius: BorderRadius.circular(Kawn.radius)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SelectableText.rich(TextSpan(children: turn.mine ? [TextSpan(text: turn.text)] : markdownSpans(turn.text)), textDirection: directionOf(turn.text), textAlign: startOf(context), style: TextStyle(color: turn.mine ? s.onPrimary : s.onSurface, height: 1.6)),
              if (!turn.mine) AnswerActions(turn.text),
            ])));
  }
}

/// Copy and report, shown under every AI answer.
class AnswerActions extends StatelessWidget {
  const AnswerActions(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(tooltip: context.t('copy'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.copy_rounded, size: 18), onPressed: () => copyText(context, text)),
        IconButton(tooltip: context.t('report'), visualDensity: VisualDensity.compact, icon: const Icon(Icons.flag_outlined, size: 18), onPressed: () => reportDialog(context, 'ai', context.session.repo.uid, quote: text)),
      ]);
}

/// Failed request with the right way out: upgrade when the quota ran out, retry otherwise.
class AiError extends StatelessWidget {
  const AiError(this.error, {super.key, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final quota = error is AppError && (error as AppError).code == 'ai_quota_exceeded';
    final premium = error is AppError && (error as AppError).code == 'premium_required';
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          Expanded(child: Semantics(liveRegion: true, child: Text(context.t(errorKey(error)), style: TextStyle(color: Theme.of(context).colorScheme.error)))),
          if (!quota && !premium) TextButton(onPressed: onRetry, child: Text(context.t('retry'))) else if (context.watch<Session>().canSubscribe) TextButton(onPressed: () => push(context, const SubscriptionPage()), child: Text(context.t('see_plans'))),
        ]));
  }
}

class Thinking extends StatelessWidget {
  const Thinking({super.key});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)), const SizedBox(width: 12), Expanded(child: Text(context.t('thinking')))]));
}

class PromptField extends StatelessWidget {
  const PromptField({super.key, required this.controller, required this.hint, required this.onSend, this.maxLength = 2000});
  final TextEditingController controller;
  final String hint;
  final int maxLength;
  final VoidCallback? onSend;
  @override
  Widget build(BuildContext context) => SafeArea(
      top: false,
      child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: TextField(controller: controller, minLines: 1, maxLines: 5, maxLength: maxLength, textInputAction: TextInputAction.newline, decoration: InputDecoration(hintText: hint, counterText: '', contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12)))),
            const SizedBox(width: 8),
            IconButton.filled(tooltip: context.t('send'), onPressed: onSend, icon: const Icon(Icons.arrow_upward_rounded)),
          ])));
}

class QuizPage extends StatefulWidget {
  const QuizPage({super.key, required this.title, required this.load});
  final String title;
  final Future<List<QuizQuestion>> Function() load;
  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  List<QuizQuestion>? _qs;
  final _answers = <int, int>{};
  Object? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _qs = null;
      _answers.clear();
    });
    try {
      final q = await widget.load();
      if (mounted) setState(() => _qs = q);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), qs = _qs;
    final score = qs == null ? 0 : _answers.entries.where((e) => qs[e.key].answer == e.value).length;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('quiz'))),
        body: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: AiError(_error!, onRetry: _load)))
            : qs == null
                ? const Center(child: Padding(padding: EdgeInsets.all(40), child: Thinking()))
                : ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
                    Centered(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text(widget.title, style: th.textTheme.titleLarge),
                      for (var i = 0; i < qs.length; i++) ...[
                        const SizedBox(height: 26),
                        Text(qs[i].question, style: th.textTheme.titleMedium),
                        const SizedBox(height: 8),
                        for (var o = 0; o < qs[i].options.length; o++) _option(th, qs[i], i, o),
                        if (_answers.containsKey(i) && qs[i].explanation.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(qs[i].explanation, style: th.textTheme.bodyMedium!.copyWith(color: th.colorScheme.onSurfaceVariant))),
                      ],
                      if (_answers.length == qs.length) ...[
                        const SizedBox(height: 30),
                        Text(context.t('quiz_score', {'n': '$score', 'total': '${qs.length}'}), style: th.textTheme.headlineSmall, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        OutlinedButton(onPressed: _load, child: Text(context.t('new_quiz'))),
                      ],
                    ])),
                  ]));
  }

  Widget _option(ThemeData th, QuizQuestion q, int i, int o) {
    final done = _answers.containsKey(i), right = done && q.answer == o, wrong = done && _answers[i] == o && !right;
    final ok = th.brightness == Brightness.dark ? const Color(0xFF7FD6A4) : const Color(0xFF1B6E43);
    final color = right ? ok : wrong ? th.colorScheme.error : th.colorScheme.outlineVariant;
    return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton(
            onPressed: done ? null : () => setState(() => _answers[i] = o),
            style: OutlinedButton.styleFrom(alignment: AlignmentDirectional.centerStart, padding: const EdgeInsets.all(14), side: BorderSide(color: color, width: right || wrong ? 2 : 1), disabledForegroundColor: th.colorScheme.onSurface, textStyle: th.textTheme.bodyMedium),
            child: Row(children: [Expanded(child: Text(q.options[o])), if (right) Icon(Icons.check_rounded, color: ok, semanticLabel: context.t('correct')), if (wrong) Icon(Icons.close_rounded, color: th.colorScheme.error, semanticLabel: context.t('wrong'))])));
  }
}

String langOf(BuildContext c) => c.read<AppSettings>().lang;

/// Null when the model did not return the requested JSON, so the raw answer is shown instead.
List<({String original, String suggestion, String reason})>? parseCorrections(String raw) {
  final a = raw.indexOf('['), b = raw.lastIndexOf(']');
  if (a < 0 || b <= a) return null;
  try {
    return [for (final x in jsonDecode(raw.substring(a, b + 1)) as List) (original: '${x['original'] ?? ''}', suggestion: '${x['suggestion'] ?? ''}', reason: '${x['reason'] ?? ''}')];
  } catch (_) {
    return null;
  }
}
