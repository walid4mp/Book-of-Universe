import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../review/committee_page.dart';
import 'admin_catalog.dart';
import 'admin_people.dart';
import 'admin_system.dart';

/// Every figure and action here is authorised on the server; hiding this page is only a convenience.
class AdminPage extends StatelessWidget {
  const AdminPage({super.key});
  @override
  Widget build(BuildContext context) {
    final sections = <(IconData, String, Widget)>[
      (Icons.menu_book_outlined, 'admin_books', const AdminBooksPage()),
      (Icons.fact_check_outlined, 'committee', const CommitteePage()),
      (Icons.category_outlined, 'categories', const AdminCategoriesPage()),
      (Icons.person_outline_rounded, 'authors', const AdminAuthorsPage()),
      (Icons.group_outlined, 'users', const AdminUsersPage()),
      (Icons.workspace_premium_outlined, 'subscriptions', const AdminSubscriptionsPage()),
      (Icons.campaign_outlined, 'send_notification', const AdminNotifyPage()),
      (Icons.flag_outlined, 'reports', const AdminReportsPage()),
      (Icons.ads_click_rounded, 'ads_and_limits', const AdminMonetizationPage()),
      (Icons.settings_outlined, 'app_settings', const AdminSettingsPage()),
      (Icons.history_rounded, 'audit_log', const AdminAuditPage()),
    ];
    return Scaffold(
        appBar: AppBar(title: Text(context.t('admin'))),
        body: Loader(
            load: context.session.repo.adminStats,
            builder: (c, s, _) => ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                  Centered(
                      maxWidth: 960,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _Figures(s),
                        SectionTitle(c.t('manage')),
                        for (final x in sections)
                          ListTile(
                              leading: Icon(x.$1), title: Text(c.t(x.$2)),
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                if (x.$2 == 'reports' && (s['reports_open'] as num) > 0) Badge(label: Text('${s['reports_open']}')),
                                if (x.$2 == 'committee' && (s['books_pending'] as num) > 0) Badge(label: Text('${s['books_pending']}')),
                                const Icon(Icons.chevron_right_rounded),
                              ]),
                              onTap: () => push(c, x.$3)),
                        DayBars(title: c.t('reads_14d'), rows: [for (final r in s['reads_by_day'] as List? ?? const []) (day: DateTime.parse(r['day']), value: (r['reads'] as num).toInt())]),
                        DayBars(title: c.t('signups_14d'), rows: [for (final r in s['signups_by_day'] as List? ?? const []) (day: DateTime.parse(r['day']), value: (r['count'] as num).toInt())]),
                        if ((s['top_books'] as List).isNotEmpty) SectionTitle(c.t('most_read')),
                        for (final b in s['top_books'] as List) ListTile(title: Text('${b['title']}'), subtitle: Text('${b['author_name']}'), trailing: Text(c.t('n_reads', {'n': '${b['read_count']}'}))),
                      ])),
                ])));
  }
}

class _Figures extends StatelessWidget {
  const _Figures(this.s);
  final Json s;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), money = s['revenue'] as List;
    final items = <(String, String, String?)>[
      ('users', '${s['users']}', context.t('plus_30d', {'n': '${s['users_30d']}'})), ('active_readers', '${s['active_readers_7d']}', context.t('last_7_days')), ('books_published', '${s['books_published']}', context.t('of_total', {'n': '${s['books']}'})),
      ('reads', '${s['reads']}', null), ('subscribers', '${s['subscriptions_active']}', null), ('ai_requests', '${s['ai_requests_30d']}', context.t('last_30_days')),
      if (money.isEmpty) ('revenue', '0', context.t('no_revenue')),
      for (final m in money) ('revenue', '${m['total']} ${m['currency']}', context.t('plus_30d', {'n': '${m['last_30d']}'})),
    ];
    return Padding(
        padding: const EdgeInsets.all(Kawn.gap),
        child: LayoutBuilder(builder: (_, box) {
          final cols = box.maxWidth > 720 ? 4 : box.maxWidth > 460 ? 3 : 2, w = (box.maxWidth - 12 * (cols - 1)) / cols;
          return Wrap(spacing: 12, runSpacing: 12, children: [
            for (final i in items)
              SizedBox(
                  width: w,
                  child: Card(
                      child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(context.t(i.$1), style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)),
                            FittedBox(fit: BoxFit.scaleDown, child: Text(i.$2, style: th.textTheme.headlineMedium)),
                            Text(i.$3 ?? '', style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)),
                          ])))),
          ]);
        }));
  }
}

/// One series per chart, single hue, zero baseline. Tap a bar for its exact value.
class DayBars extends StatefulWidget {
  const DayBars({super.key, required this.title, required this.rows});
  final String title;
  final List<({DateTime day, int value})> rows;
  @override
  State<DayBars> createState() => _DayBarsState();
}

class _DayBarsState extends State<DayBars> {
  int? _sel;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context), rows = widget.rows;
    if (rows.isEmpty) return const SizedBox.shrink();
    final max = rows.map((r) => r.value).reduce((a, b) => a > b ? a : b), total = rows.fold(0, (a, r) => a + r.value);
    final fmt = MaterialLocalizations.of(context);
    final sel = _sel == null ? null : rows[_sel!];
    return Padding(
        padding: const EdgeInsets.fromLTRB(Kawn.gap, 24, Kawn.gap, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: th.textTheme.titleMedium),
          Text(sel == null ? context.t('total_n', {'n': '$total'}) : '${fmt.formatMediumDate(sel.day)}: ${sel.value}', style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 10),
          SizedBox(
              height: 120,
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (var i = 0; i < rows.length; i++)
                  Expanded(
                      child: Semantics(
                          label: '${fmt.formatMediumDate(rows[i].day)}: ${rows[i].value}', button: true, excludeSemantics: true,
                          child: GestureDetector(
                              behavior: HitTestBehavior.opaque, onTap: () => setState(() => _sel = _sel == i ? null : i),
                              child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Container(margin: const EdgeInsets.symmetric(horizontal: 2), height: rows[i].value == 0 ? 2 : 4 + 112 * rows[i].value / max, decoration: BoxDecoration(color: rows[i].value == 0 ? th.colorScheme.outlineVariant : th.colorScheme.primary.withValues(alpha: _sel == null || _sel == i ? 1 : .4), borderRadius: const BorderRadius.vertical(top: Radius.circular(4)))))))),
              ])),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [for (final r in [rows.first, rows.last]) Text(fmt.formatShortMonthDay(r.day), style: th.textTheme.labelSmall)]),
        ]));
  }
}
