import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart' show ReplacementMode;
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import '../../core/errors.dart';
import '../../data/api.dart';
import '../../data/models.dart';

/// Google Play billing. A purchase unlocks nothing until the backend has verified it with Google.
class MonetizationService {
  MonetizationService(this._api, this._userId);
  final Api _api;
  final String? Function() _userId;
  InAppPurchase get _store => InAppPurchase.instance;

  Future<Json> loadConfig() => _api.call('GET', '/monetization/config');
  Future<Json> loadEntitlement() => _api.call('GET', '/billing/me');
  Stream<List<PurchaseDetails>> get purchases => _store.purchaseStream;

  /// Play products of [plans], or none where there is no working store.
  Future<Map<String, ProductDetails>> planProducts(List<Json> plans) async {
    try {
      return await products({for (final p in plans) if (p['google_play_product_id'] != null) '${p['google_play_product_id']}'});
    } catch (_) {
      return const {};
    }
  }

  /// Products published in Google Play, by id. Empty when the store is unavailable.
  Future<Map<String, ProductDetails>> products(Set<String> ids) async {
    // A device without Play services may never answer.
    const wait = Duration(seconds: 8);
    if (ids.isEmpty || !await _store.isAvailable().timeout(wait, onTimeout: () => false)) return const {};
    final r = await _store.queryProductDetails(ids).timeout(wait);
    final out = <String, ProductDetails>{};
    // Play lists every offer of a subscription; keep the first, which is the base plan's default offer.
    for (final p in r.productDetails) {
      out.putIfAbsent(p.id, () => p);
    }
    return out;
  }

  /// [replacing] is the product the reader already pays for: Play then switches plans instead of charging twice.
  Future<void> buy(ProductDetails product, {String? replacing}) async {
    if (!await _store.isAvailable()) throw const AppError('store_unavailable');
    ChangeSubscriptionParam? change;
    if (replacing != null && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final past = await _store.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>().queryPastPurchases();
      final old = past.pastPurchases.where((p) => p.productID == replacing).firstOrNull;
      // Bought with another Google account: buying again here would charge the reader twice.
      if (old == null) throw const AppError('other_store_account');
      change = ChangeSubscriptionParam(oldPurchaseDetails: old, replacementMode: ReplacementMode.withTimeProration);
    }
    // The account id is sent (obfuscated field) so the backend can reject a token bound to another account.
    final param = GooglePlayPurchaseParam(productDetails: product, applicationUserName: _userId(), changeSubscriptionParam: change, offerToken: product is GooglePlayProductDetails ? product.offerToken : null);
    if (!await _store.buyNonConsumable(purchaseParam: param)) throw const AppError('store_unavailable');
  }

  Future<void> restore() => _store.restorePurchases(applicationUserName: _userId());

  Future<void> verify(PurchaseDetails p) async {
    await _api.call('POST', '/billing/google-play/verify', body: {'productId': p.productID, 'purchaseToken': p.verificationData.serverVerificationData});
    if (p.pendingCompletePurchase) await _store.completePurchase(p);
  }
}
