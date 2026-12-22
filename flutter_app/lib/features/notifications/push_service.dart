// The token API stays the default on Android and is what the server sends to; FID registration is opt-in.
// ignore_for_file: deprecated_member_use
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import '../../core/app_config.dart';
import '../../core/session.dart';

enum PushState { unavailable, off, on, denied }

/// FCM registration. Broadcasts arrive through topics, personal messages through the device token.
class PushService extends ChangeNotifier {
  PushService(this._session);
  final Session _session;
  PushState state = PushState.unavailable;
  bool _ready = false;
  String? _token;

  Future<void> start(void Function(Map<String, dynamic> data) onOpen) async {
    if (kIsWeb || !AppConfig.pushConfigured) return;
    try {
      await Firebase.initializeApp(options: const FirebaseOptions(apiKey: AppConfig.firebaseApiKey, appId: AppConfig.firebaseAppId, messagingSenderId: AppConfig.firebaseSenderId, projectId: AppConfig.firebaseProjectId));
      _ready = true;
      FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpen(m.data));
      FirebaseMessaging.onMessage.listen((_) => _session.refreshUnread());
      FirebaseMessaging.instance.onTokenRefresh.listen((_) => sync());
      _session.beforeSignOut = _forget;
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) onOpen(initial.data);
      await sync();
    } catch (e) {
      debugPrint('push unavailable: ${e.runtimeType}');
    }
  }

  Future<void> sync() async {
    if (!_ready) return;
    final s = (await FirebaseMessaging.instance.getNotificationSettings()).authorizationStatus;
    state = switch (s) { AuthorizationStatus.authorized || AuthorizationStatus.provisional => PushState.on, AuthorizationStatus.denied => PushState.denied, _ => PushState.off };
    if (state == PushState.on && _session.account != null) {
      try {
        final t = await FirebaseMessaging.instance.getToken();
        if (t != null && t != _token) {
          await _session.repo.registerDevice(t);
          _token = t;
        }
        await FirebaseMessaging.instance.subscribeToTopic('all');
        _session.account!.pref('notify_offers') ? await FirebaseMessaging.instance.subscribeToTopic('offers') : await FirebaseMessaging.instance.unsubscribeFromTopic('offers');
      } catch (_) {/* retried on the next start */}
    }
    notifyListeners();
  }

  Future<void> enable() async {
    if (!_ready) return;
    await FirebaseMessaging.instance.requestPermission();
    await sync();
  }

  Future<void> _forget() async {
    final t = _token;
    _token = null;
    if (t != null) await _session.repo.unregisterDevice(t);
    await FirebaseMessaging.instance.deleteToken();
  }
}
