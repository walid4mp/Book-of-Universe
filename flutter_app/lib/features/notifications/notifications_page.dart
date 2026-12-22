import 'package:provider/provider.dart';
import '../../core/strings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../admin/admin_people.dart';
import '../billing/subscription_page.dart';
import '../book/book_page.dart';
import '../review/committee_page.dart';
import '../writing/studio_page.dart';
import 'push_service.dart';

/// Opens what a notification is about. Used by the list and by taps on push messages.
void openNotification(BuildContext c, String type, Map<String, dynamic> data) {
  final book = data['book_id'];
  if (type == 'new_submission') {
    push(c, const CommitteePage());
  } else if (type == 'new_report') {
    push(c, const AdminReportsPage());
  } else if (type.startsWith('review_')) {
    push(c, const StudioPage());
  } else if (type.startsWith('subscription_') || type == 'offer') {
    push(c, const SubscriptionPage());
  } else if (book is String && book.isNotEmpty) {
    push(c, BookByIdPage(book));
  }
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  int _version = 0;
  static const _icons = {
    'new_submission': Icons.fact_check_outlined, 'new_report': Icons.flag_outlined,
    'new_book': Icons.auto_stories_outlined, 'recommendation': Icons.recommend_outlined, 'offer': Icons.local_offer_outlined, 'app_update': Icons.system_update_outlined, 'announcement': Icons.campaign_outlined,
    'subscription_expiring': Icons.hourglass_bottom_rounded, 'subscription_expired': Icons.hourglass_empty_rounded, 'review_approve': Icons.task_alt_rounded, 'review_reject': Icons.block_rounded, 'review_revision_required': Icons.edit_note_rounded,
  };

  Future<void> _read([List<String>? ids]) async {
    final s = context.session;
    if (await guard(context, () => s.repo.markRead(ids))) await s.refreshUnread();
  }

  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), repo = context.session.repo;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('notifications')), actions: [
          IconButton(
              tooltip: context.t('mark_all_read'),
              onPressed: () async {
                await _read();
                if (mounted) setState(() => _version++);
              },
              icon: const Icon(Icons.done_all_rounded)),
        ]),
        body: PagedList<AppNotification>(
            key: ValueKey(_version), pageSize: 30, header: const PushTile(onlyWhenOff: true), load: (o) => repo.notifications(offset: o),
            empty: StateMessage(icon: Icons.notifications_none_rounded, title: context.t('no_notifications'), body: context.t('no_notifications_body')),
            item: (c, n, reload) => ListTile(
                tileColor: n.isRead ? null : th.colorScheme.primary.withValues(alpha: .07), shape: const RoundedRectangleBorder(), leading: Icon(_icons[n.type] ?? Icons.notifications_none_rounded),
                title: Text(Strings.has('n_${n.type}') ? c.t('n_${n.type}') : n.title, style: TextStyle(fontWeight: n.isRead ? FontWeight.w400 : FontWeight.w600)),
                subtitle: Text([if (Strings.has('n_${n.type}')) n.title, if (n.body.isNotEmpty) n.body, shortDate(c, n.createdAt)].join('\n')),
                onTap: () async {
                  if (!n.isRead) _read([n.id]).then((_) => reload());
                  openNotification(c, n.type, n.data);
                })));
  }
}

class PushTile extends StatelessWidget {
  const PushTile({super.key, this.onlyWhenOff = false});
  final bool onlyWhenOff;
  @override
  Widget build(BuildContext context) {
    final p = context.watch<PushService>();
    if (onlyWhenOff && (p.state == PushState.on || p.state == PushState.unavailable)) return const SizedBox.shrink();
    return ListTile(
        leading: const Icon(Icons.notifications_active_outlined), title: Text(context.t('push_title')), subtitle: Text(context.t('push_${p.state.name}')),
        trailing: p.state == PushState.off ? FilledButton.tonal(onPressed: p.enable, child: Text(context.t('enable'))) : null);
  }
}
