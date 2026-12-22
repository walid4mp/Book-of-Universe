import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../account/account_page.dart' show askText;

class AdminNotifyPage extends StatefulWidget {
  const AdminNotifyPage({super.key});
  @override
  State<AdminNotifyPage> createState() => _AdminNotifyPageState();
}

class _AdminNotifyPageState extends State<AdminNotifyPage> {
  final _title = TextEditingController(), _body = TextEditingController();
  String _type = 'announcement';
  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('send_notification'))),
      body: ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
        Centered(
            maxWidth: 560,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(context.t('notify_everyone')),
              const SizedBox(height: 14),
              DropdownButtonFormField(initialValue: _type, decoration: InputDecoration(labelText: context.t('type')), items: [for (final t in const ['announcement', 'offer', 'app_update']) DropdownMenuItem(value: t, child: Text(context.t('type_$t')))], onChanged: (v) => _type = v!),
              const SizedBox(height: 14),
              TextField(controller: _title, maxLength: 120, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: context.t('title'))),
              TextField(controller: _body, maxLength: 500, minLines: 3, maxLines: 6, decoration: InputDecoration(labelText: context.t('message'), alignLabelWithHint: true)),
              const SizedBox(height: 14),
              BusyButton(
                  label: context.t('send'),
                  onPressed: _title.text.trim().isEmpty
                      ? null
                      : () async {
                          if (!await confirm(context, title: context.t('send_to_all_q'), body: _title.text.trim(), action: context.t('send')) || !context.mounted) return;
                          if (await guard(context, () => context.session.repo.adminNotify(_title.text.trim(), _body.text.trim(), _type), success: context.t('sent')) && mounted) {
                            setState(() {
                              _title.clear();
                              _body.clear();
                            });
                          }
                        }),
            ])),
      ]));
}

class AdminMonetizationPage extends StatelessWidget {
  const AdminMonetizationPage({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.session.api;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('ads_and_limits'))),
        body: Loader(
            load: () async {
              final r = await Future.wait([api.call('GET', '/admin/monetization/settings'), api.call('GET', '/admin/health')]);
              return (Json.from(r[0]['settings'] as Map), r[1]);
            },
            builder: (c, d, reload) {
              final s = d.$1, h = d.$2;
              Future<void> save(String k, Object v) async {
                if (await guard(c, () => api.call('PATCH', '/admin/monetization/settings', body: {k: v}), success: c.t('saved_ok'))) {
                  await reload();
                  if (c.mounted) await c.session.refreshEntitlement();
                }
              }

              return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                SectionTitle(c.t('ads')),
                for (final k in const ['ads_enabled', 'banner_ads_enabled']) SwitchListTile(title: Text(c.t(k)), value: s[k] == true, onChanged: k == 'banner_ads_enabled' && s['ads_enabled'] != true ? null : (v) => save(k, v)),
                Padding(padding: const EdgeInsets.symmetric(horizontal: Kawn.gap), child: Text(c.t('ads_note'), style: Theme.of(c).textTheme.bodySmall)),
                SectionTitle(c.t('assistant')),
                ListTile(
                    title: Text(c.t('free_ai_daily_limit')), subtitle: Text('${s['free_ai_daily_limit']}'), trailing: const Icon(Icons.edit_outlined),
                    onTap: () async {
                      final v = await askText(c, title: c.t('free_ai_daily_limit'), label: '0 – 1000', initial: '${s['free_ai_daily_limit']}');
                      final n = int.tryParse(v ?? '');
                      if (v == null || !c.mounted) return;
                      if (n == null || n < 0 || n > 1000) return toast(c, c.t('invalid_number'));
                      await save('free_ai_daily_limit', n);
                    }),
                SectionTitle(c.t('services')),
                for (final k in const ['ai', 'aiFallback', 'push', 'billing', 'playWebhook'])
                  ListTile(leading: Icon(h[k] == true ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded, color: h[k] == true ? Theme.of(c).colorScheme.primary : Theme.of(c).colorScheme.error), title: Text(c.t('svc_$k')), subtitle: Text(c.t(h[k] == true ? 'configured' : 'not_configured'))),
              ]);
            }));
  }
}

class AdminSettingsPage extends StatelessWidget {
  const AdminSettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('app_settings'))),
        body: Loader(
            load: repo.appSettings,
            builder: (c, s, reload) {
              final m = Json.from(s['maintenance'] as Map? ?? const {'enabled': false, 'message': ''}), min = ((s['min_version'] as Map?)?['android'] as num?)?.toInt() ?? 1;
              Future<void> save(String k, Object v) async {
                if (await guard(c, () => repo.saveSetting(k, v), success: c.t('saved_ok'))) await reload();
              }

              return ListView(children: [
                SwitchListTile(
                    title: Text(c.t('maintenance_mode')), subtitle: Text(c.t('maintenance_mode_body')), value: m['enabled'] == true,
                    onChanged: (v) async {
                      if (v && !await confirm(c, title: c.t('maintenance_on_q'), action: c.t('confirm'), danger: true)) return;
                      if (c.mounted) await save('maintenance', {...m, 'enabled': v});
                    }),
                ListTile(
                    title: Text(c.t('maintenance_message')), subtitle: '${m['message']}'.isEmpty ? null : Text('${m['message']}'), trailing: const Icon(Icons.edit_outlined),
                    onTap: () async {
                      final v = await askText(c, title: c.t('maintenance_message'), label: c.t('message'), initial: '${m['message']}', maxLength: 300, lines: 2);
                      if (v != null && c.mounted) await save('maintenance', {...m, 'message': v});
                    }),
                ListTile(
                    title: Text(c.t('min_version')), subtitle: Text(c.t('min_version_body', {'n': '$min'})), trailing: const Icon(Icons.edit_outlined),
                    onTap: () async {
                      final n = int.tryParse(await askText(c, title: c.t('min_version'), label: c.t('build_number'), initial: '$min') ?? '');
                      if (n == null || n < 1 || !c.mounted) return;
                      if (await confirm(c, title: c.t('min_version_q', {'n': '$n'}), action: c.t('confirm'), danger: true) && c.mounted) await save('min_version', {'android': n});
                    }),
              ]);
            }));
  }
}

class AdminAuditPage extends StatelessWidget {
  const AdminAuditPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('audit_log'))),
      body: Loader(
          load: context.session.repo.auditLog,
          builder: (c, rows, _) => rows.isEmpty
              ? ListView(children: [SizedBox(height: 420, child: StateMessage(icon: Icons.history_rounded, title: c.t('no_audit')))])
              : ListView(children: [for (final r in rows) ListTile(title: Text('${r['action']} ${r['target_type'] ?? ''}', textDirection: TextDirection.ltr, textAlign: TextAlign.start), subtitle: Text('${(r['profiles'] as Map?)?['display_name'] ?? ''}${c.t('comma')}${shortDate(c, DateTime.parse(r['created_at']).toLocal())}\n${r['target_id'] ?? ''}'))])));
}
