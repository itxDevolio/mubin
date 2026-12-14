import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:hive_flutter/adapters.dart';
import 'core/services/quran_audio_service.dart';
import 'core/services/ad_helper.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'core/constant/db_consts.dart';
import 'core/services/notification_service.dart';
import 'core/services/settings_controller.dart';
import 'core/theme/app_theme.dart';
import 'features/splash/presentation/screens/splash_screen.dart';
import 'home/ui/screens/home_screen.dart';
import 'package:workmanager/workmanager.dart';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    // Initialize required services for background task
    tzdata.initializeTimeZones();
    await Hive.initFlutter();
    await Hive.openBox(DbConstants.appBox);

    final notificationService = NotificationService();
    await notificationService.init();
    await notificationService.scheduleAllNotifications();

    return Future.value(true);
  });
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Timezone & Hive basic setup
  tzdata.initializeTimeZones();
  await Hive.initFlutter();

  // Open core box synchronously, open secondary boxes in background
  await Hive.openBox(DbConstants.appBox);
  unawaited(Hive.openBox(DbConstants.hadithBox));
  unawaited(Hive.openBox('adhkar_box'));
  unawaited(Hive.openBox('tasbeeh_box'));

  // Launch the UI as soon as its required local data is ready. Audio and
  // background task plugins must not hold the native splash screen open.
  runApp(const ProviderScope(child: MubinApp()));
  unawaited(_initializeAudioAndBackgroundTasks());
}

Future<void> _initializeAudioAndBackgroundTasks() async {
  try {
    await QuranAudioService.instance.initialize();
  } catch (error, stackTrace) {
    debugPrint('Audio service initialization failed: $error\\n$stackTrace');
  }

  try {
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      'mubin_notification_reschedule',
      'reschedule_notifications',
      frequency: const Duration(hours: 24),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(
        networkType: NetworkType.notRequired,
        requiresBatteryNotLow: false,
        requiresCharging: false,
        requiresDeviceIdle: false,
        requiresStorageNotLow: false,
      ),
    );
  } catch (error, stackTrace) {
    debugPrint('Background task initialization failed: $error\\n$stackTrace');
  }
}

Future<void> _initializeAds() async {
  try {
    await MobileAds.instance.initialize();
    await AdHelper.initialize();
  } catch (error) {
    debugPrint('AdMob initialization failed: $error');
  }
}

Future<void> _initServices() async {
  try {
    // Set local location
    try {
      tz.setLocalLocation(tz.getLocation('Asia/Karachi'));
    } catch (_) {}

    // Initialize Notifications plugin (fast)
    final notificationService = NotificationService();
    await notificationService.init();

    // Schedule notifications and initialize ads after the main UI is visible.
    unawaited(notificationService.scheduleAllNotifications());
  } catch (e) {
    debugPrint("Initialization Error: $e");
  }
}

class MubinApp extends ConsumerStatefulWidget {
  const MubinApp({super.key});

  @override
  ConsumerState<MubinApp> createState() => _MubinAppState();
}

class _MubinAppState extends ConsumerState<MubinApp>
    with WidgetsBindingObserver {
  bool _isInitialized = false;
  bool _wasBackgrounded = false;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initializeAds());
    _initApp();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _wasBackgrounded = true;
      _backgroundedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed && _wasBackgrounded) {
      _wasBackgrounded = false;
      final backgroundedAt = _backgroundedAt;
      _backgroundedAt = null;
      if (backgroundedAt != null &&
          DateTime.now().difference(backgroundedAt) >=
              const Duration(seconds: 30)) {
        unawaited(AdHelper.maybeShowAppOpenAd(context));
      }
    }
  }

  Future<void> _initApp() async {
    // Count launches independently; ads never block the native splash.
    await AdHelper.recordAppLaunch();

    // Perform critical initializations efficiently
    final startTime = DateTime.now();
    
    await _initServices();

    // Ensure smooth splash presentation without excessive delay
    final endTime = DateTime.now();
    final elapsed = endTime.difference(startTime);
    if (elapsed < const Duration(milliseconds: 1000)) {
      await Future.delayed(Duration(milliseconds: 1000 - elapsed.inMilliseconds));
    }

    if (mounted) {
      // If a capped app-open ad is already ready, show it over the Flutter
      // splash screen before revealing the home screen.
      await AdHelper.maybeShowAppOpenAd(context);
      if (!mounted) return;
      setState(() {
        _isInitialized = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider);

    if (!_isInitialized) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppThemeData.lightTheme,
        darkTheme: AppThemeData.darkTheme,
        themeMode: settings.themeMode,
        home: const SplashScreen(),
      );
    }

    return MaterialApp(
      title: 'Mubin',
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: AppThemeData.lightTheme,
      darkTheme: AppThemeData.darkTheme,
      themeMode: settings.themeMode,
      home: const HomeScreen(),
    );
  }
}
