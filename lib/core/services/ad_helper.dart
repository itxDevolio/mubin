import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';


class AdHelper {
  static const String _testBannerAndroid =
      'ca-app-pub-3940256099942544/6300978111';
  static const String _testBannerIos =
      'ca-app-pub-3940256099942544/2934735716';
  static const String _testInterstitialAndroid =
      'ca-app-pub-3940256099942544/1033173712';
  static const String _testInterstitialIos =
      'ca-app-pub-3940256099942544/4411468910';
  static const String _testRewardedAndroid =
      'ca-app-pub-3940256099942544/5224354917';
  static const String _testRewardedIos =
      'ca-app-pub-3940256099942544/5125281592';
  static const String _testAppOpenAndroid =
      'ca-app-pub-3940256099942544/9257395921';
  static const String _testAppOpenIos =
      'ca-app-pub-3940256099942544/5575463023';

  static const String _admobInterstitialAndroid =
      'ca-app-pub-5751989678728366/1280518889';
  static const String _admobInterstitialIos =
      'ca-app-pub-5751989678728366/1280518889';
  static const String _admobBannerAndroid =
      'ca-app-pub-5751989678728366/8507363719';
  static const String _admobBannerIos =
      'ca-app-pub-5751989678728366/8507363719';
  static const String _admobRewardedAndroid =
      'ca-app-pub-5751989678728366/3969215228';
  static const String _admobRewardedIos =
      'ca-app-pub-5751989678728366/3969215228';
  static const String _admobAppOpenAndroid =
      'ca-app-pub-5751989678728366/5047289334';
  static const String _admobAppOpenIos =
      'ca-app-pub-5751989678728366/5047289334';

  static InterstitialAd? _interstitialAd;
  static bool _isLoadingInterstitial = false;
  static AppOpenAd? _appOpenAd;
  static DateTime? _appOpenLoadedAt;
  static bool _isLoadingAppOpen = false;
  static bool _isShowingFullScreenAd = false;
  static Future<void>? _initialization;
  static final Map<String, int> _debugActionCounts = {};
  static final ValueNotifier<bool> _canRequestAds = ValueNotifier(false);
  static final ValueNotifier<bool> _privacyOptionsRequired = ValueNotifier(false);
  static const String _fullScreenImpressionCountKey =
      'fullscreen_impressions_since_cooldown';
  static const String _fullScreenCooldownUntilKey =
      'fullscreen_ad_cooldown_until_ms';
  static const Duration _fullScreenCooldown = Duration(minutes: 3);

  static ValueListenable<bool> get canRequestAds => _canRequestAds;
  static ValueListenable<bool> get privacyOptionsRequired =>
      _privacyOptionsRequired;

  static String get interstitialAdUnitId {
    if (kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testInterstitialIos
          : _testInterstitialAndroid;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _admobInterstitialIos
        : _admobInterstitialAndroid;
  }

  static String get bannerAdUnitId {
    if (kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testBannerIos
          : _testBannerAndroid;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _admobBannerIos
        : _admobBannerAndroid;
  }

  static String get rewardedAdUnitId {
    if (kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testRewardedIos
          : _testRewardedAndroid;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _admobRewardedIos
        : _admobRewardedAndroid;
  }

  static String get appOpenAdUnitId {
    if (kDebugMode) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? _testAppOpenIos
          : _testAppOpenAndroid;
    }
    return defaultTargetPlatform == TargetPlatform.iOS
        ? _admobAppOpenIos
        : _admobAppOpenAndroid;
  }

  static Future<int> recordAppLaunch() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final launchCount = (prefs.getInt('app_launch_count') ?? 0) + 1;
      await prefs.setInt('app_launch_count', launchCount);
      if (launchCount >= 3 && _canRequestAds.value) {
        _loadInterstitial();
        _loadAppOpenAd();
      }
      return launchCount;
    } catch (error) {
      debugPrint('Could not record app launch: $error');
      return 0;
    }
  }

  static Future<bool> _fullScreenAdsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getInt('app_launch_count') ?? 0) >= 3;
  }

  static Future<void> maybeShowAppOpenAd(BuildContext context) async {
    if (!_canRequestAds.value ||
        _isShowingFullScreenAd ||
        !context.mounted) {
      return;
    }

    try {
      if (!await _fullScreenAdsEnabled() ||
          await _isFullScreenCooldownActive()) {
        return;
      }
      var ad = _appOpenAd;
      if (ad == null) {
        _loadAppOpenAd();
        final deadline = DateTime.now().add(const Duration(seconds: 2));
        while (_appOpenAd == null &&
            _isLoadingAppOpen &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        ad = _appOpenAd;
      }
      if (ad == null || !context.mounted) return;
      if (_appOpenLoadedAt != null &&
          DateTime.now().difference(_appOpenLoadedAt!) >=
              const Duration(hours: 4)) {
        ad.dispose();
        _appOpenAd = null;
        _appOpenLoadedAt = null;
        _loadAppOpenAd();
        return;
      }

      _appOpenAd = null;
      _appOpenLoadedAt = null;
      _isShowingFullScreenAd = true;
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdImpression: (_) => _recordFullScreenImpression('app_open'),
        onAdDismissedFullScreenContent: (ad) {
          _isShowingFullScreenAd = false;
          ad.dispose();
          _loadAppOpenAd();
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          _isShowingFullScreenAd = false;
          debugPrint('App-open ad failed to show: $error');
          ad.dispose();
          _loadAppOpenAd();
        },
      );
      await ad.show();
    } catch (error) {
      _isShowingFullScreenAd = false;
      debugPrint('Could not show app-open ad: $error');
    }
  }

  static Future<void> initialize() => _initialization ??= _initialize();

  static Future<void> _initialize() async {
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () {
        ConsentForm.loadAndShowConsentFormIfRequired((error) {
          if (error != null) {
            debugPrint('Consent form failed: ${error.message}');
          }
          unawaited(_refreshConsentState());
        });
      },
      (error) {
        debugPrint('Consent info update failed: ${error.message}');
        unawaited(_refreshConsentState());
      },
    );
    await _refreshConsentState();
  }

  static Future<void> _refreshConsentState() async {
    try {
      final canRequest = await ConsentInformation.instance.canRequestAds();
      _canRequestAds.value = canRequest;
      final requirement = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      _privacyOptionsRequired.value =
          requirement == PrivacyOptionsRequirementStatus.required;
      if (canRequest && await _fullScreenAdsEnabled()) {
        _loadInterstitial();
        _loadAppOpenAd();
      }
    } catch (error) {
      debugPrint('Could not refresh ad consent state: $error');
      _canRequestAds.value = false;
    }
  }

  static void showPrivacyOptions() {
    ConsentForm.showPrivacyOptionsForm((error) {
      if (error != null) {
        debugPrint('Privacy options form failed: ${error.message}');
      }
      unawaited(_refreshConsentState());
    });
  }

  static void _loadInterstitial() {
    if (!_canRequestAds.value ||
        _isLoadingInterstitial ||
        _interstitialAd != null) {
      return;
    }
    _isLoadingInterstitial = true;
    InterstitialAd.load(
      adUnitId: interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          _isLoadingInterstitial = false;
          _interstitialAd = ad;
        },
        onAdFailedToLoad: (error) {
          _isLoadingInterstitial = false;
          debugPrint('Interstitial failed to load: $error');
        },
      ),
    );
  }

  static void _loadAppOpenAd() {
    if (!_canRequestAds.value || _isLoadingAppOpen || _appOpenAd != null) {
      return;
    }
    _isLoadingAppOpen = true;
    AppOpenAd.load(
      adUnitId: appOpenAdUnitId,
      request: const AdRequest(),
      adLoadCallback: AppOpenAdLoadCallback(
        onAdLoaded: (ad) {
          _isLoadingAppOpen = false;
          _appOpenAd = ad;
          _appOpenLoadedAt = DateTime.now();
        },
        onAdFailedToLoad: (error) {
          _isLoadingAppOpen = false;
          debugPrint('App-open ad failed to load: $error');
        },
      ),
    );
  }

  static void recordBannerImpression() =>
      unawaited(_recordImpression('banner'));

  static Future<void> _recordImpression(String placement) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final date = DateTime.now().toIso8601String().split('T').first;
      final dateKey = 'ad_impression_date_$placement';
      final countKey = 'ad_impression_count_$placement';
      if (prefs.getString(dateKey) != date) {
        await prefs.setString(dateKey, date);
        await prefs.setInt(countKey, 0);
      }
      await prefs.setInt(countKey, (prefs.getInt(countKey) ?? 0) + 1);
      await prefs.setInt(
        'ad_impression_last_$placement',
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (error) {
      debugPrint('Could not record $placement impression: $error');
    }
  }

  static Future<bool> _isFullScreenCooldownActive() async {
    final prefs = await SharedPreferences.getInstance();
    final cooldownUntil = prefs.getInt(_fullScreenCooldownUntilKey) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (cooldownUntil > now) return true;
    if (cooldownUntil != 0) {
      await prefs.remove(_fullScreenCooldownUntilKey);
      await prefs.setInt(_fullScreenImpressionCountKey, 0);
    }
    return false;
  }

  static Future<void> _recordFullScreenImpression(String placement) async {
    await _recordImpression(placement);
    try {
      final prefs = await SharedPreferences.getInstance();
      if (await _isFullScreenCooldownActive()) return;
      final count = (prefs.getInt(_fullScreenImpressionCountKey) ?? 0) + 1;
      if (count >= 3) {
        await prefs.setInt(_fullScreenImpressionCountKey, 0);
        await prefs.setInt(
          _fullScreenCooldownUntilKey,
          DateTime.now().add(_fullScreenCooldown).millisecondsSinceEpoch,
        );
      } else {
        await prefs.setInt(_fullScreenImpressionCountKey, count);
      }
    } catch (error) {
      debugPrint('Could not record full-screen impression: $error');
    }
  }

  static Future<int> _todayImpressions(String placement) async {
    final prefs = await SharedPreferences.getInstance();
    final date = DateTime.now().toIso8601String().split('T').first;
    if (prefs.getString('ad_impression_date_$placement') != date) return 0;
    return prefs.getInt('ad_impression_count_$placement') ?? 0;
  }

  /// Counts user actions for cadence. Impression totals are recorded only by
  /// Google Mobile Ads' onAdImpression callback.
  static Future<void> maybeShowActionInterstitial(
    BuildContext context, {
    required String actionKey,
    required int every,
    required VoidCallback onContinue,
    Duration minimumInterval = Duration.zero,
    int? maxImpressionsPerDay,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final actionCountKey = 'ad_action_$actionKey';
    final count = kDebugMode
        ? (_debugActionCounts[actionKey] = (_debugActionCounts[actionKey] ?? 0) + 1)
        : (prefs.getInt(actionCountKey) ?? 0) + 1;
    if (!kDebugMode) await prefs.setInt(actionCountKey, count);
    if (every <= 0 || count % every != 0) {
      onContinue();
      return;
    }

    if (!_canRequestAds.value ||
        _isShowingFullScreenAd ||
        await _isFullScreenCooldownActive() ||
        !await _fullScreenAdsEnabled() ||
        !context.mounted) {
      onContinue();
      return;
    }
    final placement = 'interstitial_$actionKey';
    if (maxImpressionsPerDay != null &&
        await _todayImpressions(placement) >= maxImpressionsPerDay) {
      onContinue();
      return;
    }
    final lastImpression = prefs.getInt('ad_impression_last_$placement') ?? 0;
    if (minimumInterval > Duration.zero &&
        DateTime.now().millisecondsSinceEpoch - lastImpression <
            minimumInterval.inMilliseconds) {
      onContinue();
      return;
    }

    if (_interstitialAd == null) {
      _loadInterstitial();
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (_interstitialAd == null &&
          _isLoadingInterstitial &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    final ad = _interstitialAd;
    if (ad == null || !context.mounted) {
      onContinue();
      return;
    }

    _interstitialAd = null;
    var continued = false;
    void finish() {
      if (continued) return;
      continued = true;
      _isShowingFullScreenAd = false;
      onContinue();
    }

    _isShowingFullScreenAd = true;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdImpression: (_) => _recordFullScreenImpression(placement),
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _loadInterstitial();
        finish();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        debugPrint('Interstitial failed to show: $error');
        ad.dispose();
        _loadInterstitial();
        finish();
      },
    );
    try {
      await ad.show();
    } catch (error) {
      _isShowingFullScreenAd = false;
      debugPrint('Interstitial show failed: $error');
      ad.dispose();
      _loadInterstitial();
      finish();
    }
  }

  /// Shows a rewarded download ad when the user reaches each tenth download.
  static Future<void> maybeShowRewardedDownloadAd(
    BuildContext context, {
    required VoidCallback onContinue,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final attempt = (prefs.getInt('rewarded_download_attempts') ?? 0) + 1;
    await prefs.setInt('rewarded_download_attempts', attempt);
    if (attempt < 10 ||
        !_canRequestAds.value ||
        !await _fullScreenAdsEnabled() ||
        !context.mounted) {
      onContinue();
      return;
    }
    await showRewardedDownloadPrompt(context, onRewarded: onContinue);
  }

  static Future<void> _consumeRewardedDownloadMilestone() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final attempts = prefs.getInt('rewarded_download_attempts') ?? 0;
      await prefs.setInt('rewarded_download_attempts', (attempts - 10).clamp(0, attempts));
    } catch (error) {
      debugPrint('Could not update rewarded download count: $error');
    }
  }

  static Future<void> showRewardedDownloadPrompt(
    BuildContext context, {
    required VoidCallback onRewarded,
  }) async {
    if (!_canRequestAds.value ||
        _isShowingFullScreenAd ||
        await _isFullScreenCooldownActive() ||
        !await _fullScreenAdsEnabled()) {
      onRewarded();
      return;
    }
    if (!context.mounted) return;

    final shouldWatch = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Support Mubin'),
        content: const Text(
          'Watch a short ad to support the app and continue this download.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Watch ad'),
          ),
        ],
      ),
    );
    if (shouldWatch != true ||
        !context.mounted ||
        await _isFullScreenCooldownActive()) {
      onRewarded();
      return;
    }

    RewardedAd.load(
      adUnitId: rewardedAdUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          var rewardEarned = false;
          _isShowingFullScreenAd = true;
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdImpression: (_) {
              unawaited(_recordFullScreenImpression('rewarded_download'));
              unawaited(_consumeRewardedDownloadMilestone());
            },
            onAdDismissedFullScreenContent: (ad) {
              _isShowingFullScreenAd = false;
              ad.dispose();
              if (rewardEarned) onRewarded();
            },
            onAdFailedToShowFullScreenContent: (ad, error) {
              _isShowingFullScreenAd = false;
              debugPrint('Rewarded ad failed to show: $error');
              ad.dispose();
              onRewarded();
            },
          );
          ad.show(
            onUserEarnedReward: (adWithoutView, reward) {
              rewardEarned = true;
            },
          );
        },
        onAdFailedToLoad: (error) {
          debugPrint('Rewarded ad failed to load: $error');
          onRewarded();
        },
      ),
    );
  }
}
