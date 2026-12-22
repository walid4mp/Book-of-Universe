import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import '../../core/errors.dart';
import '../../core/session.dart';

/// Listens for the whole app lifetime, so a purchase finished after a restart or a pending payment is still verified.
class Purchases extends ChangeNotifier {
  Purchases(this._session);
  final Session _session;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  String? working;

  /// Translation key of the latest outcome, consumed by the subscription page.
  String? message;
  final _waiting = <PurchaseDetails>[];

  void start() {
    if (kIsWeb || _sub != null) return;
    try {
      _sub = _session.billing.purchases.listen(_handle, onError: (_) => _finish('err_generic'));
      _session.addListener(_retryWaiting);
    } catch (_) {/* no store on this platform */}
  }

  void begin(String productId) {
    working = productId;
    message = null;
    notifyListeners();
  }

  void fail(Object e) => _finish(errorKey(e));

  void _finish(String? key) {
    working = null;
    message = key;
    notifyListeners();
  }

  void _retryWaiting() {
    if (_session.account == null || _waiting.isEmpty) return;
    final again = [..._waiting];
    _waiting.clear();
    _handle(again);
  }

  Future<void> _handle(List<PurchaseDetails> list) async {
    for (final p in list) {
      switch (p.status) {
        case PurchaseStatus.pending:
          _finish('purchase_pending');
        case PurchaseStatus.canceled:
          _finish(null);
        case PurchaseStatus.error:
          _finish('err_purchase_failed');
        case PurchaseStatus.purchased || PurchaseStatus.restored:
          if (!_session.signedIn) {
            _waiting.add(p);
            continue;
          }
          try {
            await _session.billing.verify(p);
            await _session.refresh();
            await _session.refreshEntitlement();
            _finish('purchase_done');
          } catch (e) {
            _finish(errorKey(e));
          }
      }
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _session.removeListener(_retryWaiting);
    super.dispose();
  }
}
