import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../../core/app_config.dart';
import 'monetization_service.dart';

class KawnAdBanner extends StatefulWidget { const KawnAdBanner({super.key}); @override State<KawnAdBanner> createState() => _KawnAdBannerState(); }
class _KawnAdBannerState extends State<KawnAdBanner> {
  BannerAd? _ad; bool _ready = false;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try {
      final service = MonetizationService();
      final config = await service.loadConfig();
      final settings = (config['settings'] as Map?) ?? {};
      if (settings['ads_enabled'] != true || settings['banner_ads_enabled'] != true) return;
      final entitlement = await service.loadEntitlement();
      if (entitlement['removesAds'] == true || !mounted) return;
      final ad = BannerAd(adUnitId: AppConfig.admobBannerAndroid, size: AdSize.banner, request: const AdRequest(), listener: BannerAdListener(
        onAdLoaded: (ad) { if (mounted) setState(() { _ad = ad as BannerAd; _ready = true; }); },
        onAdFailedToLoad: (ad, error) { ad.dispose(); },
      ));
      await ad.load();
    } catch (_) { /* Ads are optional; never block the reading experience. */ }
  }
  @override void dispose() { _ad?.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => _ready && _ad != null ? SizedBox(width: _ad!.size.width.toDouble(), height: _ad!.size.height.toDouble(), child: AdWidget(ad: _ad!)) : const SizedBox.shrink();
}
