import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent;
import '../data/api.dart';
import '../data/models.dart';
import '../data/repo.dart';
import '../features/billing/monetization_service.dart';
import 'errors.dart';

/// Signed-in state shared by the whole app: account, roles, entitlement and unread count.
class Session extends ChangeNotifier {
  Session(this.repo, this.api, this.billing) {
    signedIn = repo.db.auth.currentSession != null;
    _sub = repo.db.auth.onAuthStateChange.listen(_onAuth, onError: (Object e) {
      authLinkError = !isOffline(e);
      notifyListeners();
    });
    if (signedIn) refresh();
  }
  final Repo repo;
  final Api api;
  final MonetizationService billing;
  StreamSubscription<Object?>? _sub;

  late bool signedIn;
  bool recovering = false;
  bool authLinkError = false;
  Account? account;
  Object? error;
  int unread = 0;
  Json entitlement = const {};
  Json adSettings = const {};

  /// Whether Google Play sells at least one plan here. Offers stay hidden until it does.
  bool canSubscribe = false;

  /// Set while signed in; push and downloads clean up through this.
  Future<void> Function()? beforeSignOut;

  bool get isPremium => account?.isPremium == true || entitlement['isPremium'] == true;
  bool get showAds => account != null && !isPremium && entitlement['removesAds'] == false && adSettings['ads_enabled'] == true && adSettings['banner_ads_enabled'] == true;

  void _onAuth(dynamic state) {
    final event = state.event as AuthChangeEvent;
    final now = state.session != null;
    if (event == AuthChangeEvent.passwordRecovery) recovering = true;
    if (now) authLinkError = false;
    if (now != signedIn || event == AuthChangeEvent.signedIn) {
      final changed = now != signedIn;
      signedIn = now;
      if (!now) {
        account = null;
        entitlement = const {};
        unread = 0;
        recovering = false;
      }
      notifyListeners();
      if (now && (changed || account == null)) refresh();
    } else if (recovering) {
      notifyListeners();
    }
  }

  void recoveryDone() {
    recovering = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    error = null;
    final cacheKey = signedIn ? 'account_${repo.uid}' : '';
    try {
      final a = await repo.account();
      if (!signedIn) return;
      account = a;
      await repo.prefs.setString(cacheKey, jsonEncode(a.raw));
      unawaited(repo.flushProgress());
      unawaited(repo.blockedPeople().then((_) => notifyListeners(), onError: (_) {})); // the saved list stays in use
      unawaited(refreshUnread());
      unawaited(refreshEntitlement());
    } catch (e) {
      final saved = repo.prefs.getString(cacheKey);
      if (isOffline(e) && saved != null) {
        account = Account.fromJson(Json.from(jsonDecode(saved)));
      } else {
        error = e;
      }
    }
    notifyListeners();
  }

  Future<void> setBlocked(String id, bool on) async {
    await repo.setBlocked(id, on);
    notifyListeners();
  }

  /// Returns whether there are more unread notifications than before.
  Future<bool> refreshUnread() async {
    try {
      final before = unread, now = await repo.unread();
      if (now == before) return false;
      unread = now;
      notifyListeners();
      return now > before;
    } catch (_) {
      return false; // badge only
    }
  }

  Future<void> refreshEntitlement() async {
    try {
      final r = await Future.wait([billing.loadEntitlement(), billing.loadConfig()]);
      final was = isPremium;
      entitlement = r[0];
      adSettings = Json.from(r[1]['settings'] as Map? ?? const {});
      if (was != isPremium) account = await repo.account();
      notifyListeners();
      final can = (await billing.planProducts([for (final p in r[1]['plans'] as List? ?? const []) Json.from(p)])).isNotEmpty;
      if (can == canSubscribe) return;
      canSubscribe = can;
      notifyListeners();
    } catch (_) {/* stays without ads and with the entitlement the database reported */}
  }

  Future<void> signOut({bool everywhere = false}) async {
    try {
      await beforeSignOut?.call();
    } catch (_) {/* best effort */}
    await repo.signOut(everywhere: everywhere);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
