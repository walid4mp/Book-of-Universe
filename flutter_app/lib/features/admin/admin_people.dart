import 'package:provider/provider.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../account/account_page.dart' show askText;
import '../billing/subscription_page.dart' show planName;
import '../book/book_page.dart';
import '../reader/reader_common.dart' show copyText;

class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({super.key});
  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  String _q = '';

  Future<void> _invite() async {
    final email = await askText(context, title: context.t('invite_committee'), body: context.t('invite_committee_body'), label: context.t('email'));
    if (email == null || !mounted) return;
    String? token;
    if (await guard(context, () async => token = await context.session.repo.adminInvite(email)) && mounted) {
      showDialog<void>(context: context, builder: (d) => AlertDialog(title: Text(context.t('invite_code')), content: Column(mainAxisSize: MainAxisSize.min, children: [Text(context.t('invite_code_body', {'email': email})), const SizedBox(height: 12), SelectableText(token!, textDirection: TextDirection.ltr)]), actions: [TextButton(onPressed: () => copyText(context, token!), child: Text(context.t('copy'))), TextButton(onPressed: () => Navigator.pop(d), child: Text(context.t('close')))]));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('users')), actions: [IconButton(tooltip: context.t('invite_committee'), onPressed: _invite, icon: const Icon(Icons.person_add_alt_rounded))]),
      body: PagedList<Json>(
          key: ValueKey(_q), pageSize: 30, load: (o) => context.session.repo.adminUsers(_q, offset: o),
          header: Padding(padding: const EdgeInsets.fromLTRB(Kawn.gap, 4, Kawn.gap, 4), child: TextFormField(initialValue: _q, textInputAction: TextInputAction.search, onFieldSubmitted: (v) => setState(() => _q = v.trim()), decoration: InputDecoration(hintText: context.t('search_users'), prefixIcon: const Icon(Icons.search_rounded)))),
          empty: StateMessage(icon: Icons.group_outlined, title: context.t('no_results')),
          item: (c, u, reload) => ListTile(
              leading: Avatar(name: '${u['display_name']}', url: u['avatar_url'] as String?), title: Text('${u['display_name']}'),
              subtitle: Text('${u['email']}\n${[for (final r in u['roles'] as List) c.t('role_$r'), if (u['is_premium'] == true) c.t('premium'), if (u['status'] != 'active') c.t('ustatus_${u['status']}')].join(c.t('comma'))}'), isThreeLine: true,
              onTap: () => push(c, _UserPage(user: u)).then((_) => reload()))));
}

class _UserPage extends StatefulWidget {
  const _UserPage({required this.user});
  final Json user;
  @override
  State<_UserPage> createState() => _UserPageState();
}

class _UserPageState extends State<_UserPage> {
  late final _roles = {...List<String>.from(widget.user['roles'])};
  late String _status = widget.user['status'];
  String get _id => widget.user['id'];

  Future<void> _grant() async {
    final repo = context.session.repo, lang = context.read<AppSettings>().lang;
    List<Json> plans = const [];
    if (!await guard(context, () async => plans = [for (final p in await repo.plans()) if (p['id'] != 'free') p]) || !mounted || plans.isEmpty) return;
    var plan = plans.first['id'] as String, days = 30;
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
            builder: (d, set) => AlertDialog(
                    title: Text(context.t('grant_premium')),
                    content: Column(mainAxisSize: MainAxisSize.min, children: [
                      DropdownButtonFormField(initialValue: plan, isExpanded: true, decoration: InputDecoration(labelText: context.t('plan')), items: [for (final p in plans) DropdownMenuItem(value: p['id'] as String, child: Text(planName(p, lang)))], onChanged: (v) => set(() => plan = v!)),
                      const SizedBox(height: 12),
                      DropdownButtonFormField(initialValue: days, decoration: InputDecoration(labelText: context.t('duration')), items: [for (final n in const [7, 30, 90, 365]) DropdownMenuItem(value: n, child: Text(context.t('n_days', {'n': '$n'})))], onChanged: (v) => set(() => days = v!)),
                    ]),
                    actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.t('cancel'))), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.t('grant')))])));
    if (ok == true && mounted) await guard(context, () => repo.adminGrant(_id, plan, days), success: context.t('saved_ok'));
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo;
    return Scaffold(
        appBar: AppBar(title: Text('${widget.user['display_name']}')),
        body: ListView(children: [
          ListTile(leading: const Icon(Icons.alternate_email_rounded), title: Text('${widget.user['email']}', textDirection: TextDirection.ltr, textAlign: TextAlign.start), subtitle: Text(context.t('joined', {'date': shortDate(context, DateTime.parse(widget.user['created_at']).toLocal())}))),
          SectionTitle(context.t('roles')),
          for (final r in const ['reader', 'writer', 'committee', 'admin'])
            SwitchListTile(
                title: Text(context.t('role_$r')), value: _roles.contains(r),
                onChanged: (v) async {
                  if (r == 'admin' && !await confirm(context, title: context.t(v ? 'grant_admin_q' : 'revoke_admin_q'), body: '${widget.user['email']}', action: context.t('confirm'), danger: true)) return;
                  if (context.mounted && await guard(context, () => repo.adminSetRole(_id, r, v)) && mounted) setState(() => v ? _roles.add(r) : _roles.remove(r));
                }),
          SectionTitle(context.t('status')),
          RadioGroup<String>(
              groupValue: _status,
              onChanged: (v) async {
                if (v != 'active' && !await confirm(context, title: context.t('ustatus_$v'), body: context.t('suspend_body'), action: context.t('confirm'), danger: true)) return;
                if (context.mounted && await guard(context, () => repo.adminSetStatus(_id, v!)) && mounted) setState(() => _status = v!);
              },
              child: Column(children: [for (final s in const ['active', 'suspended', 'banned']) RadioListTile(value: s, title: Text(context.t('ustatus_$s')))])),
          Padding(padding: const EdgeInsets.all(Kawn.gap), child: OutlinedButton.icon(onPressed: _grant, icon: const Icon(Icons.card_giftcard_rounded), label: Text(context.t('grant_premium')))),
        ]));
  }
}

class AdminSubscriptionsPage extends StatelessWidget {
  const AdminSubscriptionsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('subscriptions'))),
        body: PagedList<Json>(
            pageSize: 30, load: (o) => repo.adminSubscriptions(offset: o), empty: StateMessage(icon: Icons.workspace_premium_outlined, title: context.t('no_subscriptions')),
            item: (c, s, reload) => ListTile(
                title: Text('${(s['profiles'] as Map?)?['display_name'] ?? ''}'),
                subtitle: Text(['${s['plan_id']}', c.t('sub_${s['status']}'), if (s['expires_at'] != null) c.t('until', {'date': shortDate(c, DateTime.parse(s['expires_at']).toLocal())}), c.t(s['provider'] == 'admin_grant' ? 'granted' : 'google_play')].join(c.t('comma'))),
                trailing: s['provider'] == 'admin_grant' && s['status'] == 'active'
                    ? TextButton(
                        onPressed: () async {
                          if (await confirm(c, title: c.t('revoke_grant_q'), action: c.t('revoke'), danger: true) && c.mounted && await guard(c, () => repo.adminRevokeGrant(s['id']))) reload();
                        },
                        child: Text(c.t('revoke')))
                    : null)));
  }
}

class AdminReportsPage extends StatelessWidget {
  const AdminReportsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo, th = Theme.of(context);
    return Scaffold(
        appBar: AppBar(title: Text(context.t('reports'))),
        body: Loader(
            load: repo.adminReports,
            builder: (c, rows, reload) => rows.isEmpty
                ? ListView(children: [SizedBox(height: 420, child: StateMessage(icon: Icons.flag_outlined, title: c.t('no_reports')))])
                : ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
                    for (final r in rows)
                      Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text([c.t('target_${r['target_type']}'), c.t('rstatus_${r['status']}')].join(c.t('comma')), style: th.textTheme.titleSmall),
                                Text(reasonText(c, '${r['reason']}')),
                                Text('${(r['profiles'] as Map?)?['display_name'] ?? ''} ${shortDate(c, DateTime.parse(r['created_at']).toLocal())}', style: th.textTheme.bodySmall),
                                Wrap(spacing: 8, children: [
                                  if (r['target_type'] == 'book') TextButton(onPressed: () => push(c, BookByIdPage(r['target_id'])), child: Text(c.t('open'))),
                                  if (r['target_type'] == 'review')
                                    TextButton(
                                        onPressed: () async {
                                          if (await guard(c, () => repo.adminHide('review', r['target_id'], true), success: c.t('hidden_by_admin'))) await reload();
                                        },
                                        child: Text(c.t('hide'))),
                                  if (r['status'] == 'open' || r['status'] == 'reviewing')
                                    for (final s in const ['resolved', 'dismissed'])
                                      TextButton(
                                          onPressed: () async {
                                            if (await guard(c, () => repo.adminHandleReport(r['id'], s))) await reload();
                                          },
                                          child: Text(c.t('mark_$s'))),
                                ]),
                              ]))),
                  ])));
  }
}

/// Reports store "code: free text" so administrators see the reason in their own language.
String reasonText(BuildContext c, String raw) {
  final i = raw.indexOf(':'), code = i < 0 ? raw : raw.substring(0, i);
  const known = {'copyright', 'offensive', 'spam', 'wrong_info', 'other'};
  if (!known.contains(code)) return raw;
  return c.t('reason_$code') + (i < 0 ? '' : raw.substring(i));
}
