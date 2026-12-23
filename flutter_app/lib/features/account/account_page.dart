import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show UserAttributes;
import '../../core/session.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/downloads.dart';
import '../../data/models.dart';
import '../admin/admin_page.dart';
import '../auth/auth_page.dart';
import '../billing/ad_banner.dart' show AdsGate;
import '../billing/subscription_page.dart';
import '../library/library_page.dart' show ProgressTile;
import '../notifications/notifications_page.dart';
import '../notifications/push_service.dart';
import '../review/committee_page.dart';
import '../writing/studio_page.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>(), a = s.account, th = Theme.of(context);
    Widget link(IconData i, String key, Widget page, {String? sub}) => ListTile(leading: Icon(i), title: Text(context.t(key)), subtitle: sub == null ? null : Text(sub), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => push(context, page));
    return Scaffold(
        appBar: AppBar(title: Text(context.t('account'))),
        body: RefreshIndicator(
            onRefresh: s.refresh,
            child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
              Centered(
                  child: Column(children: [
                Padding(
                    padding: const EdgeInsets.all(Kawn.gap),
                    child: Row(children: [
                      Avatar(name: a?.name ?? '', url: a?.avatarUrl, size: 68),
                      const SizedBox(width: 16),
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a?.name ?? '', style: th.textTheme.titleLarge),
                        Text(s.repo.db.auth.currentUser?.email ?? '', style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant), textDirection: TextDirection.ltr),
                        if (s.isPremium) const PremiumTag(),
                      ])),
                      IconButton(tooltip: context.t('edit_profile'), onPressed: a == null ? null : () => push(context, ProfilePage(account: a)), icon: const Icon(Icons.edit_outlined)),
                    ])),
                if (a?.status == 'suspended' || a?.status == 'banned') Padding(padding: const EdgeInsets.all(Kawn.gap), child: Text(context.t('account_${a!.status}'), style: TextStyle(color: th.colorScheme.error))),
                if (s.canSubscribe || s.isPremium) link(Icons.workspace_premium_outlined, 'subscription', const SubscriptionPage(), sub: context.t(s.isPremium ? 'premium_active' : 'premium_prompt_body')),
                link(Icons.insights_rounded, 'activity', const ActivityPage()),
                if (a != null && (a.isWriter || a.isAdmin))
                  link(Icons.history_edu_rounded, 'studio', const StudioPage())
                else
                  ListTile(
                      leading: const Icon(Icons.history_edu_rounded), title: Text(context.t('become_writer')), subtitle: Text(context.t('become_writer_body')),
                      onTap: () async {
                        if (!await confirm(context, title: context.t('become_writer'), body: context.t('become_writer_confirm'), action: context.t('activate')) || !context.mounted) return;
                        if (await guard(context, s.repo.becomeWriter)) {
                          await s.refresh();
                          if (context.mounted) push(context, const StudioPage());
                        }
                      }),
                if (a != null && a.isCommittee) link(Icons.fact_check_outlined, 'committee', const CommitteePage()),
                if (a != null && a.isAdmin) link(Icons.admin_panel_settings_outlined, 'admin', const AdminPage()),
                const Divider(height: 24),
                link(Icons.tune_rounded, 'settings', const SettingsPage()),
                link(Icons.shield_outlined, 'security', const SecurityPage()),
                link(Icons.info_outline_rounded, 'about', const AboutPage()),
                ListTile(
                    leading: const Icon(Icons.logout_rounded), title: Text(context.t('sign_out')),
                    onTap: () async {
                      if (await confirm(context, title: context.t('sign_out_q'), action: context.t('sign_out')) && context.mounted) await guard(context, s.signOut);
                    }),
              ])),
            ])));
  }
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.account});
  final Account account;
  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.account.name), _username = TextEditingController(text: widget.account.username), _bio = TextEditingController(text: widget.account.bio);
  late String? _avatar = widget.account.avatarUrl;
  @override
  void dispose() {
    for (final c in [_name, _username, _bio]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _photo() async {
    final repo = context.session.repo;
    await guard(context, () async {
      final url = await pickImageUrl((e, b, m) => repo.upload('avatars', e, b, m), (p) => repo.publicUrl('avatars', p), 512);
      if (url != null && mounted) setState(() => _avatar = url);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('edit_profile'))),
      body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(Kawn.gap), children: [
            Centered(
                maxWidth: 520,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: Avatar(name: _name.text, url: _avatar, size: 104)),
                  Wrap(alignment: WrapAlignment.center, children: [TextButton(onPressed: _photo, child: Text(context.t('change_photo'))), if (_avatar != null) TextButton(onPressed: () => setState(() => _avatar = null), child: Text(context.t('remove')))]),
                  const SizedBox(height: 12),
                  TextFormField(controller: _name, maxLength: 60, decoration: InputDecoration(labelText: context.t('name')), validator: (v) => (v ?? '').trim().length >= 2 ? null : context.t('name_required')),
                  const SizedBox(height: 8),
                  TextFormField(controller: _username, maxLength: 30, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: context.t('username'), helperText: context.t('username_hint')), validator: (v) => (v ?? '').trim().isEmpty || RegExp(r'^[a-z0-9_.]{3,30}$').hasMatch(v!.trim()) ? null : context.t('username_hint')),
                  const SizedBox(height: 8),
                  TextFormField(controller: _bio, maxLength: 500, minLines: 3, maxLines: 6, decoration: InputDecoration(labelText: context.t('bio'))),
                  const SizedBox(height: 12),
                  BusyButton(
                      label: context.t('save'),
                      onPressed: () async {
                        if (!_form.currentState!.validate()) return;
                        final s = context.session, u = _username.text.trim();
                        if (await guard(context, () => s.repo.updateProfile({'display_name': _name.text.trim(), 'username': u.isEmpty ? null : u, 'bio': _bio.text.trim(), 'avatar_url': _avatar}), success: context.t('saved_ok'))) {
                          await s.refresh();
                          if (context.mounted) Navigator.pop(context);
                        }
                      }),
                ])),
          ])));
}

/// Lets the user pick a picture, uploads it and returns its public address (null when cancelled).
Future<String?> pickImageUrl(Future<String> Function(String ext, Uint8List bytes, String mime) upload, String Function(String path) url, double maxSize) async {
  final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: maxSize, maxHeight: maxSize * 1.6, imageQuality: 88);
  if (f == null) return null;
  final b = await f.readAsBytes();
  final type = imageType(b);
  if (type == null) throw const AppError('image_type');
  if (b.length > 5 * 1024 * 1024) throw const AppError('file_too_large');
  return url(await upload(type.$1, b, type.$2));
}

/// Decides by content, not by file name.
(String, String)? imageType(List<int> b) {
  if (b.length > 3 && b[0] == 0xFF && b[1] == 0xD8) return ('jpg', 'image/jpeg');
  if (b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return ('png', 'image/png');
  if (b.length > 12 && b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57 && b[9] == 0x45) return ('webp', 'image/webp');
  return null;
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final st = context.watch<AppSettings>(), s = context.watch<Session>(), a = s.account;
    Widget pref(String key) => SwitchListTile(
        title: Text(context.t(key)), value: a?.pref(key) ?? true,
        onChanged: a == null
            ? null
            : (v) async {
                final push = context.read<PushService>();
                if (await guard(context, () => s.repo.updateProfile({key: v}))) {
                  await s.refresh();
                  await push.sync();
                }
              });
    return Scaffold(
        appBar: AppBar(title: Text(context.t('settings'))),
        body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
          Centered(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionTitle(context.t('appearance')),
            Padding(padding: const EdgeInsets.symmetric(horizontal: Kawn.gap), child: SegmentedButton<ThemeMode>(segments: [for (final m in ThemeMode.values) ButtonSegment(value: m, label: Text(context.t('mode_${m.name}'), maxLines: 1, overflow: TextOverflow.ellipsis))], selected: {st.themeMode}, onSelectionChanged: (v) => st.themeMode = v.first)),
            SectionTitle(context.t('language')),
            RadioGroup<String>(
                groupValue: st.lang,
                onChanged: (v) {
                  st.lang = v!;
                  if (a != null) s.repo.updateProfile({'language': v}).ignore();
                },
                child: Column(children: [for (final l in AppSettings.languages.entries) RadioListTile(value: l.key, title: Text(l.value))])),
            SectionTitle(context.t('notifications')),
            const PushTile(),
            pref('notify_new_books'), pref('notify_recommendations'), pref('notify_offers'),
            FutureBuilder(
                future: AdsGate.hasPrivacyOptions(),
                builder: (c, r) => r.data == true ? ListTile(leading: const Icon(Icons.privacy_tip_outlined), title: Text(c.t('ad_privacy')), onTap: AdsGate.showPrivacyOptions) : const SizedBox.shrink()),
          ])),
        ]));
  }
}

class BlockedPage extends StatelessWidget {
  const BlockedPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('blocked_people'))),
      body: Loader(
          load: context.session.repo.blockedPeople,
          builder: (c, rows, reload) => rows.isEmpty
              ? ListView(children: [SizedBox(height: 420, child: StateMessage(icon: Icons.block_rounded, title: c.t('no_blocked')))])
              : ListView(children: [
                  for (final r in rows)
                    ListTile(
                        leading: Avatar(name: '${(r['profiles'] as Map?)?['display_name'] ?? ''}', url: (r['profiles'] as Map?)?['avatar_url'], size: 40), title: Text('${(r['profiles'] as Map?)?['display_name'] ?? ''}'),
                        trailing: TextButton(
                            onPressed: () async {
                              if (await guard(c, () => c.session.setBlocked(r['blocked_id'], false))) await reload();
                            },
                            child: Text(c.t('unblock')))),
                ])));
}

class SecurityPage extends StatelessWidget {
  const SecurityPage({super.key});
  @override
  Widget build(BuildContext context) {
    final s = context.session, th = Theme.of(context), user = s.repo.db.auth.currentUser;
    final hasPassword = user?.identities?.any((i) => i.provider == 'email') ?? true;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('security'))),
        body: ListView(children: [
          ListTile(leading: const Icon(Icons.alternate_email_rounded), title: Text(context.t('email')), subtitle: Text(user?.email ?? '', textDirection: TextDirection.ltr, textAlign: TextAlign.start), trailing: user?.emailConfirmedAt != null ? Text(context.t('verified')) : null),
          if (hasPassword) ListTile(leading: const Icon(Icons.key_outlined), title: Text(context.t('change_password')), onTap: () => push(context, const ChangePasswordPage())),
          ListTile(leading: const Icon(Icons.block_rounded), title: Text(context.t('blocked_people')), onTap: () => push(context, const BlockedPage())),
          ListTile(leading: const Icon(Icons.mail_lock_outlined), title: Text(context.t('accept_invite')), subtitle: Text(context.t('accept_invite_body')), onTap: () => _invite(context)),
          ListTile(
              leading: const Icon(Icons.devices_outlined), title: Text(context.t('sign_out_everywhere')), subtitle: Text(context.t('sign_out_everywhere_body')),
              onTap: () async {
                if (await confirm(context, title: context.t('sign_out_everywhere'), action: context.t('sign_out')) && context.mounted) {
                  if (await guard(context, () => s.signOut(everywhere: true)) && context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                }
              }),
          const Divider(height: 32),
          ListTile(leading: Icon(Icons.delete_forever_outlined, color: th.colorScheme.error), title: Text(context.t('delete_account'), style: TextStyle(color: th.colorScheme.error)), subtitle: Text(context.t('delete_account_short')), onTap: () => _delete(context)),
        ]));
  }

  Future<void> _invite(BuildContext context) async {
    final token = await askText(context, title: context.t('accept_invite'), label: context.t('invite_code'));
    if (token == null || !context.mounted) return;
    final s = context.session;
    try {
      await s.repo.acceptInvite(token);
      await s.refresh();
      if (context.mounted) toast(context, context.t('invite_accepted'));
    } catch (e) {
      if (context.mounted) toast(context, context.t(isOffline(e) ? 'err_offline' : 'err_invite'));
    }
  }

  Future<void> _delete(BuildContext context) async {
    final word = context.t('delete_word');
    final typed = await askText(context, title: context.t('delete_account'), body: context.t('delete_account_body', {'word': word}), label: word, action: context.t('delete_account'));
    if (typed == null || !context.mounted) return;
    if (typed != word) return toast(context, context.t('delete_mismatch'));
    final s = context.session, d = context.read<Downloads>(), nav = Navigator.of(context), messenger = ScaffoldMessenger.of(context), done = context.t('account_deleted');
    if (!await guard(context, () async {
      await s.api.deleteAccount();
      await d.clear();
    })) {
      return;
    }
    try {
      await s.repo.signOut();
    } catch (_) {/* the account no longer exists */}
    nav.popUntil((r) => r.isFirst);
    messenger.showSnackBar(SnackBar(content: Text(done)));
  }
}

Future<String?> askText(BuildContext context, {required String title, String? body, required String label, String? action, String initial = '', int maxLength = 200, int lines = 1}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
              title: Text(title),
              content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (body != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text(body)), TextField(controller: c, autofocus: true, maxLength: maxLength, minLines: lines, maxLines: lines == 1 ? 1 : lines + 3, decoration: InputDecoration(labelText: label, counterText: ''))])),
              actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(context.t('cancel'))), FilledButton(onPressed: () => c.text.trim().isEmpty ? null : Navigator.pop(d, c.text.trim()), child: Text(action ?? context.t('confirm')))]));
}

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key});
  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _form = GlobalKey<FormState>(), _old = TextEditingController(), _new = TextEditingController();
  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('change_password'))),
      body: Centered(
          maxWidth: 420,
          child: Form(
              key: _form,
              child: ListView(padding: const EdgeInsets.all(24), children: [
                PasswordField(controller: _old, label: context.t('current_password'), validator: (v) => (v ?? '').isEmpty ? context.t('password_required') : null),
                const SizedBox(height: 16),
                PasswordField(controller: _new, label: context.t('new_password'), isNew: true, validator: (v) => validatePassword(context, v)),
                const SizedBox(height: 20),
                BusyButton(
                    label: context.t('save'),
                    onPressed: () async {
                      if (!_form.currentState!.validate()) return;
                      final auth = context.session.repo.db.auth;
                      final ok = await guard(context, () async {
                        // Proves the person holding the phone knows the current password.
                        await auth.signInWithPassword(email: auth.currentUser!.email, password: _old.text);
                        await auth.updateUser(UserAttributes(password: _new.text));
                      }, success: context.t('password_changed'));
                      if (ok && context.mounted) Navigator.pop(context);
                    }),
              ]))));
}

class ActivityPage extends StatelessWidget {
  const ActivityPage({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo, th = Theme.of(context);
    return Scaffold(
        appBar: AppBar(title: Text(context.t('activity'))),
        body: Loader(
            load: () async => (await repo.readingStats(), await repo.history()),
            builder: (c, d, _) => ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                  Centered(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(
                        padding: const EdgeInsets.all(Kawn.gap),
                        child: Wrap(spacing: 28, runSpacing: 18, children: [
                          for (final k in const ['days_30', 'started', 'finished', 'favorites', 'notes'])
                            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text('${d.$1[k] ?? 0}', style: th.textTheme.headlineMedium!.copyWith(color: th.colorScheme.primary)), Text(c.t('stat_$k'), style: th.textTheme.bodySmall)]),
                        ])),
                    SectionTitle(c.t('recent_reading')),
                    if (d.$2.isEmpty) Padding(padding: const EdgeInsets.all(Kawn.gap), child: Text(c.t('empty_reading_body'))),
                    for (final x in d.$2) ProgressTile(x),
                  ])),
                ])));
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('about'))),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        const Center(child: BrandMark(size: 96)),
        const SizedBox(height: 14),
        Text(context.t('app_name'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
        FutureBuilder(future: PackageInfo.fromPlatform(), builder: (c, s) => Text(s.hasData ? c.t('version', {'v': '${s.data!.version} (${s.data!.buildNumber})'}) : '', textAlign: TextAlign.center)),
        const SizedBox(height: 18),
        Text(context.t('about_body'), textAlign: TextAlign.center),
        const SizedBox(height: 18),
        const LegalLinks(),
        ListTile(leading: const Icon(Icons.copyright_rounded), title: Text(context.t('copyright_title')), subtitle: Text(context.t('copyright_body'))),
        ListTile(leading: const Icon(Icons.description_outlined), title: Text(context.t('licenses')), onTap: () => showLicensePage(context: context, applicationName: context.t('app_name'))),
      ]));
}
