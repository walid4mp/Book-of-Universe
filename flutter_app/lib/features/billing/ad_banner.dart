import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:provider/provider.dart';
import '../../core/app_config.dart';
import '../../core/session.dart';
import '../../core/ui.dart';

/// Consent (GDPR) is collected through Google's UMP before the SDK starts or any ad is requested.
class AdsGate {
  static Future<bool>? _ready;
  static Future<bool> ready() => _ready ??= _prepare();

  static Future<bool> _prepare() async {
    final done = Completer<void>();
    ConsentInformation.instance.requestConsentInfoUpdate(ConsentRequestParameters(), () => ConsentForm.loadAndShowConsentFormIfRequired((_) => done.complete()), (_) => done.complete());
    await done.future;
    if (!await ConsentInformation.instance.canRequestAds()) {
      _ready = null;
      return false;
    }
    await MobileAds.instance.initialize();
    return true;
  }

  static Future<bool> hasPrivacyOptions() async =>
      !kIsWeb && AppConfig.admobBannerAndroid.isNotEmpty && await ConsentInformation.instance.getPrivacyOptionsRequirementStatus() == PrivacyOptionsRequirementStatus.required;
  static Future<void> showPrivacyOptions() => ConsentForm.showPrivacyOptionsForm((_) {});
}

/// Shown to free readers only, when the administrator enabled banners. Takes no space otherwise.
class KawnAdBanner extends StatefulWidget {
  const KawnAdBanner({super.key});
  @override
  State<KawnAdBanner> createState() => _KawnAdBannerState();
}

class _KawnAdBannerState extends State<KawnAdBanner> {
  BannerAd? _ad;
  bool _started = false, _loaded = false;

  Future<void> _load(int width) async {
    try {
      if (!await AdsGate.ready() || !mounted) return;
      final size = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width) ?? AdSize.banner;
      if (!mounted) return;
      _ad = BannerAd(
          adUnitId: AppConfig.admobBannerAndroid, size: size, request: const AdRequest(),
          listener: BannerAdListener(
              onAdLoaded: (_) => mounted ? setState(() => _loaded = true) : null,
              onAdFailedToLoad: (ad, _) {
                ad.dispose();
                _ad = null;
              }));
      await _ad!.load();
    } catch (_) {/* ads never block reading */}
  }

  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || AppConfig.admobBannerAndroid.isEmpty || !context.select<Session, bool>((s) => s.showAds)) return const SizedBox.shrink();
    if (!_started) {
      _started = true;
      _load(MediaQuery.sizeOf(context).width.truncate());
    }
    if (!_loaded || _ad == null) return const SizedBox.shrink();
    return SizedBox(width: _ad!.size.width.toDouble(), height: _ad!.size.height.toDouble(), child: AdWidget(ad: _ad!));
  }
}
