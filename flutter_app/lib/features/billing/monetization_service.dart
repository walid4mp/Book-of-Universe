import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/app_config.dart';

class MonetizationService {
  final _store = InAppPurchase.instance;
  String? get _token => Supabase.instance.client.auth.currentSession?.accessToken;
  Map<String, String> get _headers => {'content-type': 'application/json', if (_token != null) 'authorization': 'Bearer $_token'};
  Future<Map<String, dynamic>> loadConfig() async {
    final r = await http.get(Uri.parse('${AppConfig.backendUrl}/monetization/config')).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('تعذر تحميل باقات الاشتراك والإعلانات.');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<Map<String, dynamic>> loadEntitlement() async {
    if (_token == null) throw Exception('سجّل الدخول أولاً.');
    final r = await http.get(Uri.parse('${AppConfig.backendUrl}/billing/me'), headers: _headers).timeout(const Duration(seconds: 20));
    if (r.statusCode != 200) throw Exception('تعذر التحقق من اشتراكك.');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }
  Future<ProductDetailsResponse> products(Set<String> ids) => _store.queryProductDetails(ids);
  Future<void> buy(ProductDetails product) async {
    if (!await _store.isAvailable()) throw Exception('متجر Google Play غير متاح على هذا الجهاز.');
    await _store.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product));
  }
  Future<void> verify(PurchaseDetails purchase) async {
    if (_token == null) throw Exception('انتهت الجلسة؛ سجّل الدخول مجدداً.');
    final token = purchase.verificationData.serverVerificationData;
    final r = await http.post(Uri.parse('${AppConfig.backendUrl}/billing/google-play/verify'), headers: _headers,
      body: jsonEncode({'productId': purchase.productID, 'purchaseToken': token})).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) {
      final data = jsonDecode(r.body) as Map<String, dynamic>;
      throw Exception(data['error'] == 'billing_not_configured' ? 'التحقق من Google Play لم يُفعّل على الخادم بعد.' : 'تعذر التحقق من عملية الشراء (${data['error'] ?? r.statusCode}).');
    }
    if (purchase.pendingCompletePurchase) await _store.completePurchase(purchase);
  }
}
