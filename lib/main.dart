import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:provider/provider.dart';
import 'package:quick_actions/quick_actions.dart';
import 'screens/myday/myday_assistant_screen.dart';
import 'package:flutter/services.dart';

import 'firebase_options.dart';
import 'screens/splash_screen.dart';
import 'screens/customer/sub_invoices_screen.dart';
import 'controllers/user_service_controller.dart';
import 'services/user_service_api.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Do minimal work here
}

Future<void> sendTokenToBackend(String? fcmToken) async {
  if (fcmToken == null || fcmToken.isEmpty) return;

  final prefs = await SharedPreferences.getInstance();
  final authToken = prefs.getString('auth_token');

  if (authToken == null || authToken.isEmpty) return;

  try {
    await http.post(
      Uri.parse('$kApiBase/save-device-token'),
      headers: {
        'Authorization': 'Bearer $authToken',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      },
      body: jsonEncode({'fcm_token': fcmToken}),
    );
  } catch (e) {
    debugPrint('SAVE FCM TOKEN ERROR: $e');
  }
}

final FlutterLocalNotificationsPlugin localNotifications =
    FlutterLocalNotificationsPlugin();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  const android = AndroidInitializationSettings('@mipmap/ic_launcher');

  await localNotifications.initialize(
    const InitializationSettings(android: android),
    onDidReceiveNotificationResponse: (NotificationResponse response) {
      final payload = response.payload;

      if (payload == null || payload.isEmpty) {
        return;
      }

      try {
        final data = jsonDecode(payload) as Map<String, dynamic>;
        handleNotificationDataTap(data);
      } catch (e) {
        debugPrint('LOCAL NOTIFICATION TAP ERROR: $e');
      }
    },
  );

  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

    await FirebaseMessaging.instance.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );

    final token = await FirebaseMessaging.instance.getToken();
    debugPrint("FCM TOKEN: $token");
    await sendTokenToBackend(token);

    FirebaseMessaging.onMessage.listen((RemoteMessage message) async {
      final title = message.notification?.title ?? 'Invoice Available';
      final body = message.notification?.body ?? 'Your invoice is ready';

      const androidDetails = AndroidNotificationDetails(
        'invoice_channel',
        'Invoice Notifications',
        importance: Importance.max,
        priority: Priority.high,
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction('pay_now', 'Pay Now'),
          AndroidNotificationAction('close', 'Close', cancelNotification: true),
        ],
      );

      const details = NotificationDetails(android: androidDetails);

      await localNotifications.show(
        0,
        title,
        body,
        details,
        payload: jsonEncode(message.data),
      );
    });

    // 🔹 Handle notification click when app in background
    FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      handleNotificationTap(message);
    });

    // 🔹 Handle notification click when app is closed
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      handleNotificationTap(initialMessage);
    }

    FirebaseMessaging.instance.onTokenRefresh.listen((t) async {
      debugPrint("FCM TOKEN REFRESH: $t");
      await sendTokenToBackend(t);
    });
  }

  runApp(
    EasyLocalization(
      supportedLocales: const [
        Locale('en'),
        Locale('hi'),
        Locale('te'),
        Locale('ta'),
      ],
      path: 'assets/translations',
      fallbackLocale: const Locale('en'),
      saveLocale: true,
      useOnlyLangCode: true,
      child: const MyApp(),
    ),
  );
}

void handleNotificationTap(RemoteMessage message) {
  handleNotificationDataTap(message.data);
}

void handleNotificationDataTap(Map<String, dynamic> data) {
  final screen = data['screen']?.toString();

  if (screen == 'sub_invoices') {
    MyApp.navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => SubInvoicesScreen(
          reportId: data['report_id']?.toString(),
          startDate: data['start_date']?.toString(),
          endDate: data['end_date']?.toString(),
          subscriptionTypeId: data['subscription_type_id']?.toString(),
        ),
      ),
    );
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final QuickActions _quickActions = const QuickActions();

  @override
  void initState() {
    super.initState();

    // Android-only features:
    // MyDay native MethodChannel + app quick actions.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _setupWidgetChannel();
      _checkPendingAssistantOpen();

      _quickActions.initialize((shortcutType) {
        if (shortcutType == 'myday_assistant') {
          Future.delayed(const Duration(milliseconds: 500), () {
            MyApp.navigatorKey.currentState?.push(
              MaterialPageRoute(
                builder: (_) => const MyDayAssistantScreen(autoStartMic: true),
              ),
            );
          });
        }
      });

      _quickActions.setShortcutItems([
        const ShortcutItem(
          type: 'myday_assistant',
          localizedTitle: 'MyDay Assistant',
          icon: 'ic_launcher',
        ),
      ]);
    }
  }

  Future<String?> _getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('auth_token');
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) => UserServiceController(
            api: UserServiceApi(baseUrl: kApiBase, tokenProvider: _getToken),
          ),
        ),
      ],
      child: MaterialApp(
        navigatorKey: MyApp.navigatorKey,
        debugShowCheckedModeBanner: false,
        title: "Dayli",
        theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.orange),
        localizationsDelegates: context.localizationDelegates,
        supportedLocales: context.supportedLocales,
        locale: context.locale,
        localeResolutionCallback: (deviceLocale, supportedLocales) {
          if (deviceLocale == null) return const Locale('en');
          for (final locale in supportedLocales) {
            if (locale.languageCode == deviceLocale.languageCode) {
              return locale;
            }
          }
          return const Locale('en');
        },
        home: const SplashScreen(),
      ),
    );
  }

  void _setupWidgetChannel() {
    const channel = MethodChannel('dayli/myday_assistant');

    channel.setMethodCallHandler((call) async {
      if (call.method == 'openMyDayAssistant') {
        _openAssistant();
      }
    });
  }

  Future<void> _checkPendingAssistantOpen() async {
    const channel = MethodChannel('dayli/myday_assistant');

    for (final seconds in [1, 3, 5]) {
      Future.delayed(Duration(seconds: seconds), () async {
        try {
          final shouldOpen = await channel.invokeMethod<bool>(
            'consumeOpenMyDayAssistant',
          );

          if (shouldOpen == true) {
            _openAssistant();
          }
        } catch (e) {
          debugPrint('MYDAY pending check error: $e');
        }
      });
    }
  }

  void _openAssistant() {
    MyApp.navigatorKey.currentState?.push(
      MaterialPageRoute(
        builder: (_) => const MyDayAssistantScreen(autoStartMic: true),
      ),
    );
  }
}
