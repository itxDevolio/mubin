import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../services/ad_helper.dart';

class AdBannerWidget extends StatefulWidget {
  const AdBannerWidget({super.key});

  @override
  State<AdBannerWidget> createState() => _AdBannerWidgetState();
}

class _AdBannerWidgetState extends State<AdBannerWidget> {
  BannerAd? _bannerAd;
  bool _isLoaded = false;
  int _requestedWidth = 0;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    AdHelper.canRequestAds.addListener(_handleConsentChange);
  }

  void _handleConsentChange() {
    if (!mounted) return;
    if (!AdHelper.canRequestAds.value) {
      _loadGeneration++;
      final ad = _bannerAd;
      setState(() {
        _bannerAd = null;
        _isLoaded = false;
      });
      ad?.dispose();
    } else {
      setState(() {});
    }
  }

  void _loadAd(int width) async {
    final generation = ++_loadGeneration;
    final size =
        await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(width);
    if (!mounted || generation != _loadGeneration || size == null) return;

    final banner = BannerAd(
      adUnitId: AdHelper.bannerAdUnitId,
      request: const AdRequest(),
      size: size,
      listener: BannerAdListener(
        onAdImpression: (ad) => AdHelper.recordBannerImpression(),
        onAdLoaded: (ad) {
          if (!mounted || !identical(_bannerAd, ad)) return;
          setState(() => _isLoaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('Banner ad failed to load: $error');
          ad.dispose();
          if (mounted && identical(_bannerAd, ad)) {
            setState(() {
              _bannerAd = null;
              _isLoaded = false;
            });
          }
        },
      ),
    );

    final previousAd = _bannerAd;
    setState(() {
      _bannerAd = banner;
      _isLoaded = false;
    });
    previousAd?.dispose();
    banner.load();
  }

  @override
  void dispose() {
    AdHelper.canRequestAds.removeListener(_handleConsentChange);
    _loadGeneration++;
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth.floor()
            : MediaQuery.sizeOf(context).width.floor();
        if (!AdHelper.canRequestAds.value) {
          return const SizedBox.shrink();
        }

        if (width > 0 && width != _requestedWidth) {
          _requestedWidth = width;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _loadAd(width);
          });
        }

        final ad = _bannerAd;
        if (!_isLoaded || ad == null) return const SizedBox.shrink();

        return SizedBox(
          width: ad.size.width.toDouble(),
          height: ad.size.height.toDouble(),
          child: AdWidget(ad: ad),
        );
      },
    );
  }
}
