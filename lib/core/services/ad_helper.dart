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

  static InterstitialAd? _interstitialAd;
  static bool _isLoadingInterstitial = false;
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
      if (canRequest) _loadInterstitial();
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

  /// Shows a full-screen ad only occasionally on a guide-to-guide transition.
  /// If no ad is ready, content continues immediately.
  static Future<void> maybeShowGuideAd(
    BuildContext context, {
    required VoidCallback onContinue,
  }) async {
    final ad = _interstitialAd;
    if (ad == null) {
      _loadInterstitial();
      onContinue();
      return;
    }

    bool eligible = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final today = now.toIso8601String().split('T').first;
      final lastDate = prefs.getString('guide_interstitial_date') ?? '';
      var dailyCount = prefs.getInt('guide_interstitial_daily_count') ?? 0;

      if (lastDate != today) {
        dailyCount = 0;
        await prefs.setString('guide_interstitial_date', today);
        await prefs.setInt('guide_interstitial_daily_count', 0);
      }

      final guideOpens = (prefs.getInt('guide_open_count') ?? 0) + 1;
      await prefs.setInt('guide_open_count', guideOpens);
      final lastShownMillis =
          prefs.getInt('guide_interstitial_last_shown') ?? 0;
      final cooldownPassed =
          now.millisecondsSinceEpoch - lastShownMillis >=
          const Duration(hours: 4).inMilliseconds;

      eligible = guideOpens % 4 == 0 && dailyCount < 2 && cooldownPassed;
      if (eligible) {
        await prefs.setInt('guide_interstitial_daily_count', dailyCount + 1);
        await prefs.setInt(
          'guide_interstitial_last_shown',
          now.millisecondsSinceEpoch,
        );
      }
    } catch (error) {
      debugPrint('Could not check guide ad frequency: $error');
    }

    if (!eligible || !context.mounted || !identical(_interstitialAd, ad)) {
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
          unawaited(SharedPreferences.getInstance().then((prefs) {
            return prefs.setInt(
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
