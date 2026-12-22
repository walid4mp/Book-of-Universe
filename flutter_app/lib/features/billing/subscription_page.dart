import 'package:in_app_purchase/in_app_purchase.dart' show ProductDetails;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/app_config.dart';
import '../../core/session.dart';
import '../../core/settings.dart';
import '../../core/ui.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../auth/auth_page.dart' show LegalLinks;
import 'purchases.dart';

String planName(Json plan, String lang) {
  final n = '${plan['name_$lang'] ?? ''}';
  return n.isEmpty ? '${plan['name_ar'] ?? plan['id']}' : n;
}

class SubscriptionPage extends StatefulWidget {
  const SubscriptionPage({super.key});
  @override
  State<SubscriptionPage> createState() => _SubscriptionPageState();
}

class _SubscriptionPageState extends State<SubscriptionPage> {
  bool _yearly = false;
  late final _purchases = context.read<Purchases>()..addListener(_onPurchase);

  @override
  void initState() {
    super.initState();
    _purchases.message = null;
  }

  @override
  void dispose() {
    _purchases.removeListener(_onPurchase);
    super.dispose();
  }

  void _onPurchase() {
    final m = _purchases.message;
    if (m == null || !mounted) return;
    _purchases.message = null;
    toast(context, context.t(m));
  }

  Future<({List<Json> plans, int freeAi, Map<String, ProductDetails> products, Json entitlement})> _load() async {
    final s = context.session;
    final r = await Future.wait([s.billing.loadConfig(), s.billing.loadEntitlement()]);
    final plans = [for (final p in r[0]['plans'] as List? ?? const []) Json.from(p)];
    Map<String, ProductDetails> products = const {};
    try {
      products = await s.billing.products({for (final p in plans) if (p['google_play_product_id'] != null) '${p['google_play_product_id']}'});
    } catch (_) {/* no store here: plans stay visible, buying is disabled */}
    return (plans: plans, freeAi: ((r[0]['settings'] as Map?)?['free_ai_daily_limit'] as num? ?? 10).toInt(), products: products, entitlement: r[1]);
  }

  Future<void> _buy(ProductDetails p, String? replacing) async {
    _purchases.begin(p.id);
    try {
      await context.session.billing.buy(p, replacing: replacing);
    } catch (e) {
      _purchases.fail(e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(context.t('subscription')), actions: [IconButton(tooltip: context.t('billing_history'), onPressed: () => push(context, const BillingHistoryPage()), icon: const Icon(Icons.receipt_long_outlined))]),
      body: Loader(load: _load, builder: (c, d, reload) => _content(c, d.plans, d.freeAi, d.products, d.entitlement, reload)));

  Widget _content(BuildContext context, List<Json> plans, int freeAi, Map<String, ProductDetails> products, Json ent, Future<void> Function() reload) {
    final th = Theme.of(context), lang = context.watch<AppSettings>().lang, working = context.watch<Purchases>().working;
    context.watch<Session>();
    final period = _yearly ? 'year' : 'month';
    final paid = plans.where((p) => p['id'] != 'free' && p['billing_period'] == period).toList();
    final current = ent['plan'] as Map?, sub = ent['subscription'] as Map?;
    final viaPlay = sub?['provider'] == 'google_play';
    final currentProduct = viaPlay ? (plans.where((p) => p['id'] == sub!['plan_id']).firstOrNull ?? const {})['google_play_product_id'] as String? : null;
    return ListView(padding: const EdgeInsets.fromLTRB(Kawn.gap, 8, Kawn.gap, 32), children: [
      Centered(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(context.t('premium_headline'), style: th.textTheme.headlineMedium),
        const SizedBox(height: 6),
        Text(context.t('premium_body'), style: th.textTheme.bodyLarge),
        if (current != null)
          Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Card(
                  color: th.colorScheme.primary.withValues(alpha: .1),
                  child: ListTile(
                      leading: Icon(Icons.verified_outlined, color: th.colorScheme.primary),
                      title: Text(context.t('current_plan', {'plan': planName(Json.from(current), lang)})),
                      subtitle: sub?['expires_at'] == null ? null : Text(context.t(sub!['auto_renewing'] == true ? 'renews_on' : 'ends_on', {'date': shortDate(context, DateTime.parse(sub['expires_at']).toLocal())})),
                      trailing: viaPlay ? TextButton(onPressed: () => launchUrl(Uri.parse('https://play.google.com/store/account/subscriptions?package=${AppConfig.scheme}'), mode: LaunchMode.externalApplication), child: Text(context.t('manage'))) : null))),
        const SizedBox(height: 22),
        SegmentedButton<bool>(segments: [ButtonSegment(value: false, label: Text(context.t('monthly'))), ButtonSegment(value: true, label: Text(context.t('yearly')))], selected: {_yearly}, onSelectionChanged: (v) => setState(() => _yearly = v.first)),
        const SizedBox(height: 14),
        for (final p in paid)
          _PlanCard(
              name: planName(p, lang), ai: (p['ai_monthly_limit'] as num).toInt(), noAds: p['removes_ads'] == true, isCurrent: sub?['plan_id'] == p['id'],
              price: products[p['google_play_product_id']]?.price, period: context.t(_yearly ? 'per_year' : 'per_month'),
              busy: working != null && working == p['google_play_product_id'], label: context.t(viaPlay ? 'switch_plan' : 'subscribe'),
              onBuy: working != null || products[p['google_play_product_id']] == null || sub?['plan_id'] == p['id'] ? null : () => _buy(products[p['google_play_product_id']]!, currentProduct)),
        if (paid.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(context.t('no_plans'), textAlign: TextAlign.center)),
        if (products.isEmpty && paid.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(context.t('store_unavailable_note'), style: th.textTheme.bodyMedium!.copyWith(color: th.colorScheme.error))),
        const SizedBox(height: 16),
        Text(context.t('compare_plans'), style: th.textTheme.titleLarge),
        const SizedBox(height: 10),
        _Comparison(freeAi: freeAi, paid: paid, lang: lang),
        const SizedBox(height: 18),
        BusyButton(
            outlined: true, label: context.t('restore_purchases'), icon: Icons.restore_rounded,
            onPressed: () => guard(context, () async {
                  await context.session.billing.restore();
                  await reload();
                }, success: context.t('restore_done'))),
        const SizedBox(height: 14),
        Text(context.t('billing_note'), style: th.textTheme.bodySmall!.copyWith(color: th.colorScheme.onSurfaceVariant)),
        const LegalLinks(),
      ])),
    ]);
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.name, required this.ai, required this.noAds, required this.isCurrent, required this.price, required this.period, required this.busy, required this.label, required this.onBuy});
  final String name, period, label;
  final int ai;
  final bool noAds, isCurrent, busy;
  final String? price;
  final VoidCallback? onBuy;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    Widget row(String t) => Padding(padding: const EdgeInsets.only(top: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.check_rounded, size: 20, color: th.colorScheme.primary), const SizedBox(width: 8), Expanded(child: Text(t))]));
    return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, children: [Text(name, style: th.textTheme.titleLarge), if (price != null) Text('$price $period', style: th.textTheme.titleMedium)]),
              row(context.t('feature_all_books')),
              row(context.t('feature_ai_monthly', {'n': '$ai'})),
              if (noAds) row(context.t('feature_no_ads')),
              const SizedBox(height: 14),
              FilledButton(onPressed: onBuy, child: busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(isCurrent ? context.t('your_plan') : label)),
            ])));
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison({required this.freeAi, required this.paid, required this.lang});
  final int freeAi;
  final List<Json> paid;
  final String lang;
  @override
  Widget build(BuildContext context) {
    final th = Theme.of(context);
    Widget yes(bool v) => Icon(v ? Icons.check_rounded : Icons.remove_rounded, color: v ? th.colorScheme.primary : th.colorScheme.onSurfaceVariant, semanticLabel: context.t(v ? 'yes' : 'no'));
    TableRow row(String key, List<Widget> cells, {bool head = false}) => TableRow(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: th.colorScheme.outlineVariant))),
        children: [Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(key, style: head ? th.textTheme.titleSmall : null)), for (final c in cells) Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12), child: Center(child: c))]);
    return Table(columnWidths: const {0: FlexColumnWidth(1.7)}, defaultVerticalAlignment: TableCellVerticalAlignment.middle, children: [
      row('', [Text(context.t('free'), style: th.textTheme.titleSmall, textAlign: TextAlign.center), for (final p in paid) Text(planName(p, lang), style: th.textTheme.titleSmall, textAlign: TextAlign.center)], head: true),
      row(context.t('free_books'), [yes(true), for (final _ in paid) yes(true)]),
      row(context.t('premium_books'), [yes(false), for (final _ in paid) yes(true)]),
      row(context.t('without_ads'), [yes(false), for (final p in paid) yes(p['removes_ads'] == true)]),
      row(context.t('ai_requests'), [Text(context.t('n_daily', {'n': '$freeAi'}), textAlign: TextAlign.center), for (final p in paid) Text(context.t('n_monthly', {'n': '${p['ai_monthly_limit']}'}), textAlign: TextAlign.center)]),
    ]);
  }
}

class BillingHistoryPage extends StatelessWidget {
  const BillingHistoryPage({super.key});
  @override
  Widget build(BuildContext context) {
    final repo = context.session.repo, lang = context.watch<AppSettings>().lang;
    return Scaffold(
        appBar: AppBar(title: Text(context.t('billing_history'))),
        body: Loader(
            load: () => Future.wait([repo.subscriptions(), repo.payments()]),
            builder: (c, d, _) => d[0].isEmpty && d[1].isEmpty
                ? ListView(children: [SizedBox(height: 420, child: StateMessage(icon: Icons.receipt_long_outlined, title: c.t('no_billing'), body: c.t('no_billing_body')))])
                : ListView(padding: const EdgeInsets.only(bottom: 32), children: [
                    SectionTitle(c.t('subscriptions')),
                    for (final s in d[0])
                      ListTile(title: Text(planName(Json.from(s['subscription_plans'] as Map? ?? {'id': s['plan_id']}), lang)), subtitle: Text([c.t('sub_${s['status']}'), if (s['expires_at'] != null) c.t('until', {'date': shortDate(c, DateTime.parse(s['expires_at']).toLocal())})].join(c.t('comma'))),
                          trailing: Text(c.t(s['provider'] == 'admin_grant' ? 'granted' : 'google_play'))),
                    if (d[1].isNotEmpty) SectionTitle(c.t('payments')),
                    for (final p in d[1])
                      ListTile(title: Text('${((p['amount_micros'] as num) / 1e6).toStringAsFixed(2)} ${p['currency']}', textDirection: TextDirection.ltr, textAlign: TextAlign.start), subtitle: Text('${shortDate(c, DateTime.parse(p['paid_at']).toLocal())}\n${p['order_id']}'), isThreeLine: true, trailing: p['is_test'] == true ? Text(c.t('test_payment')) : null),
                  ])));
  }
}
