import 'dart:async';
import 'package:flutter/material.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'monetization_service.dart';

class SubscriptionPage extends StatefulWidget { const SubscriptionPage({super.key}); @override State<SubscriptionPage> createState() => _SubscriptionPageState(); }
class _SubscriptionPageState extends State<SubscriptionPage> {
  final _service = MonetizationService();
  StreamSubscription<List<PurchaseDetails>>? _purchaseSub;
  List<Map<String, dynamic>> _plans = [];
  Map<String, dynamic> _entitlement = {};
  Map<String, ProductDetails> _products = {};
  bool _loading = true; String? _error; String? _working;
  @override void initState() { super.initState(); _purchaseSub = InAppPurchase.instance.purchaseStream.listen(_onPurchases, onError: (Object e) { if (mounted) setState(() => _error = 'تعذر إكمال الشراء: $e'); }); _load(); }
  Future<void> _load() async { try {
    final config = await _service.loadConfig();
    final plans = (config['plans'] as List? ?? []).cast<Map<String, dynamic>>();
    final ids = plans.map((p) => p['google_play_product_id']).whereType<String>().where((s) => s.isNotEmpty).toSet();
    final response = ids.isEmpty ? null : await _service.products(ids);
    final entitlement = await _service.loadEntitlement();
    if (!mounted) return;
    setState(() { _plans = plans; _products = {for (final p in response?.productDetails ?? <ProductDetails>[]) p.id: p}; _entitlement = entitlement; _loading = false; });
    if (response != null && response.notFoundIDs.isNotEmpty) setState(() => _error = 'بعض منتجات الاشتراك غير منشورة أو معرّفاتها غير مطابقة في Google Play Console.');
  } catch (e) { if (mounted) setState(() { _error = e.toString().replaceFirst('Exception: ', ''); _loading = false; }); } }
  Future<void> _onPurchases(List<PurchaseDetails> purchases) async { for (final p in purchases) { if (p.status == PurchaseStatus.pending) { if (mounted) setState(() => _working = p.productID); } else if (p.status == PurchaseStatus.error || p.status == PurchaseStatus.canceled) { if (mounted) setState(() { _working = null; _error = p.error?.message ?? 'تم إلغاء الشراء.'; }); } else if (p.status == PurchaseStatus.purchased || p.status == PurchaseStatus.restored) { try { await _service.verify(p); await _load(); if (mounted) setState(() { _working = null; _error = null; }); } catch (e) { if (mounted) setState(() { _working = null; _error = e.toString().replaceFirst('Exception: ', ''); }); } } } }
  Future<void> _restore() async { try { await InAppPurchase.instance.restorePurchases(); } catch (e) { if (mounted) setState(() => _error = 'تعذرت استعادة المشتريات: $e'); } }
  Future<void> _buy(Map<String, dynamic> plan) async { final id = plan['google_play_product_id'] as String?; final product = id == null ? null : _products[id]; if (product == null) { setState(() => _error = 'هذا المنتج غير متاح حالياً في Google Play.'); return; } setState(() { _working = id; _error = null; }); try { await _service.buy(product); } catch (e) { setState(() { _working = null; _error = e.toString(); }); } }
  @override void dispose() { _purchaseSub?.cancel(); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('اشتراكات KAWN')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
      Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: const LinearGradient(colors: [Color(0xFF33235D), Color(0xFF7658A9)])), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('ارتقِ بتجربتك مع KAWN', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)), const SizedBox(height: 8), Text((_entitlement['isPremium'] == true) ? 'اشتراكك الحالي: ${(_entitlement['plan'] as Map?)?['name_ar'] ?? 'مميز'}' : 'اختر الخطة المناسبة لك. يمكنك إلغاء التجديد من Google Play.', style: const TextStyle(color: Colors.white))])),
      if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 12), for (final plan in _plans.where((p) => p['id'] != 'free')) _planCard(plan),
      Center(child: TextButton.icon(onPressed: _working == null ? _restore : null, icon: const Icon(Icons.restore), label: const Text('استعادة المشتريات'))),
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('الدفع والاشتراكات تتم عبر Google Play. لا يتم تفعيل المزايا المدفوعة إلا بعد التحقق من إيصال الشراء على الخادم. الأسعار النهائية تظهر في شاشة Google Play قبل التأكيد.', textAlign: TextAlign.center))),
    ])));
  Widget _planCard(Map<String, dynamic> plan) { final id = plan['google_play_product_id'] as String?; final product = id == null ? null : _products[id]; final features = (plan['features'] as List? ?? []).cast<String>(); return Card(margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Expanded(child: Text('${plan['name_ar'] ?? plan['id']}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold))), if (plan['removes_ads'] == true) const Chip(label: Text('بدون إعلانات'))]), Text(product?.price ?? (plan['price_label'] ?? 'السعر يظهر في Google Play').toString(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)), const SizedBox(height: 8), for (final f in features) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [const Icon(Icons.check_circle, size: 17, color: Colors.green), const SizedBox(width: 8), Expanded(child: Text(f))])), const SizedBox(height: 12), SizedBox(width: double.infinity, child: FilledButton(onPressed: product == null || _working != null ? null : () => _buy(plan), child: Text(_working == id ? 'جارٍ فتح Google Play...' : 'اشترك الآن')))]))); }
}
