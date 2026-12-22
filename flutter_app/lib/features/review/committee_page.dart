import 'package:provider/provider.dart';
import '../../core/session.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../ai/assistant_page.dart' show ToolPage;
import '../reader/open_reader.dart';

class CommitteePage extends StatelessWidget {
  const CommitteePage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>(), repo = s.repo;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('committee'))),
        body: Loader(
            load: repo.submissions,
            builder: (c, rows, reload) => rows.isEmpty
                ? ListView(children: [SizedBox(height: 420, child: StateMessage(icon: Icons.fact_check_outlined, title: c.t('no_submissions'), body: c.t('no_submissions_body')))])
                : ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
                    for (final r in rows)
                      Centered(
                          child: Card(
                              margin: const EdgeInsets.only(bottom: 12),
                              child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Text('${r['title']}', style: Theme.of(c).textTheme.titleLarge),
                                    Text('${r['author_name']}'),
                                    if ('${r['author_note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${r['author_note']}', style: Theme.of(c).textTheme.bodySmall)),
                                    const SizedBox(height: 12),
                                    Wrap(spacing: 8, runSpacing: 8, children: [
                                      OutlinedButton(onPressed: () => guard(c, () async {
                                            final b = await repo.book(r['book_id']);
                                            if (c.mounted) await openReader(c, b);
                                          }), child: Text(c.t('read'))),
                                      if (r['status'] == 'submitted' && s.account!.isCommittee)
                                        BusyButton(label: c.t('claim'), onPressed: () async {
                                          if (await guard(c, () => repo.claim(r['id']))) await reload();
                                        }),
                                      if (r['status'] == 'under_review' && r['assigned_to'] == repo.uid) FilledButton(onPressed: () => push(c, DecisionPage(submission: r)).then((_) => reload()), child: Text(c.t('decide'))),
                                      if (r['status'] == 'under_review' && r['assigned_to'] != repo.uid) Padding(padding: const EdgeInsets.all(14), child: Text(c.t('with_other_reviewer'))),
                                    ]),
                                  ])))),
                  ])));
  }
}

class DecisionPage extends StatefulWidget {
  const DecisionPage({super.key, required this.submission});
  final Json submission;
  @override
  State<DecisionPage> createState() => _DecisionPageState();
}

class _DecisionPageState extends State<DecisionPage> {
  String? _decision;
  final _report = TextEditingController();
  @override
  void dispose() {
    _report.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('decide'))),
      body: ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
        Centered(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${widget.submission['title']}', style: Theme.of(context).textTheme.headlineSmall),
          TextButton.icon(onPressed: () => push(context, const ToolPage(task: 'plot')), icon: const Icon(Icons.auto_awesome_outlined), label: Text(context.t('tool_plot'))),
          RadioGroup<String>(groupValue: _decision, onChanged: (v) => setState(() => _decision = v), child: Column(children: [for (final d in const ['approve', 'revision_required', 'reject']) RadioListTile(value: d, title: Text(context.t('decision_$d')))])),
          const SizedBox(height: 10),
          TextField(controller: _report, minLines: 5, maxLines: 12, maxLength: 5000, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: context.t('review_report'), alignLabelWithHint: true, helperText: context.t('report_hint'))),
          const SizedBox(height: 14),
          BusyButton(
              label: context.t('send_decision'),
              onPressed: _decision == null || (_decision != 'approve' && _report.text.trim().length < 10)
                  ? null
                  : () async {
                      if (await guard(context, () => context.session.repo.decide(widget.submission['id'], _decision!, _report.text.trim()), success: context.t('decision_sent')) && context.mounted) Navigator.pop(context);
                    }),
        ])),
      ]));
}
