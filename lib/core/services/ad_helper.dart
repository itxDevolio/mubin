import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quran_audio_service.dart';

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
  static Future<void>? _initialization;
  static const Duration _rewardedCooldown = Duration(hours: 24);
  static final ValueNotifier<bool> _canRequestAds = ValueNotifier(false);
  static final ValueNotifier<bool> _privacyOptionsRequired = ValueNotifier(false);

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

  /// Counts launches so app-open ads start only after a few app visits.
  static Future<int> recordAppLaunch() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final launchCount = (prefs.getInt('app_launch_count') ?? 0) + 1;
      await prefs.setInt('app_launch_count', launchCount);
      return launchCount;
    } catch (error) {
      debugPrint('Could not record app launch: $error');
      return 0;
    }
  }

  /// Shows an app-open ad over the loading screen or on a later app resume.
  /// Ads are capped at once per 24 hours and skip if another full-screen ad
  /// was shown in the last four hours.
  static Future<void> maybeShowAppOpenAd(
    BuildContext context,
  ) async {
    if (!_canRequestAds.value || QuranAudioService.instance.isPlaying) {
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      if ((prefs.getInt('app_launch_count') ?? 0) < 3) return;

      final now = DateTime.now().millisecondsSinceEpoch;
      final lastAppOpen = prefs.getInt('app_open_last_shown') ?? 0;
      if (now - lastAppOpen < const Duration(hours: 24).inMilliseconds) return;

      final otherFullscreenTimes = [
        prefs.getInt('app_interstitial_last_shown') ?? 0,
        prefs.getInt('rewarded_download_last_shown') ?? 0,
      ];
      if (otherFullscreenTimes.any(
        (time) => time > 0 &&
            now - time < const Duration(hours: 4).inMilliseconds,
      )) {
        return;
      }

      final ad = _appOpenAd;
      final loadedAt = _appOpenLoadedAt;
      if (ad == null || loadedAt == null) {
        _loadAppOpenAd();
        return;
      }
      if (DateTime.now().difference(loadedAt) >= const Duration(hours: 4)) {
        ad.dispose();
        _appOpenAd = null;
        _appOpenLoadedAt = null;
        _loadAppOpenAd();
        return;
      }
      if (!context.mounted) return;

      _appOpenAd = null;
      _appOpenLoadedAt = null;
      await prefs.setInt('app_open_last_shown', now);

      final dismissed = Completer<void>();
      void finish() {
        if (!dismissed.isCompleted) dismissed.complete();
      }

      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (ad) {
          ad.dispose();
          _loadAppOpenAd();
          finish();
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          debugPrint('App-open ad failed to show: $error');
          ad.dispose();
          _loadAppOpenAd();
          finish();
        },
      );

      try {
        await ad.show();
        await dismissed.future;
      } catch (error) {
        debugPrint('App-open ad show failed: $error');
        ad.dispose();
        _loadAppOpenAd();
        finish();
        await dismissed.future;
      }
    } catch (error) {
      debugPrint('Could not show app-open ad: $error');
    }
  }

  /// Collects required consent, then preloads an interstitial if ads are allowed.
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

    // UMP can use the previous valid choice while this launch's update runs.
    await _refreshConsentState();
  }

  static Future<void> _refreshConsentState() async {
    try {
      final canRequest = await ConsentInformation.instance.canRequestAds();
      if (_canRequestAds.value != canRequest) {
        _canRequestAds.value = canRequest;
      }
      final requirement = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus();
      _privacyOptionsRequired.value =
          requirement == PrivacyOptionsRequirementStatus.required;
      if (canRequest) {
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
    if (_isLoadingInterstitial || _interstitialAd != null) return;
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
          debugPrint('Interstitial failed to preload: $error');
        },
      ),
    );
  }

  static void _loadAppOpenAd() {
    if (!_canRequestAds.value || _isLoadingAppOpen || _appOpenAd != null) return;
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
          debugPrint('App-open ad failed to preload: $error');
        },
      ),
    );
  }

  /// Shows a full-screen ad occasionally at a top-level feature transition.
  /// The destination opens immediately when no ad is ready or when capped.
  static Future<void> maybeShowFeatureInterstitial(
    BuildContext context, {
    required VoidCallback onContinue,
  }) async {
    bool eligible = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final today = now.toIso8601String().split('T').first;
      final savedDate = prefs.getString('app_interstitial_date') ?? '';
      var dailyCount = prefs.getInt('app_interstitial_daily_count') ?? 0;

      if (savedDate != today) {
        dailyCount = 0;
        await prefs.setString('app_interstitial_date', today);
        await prefs.setInt('app_interstitial_daily_count', 0);
      }

      final featureOpens = (prefs.getInt('app_feature_open_count') ?? 0) + 1;
      await prefs.setInt('app_feature_open_count', featureOpens);
      final lastShownMillis = prefs.getInt('app_interstitial_last_shown') ?? 0;
      final cooldownPassed =
          now.millisecondsSinceEpoch - lastShownMillis >=
          const Duration(hours: 4).inMilliseconds;

      eligible = featureOpens % 4 == 0 && dailyCount < 2 && cooldownPassed;
      if (eligible && _interstitialAd != null) {
        await prefs.setInt('app_interstitial_daily_count', dailyCount + 1);
        await prefs.setInt(
          'app_interstitial_last_shown',
          now.millisecondsSinceEpoch,
        );
      } else {
        eligible = false;
      }
    } catch (error) {
      debugPrint('Could not check feature interstitial frequency: $error');
    }

    final ad = _interstitialAd;
    if (!eligible || ad == null || !context.mounted) {
      if (ad == null) _loadInterstitial();
      onContinue();
      return;
    }

    _interstitialAd = null;
    var completed = false;
    void finish() {
      if (completed) return;
      completed = true;
      onContinue();
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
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
      debugPrint('Interstitial show failed: $error');
      ad.dispose();
      _loadInterstitial();
      finish();
    }
  }

  /// Offers a clearly labeled, user-initiated rewarded ad for offline downloads.
  static Future<void> showRewardedDownloadPrompt(
    BuildContext context, {
    required VoidCallback onRewarded,
  }) async {
    if (!_canRequestAds.value) {
      onRewarded();
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final lastShown = prefs.getInt('rewarded_download_last_shown') ?? 0;
      final elapsed = DateTime.now().millisecondsSinceEpoch - lastShown;
      if (lastShown > 0 && elapsed < _rewardedCooldown.inMilliseconds) {
        onRewarded();
        return;
      }
    } catch (error) {
      debugPrint('Could not check rewarded ad frequency: $error');
    }
    if (!context.mounted) return;

    final shouldWatch = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Support Mubin'),
        content: const Text(
          'Watch a short ad to support the app and unlock this offline download.',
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

    if (shouldWatch != true || !context.mounted) return;

    RewardedAd.load(
      adUnitId: rewardedAdUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          var rewardEarned = false;
          ad.fullScreenContentCallback = FullScreenContentCallback(
            onAdDismissedFullScreenContent: (ad) {
              ad.dispose();
              if (rewardEarned) onRewarded();
            },
            onAdFailedToShowFullScreenContent: (ad, error) {
              debugPrint('Rewarded ad failed to show: $error');
              ad.dispose();
              onRewarded();
            },
          );
          unawaited(SharedPreferences.getInstance().then((prefs) async {
            await prefs.setInt(
              'rewarded_download_last_shown',
              DateTime.now().millisecondsSinceEpoch,
            );
          }));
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
