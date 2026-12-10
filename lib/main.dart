import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:hive_flutter/adapters.dart';
import 'package:just_audio_background/just_audio_background.dart';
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

  // Initialize Just Audio Background FIRST before runApp
  try {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.devolio.app.mubin.channel.audio',
      androidNotificationChannelName: 'Quran Audio',
      androidNotificationOngoing: true,
      androidNotificationIcon: 'mipmap/ic_launcher',
    );
  } catch (e, stack) {
    debugPrint("JustAudioBackground init error: $e\n$stack");
  }

  // Initialize Workmanager
  await Workmanager().initialize(callbackDispatcher);

  // Register periodic task to reschedule notifications every 24 hours
  await Workmanager().registerPeriodicTask(
    "mubin_notification_reschedule",
    "reschedule_notifications",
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

  // Initialize Timezone & Hive basic setup
  tzdata.initializeTimeZones();
  await Hive.initFlutter();

  // Open core box synchronously, open secondary boxes in background
  await Hive.openBox(DbConstants.appBox);
  unawaited(Hive.openBox(DbConstants.hadithBox));
  unawaited(Hive.openBox('adhkar_box'));
  unawaited(Hive.openBox('tasbeeh_box'));

  // Start App immediately to avoid white screen
  runApp(const ProviderScope(child: MubinApp()));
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

    // Initialize AdMob and schedule notifications in background to prevent startup lag
    unawaited(MobileAds.instance.initialize());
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

class _MubinAppState extends ConsumerState<MubinApp> {
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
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
