import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

@pragma('vm:entry-point')
void startForegroundCallback() {
  FlutterForegroundTask.setTaskHandler(_KeepAliveTaskHandler());
}

class _KeepAliveTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp) async {}
}

class BackgroundService with TrayListener, WindowListener {
  BackgroundService._internal();
  static final BackgroundService instance = BackgroundService._internal();

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  VoidCallback? onAnswerFromNotification;
  VoidCallback? onDeclineFromNotification;
  VoidCallback? onQuitRequested;

  bool _initialized = false;
  static const int _incomingCallNotifId = 9001;

  Future<void> init() async {
    if (_initialized || kIsWeb) return;
    _initialized = true;

    if (Platform.isAndroid) {
      await _initAndroidNotifications();
      _initAndroidForegroundTask();
    } else if (Platform.isWindows) {
      await _initWindowsTrayAndWindow();
    }
  }

  Future<void> _initAndroidNotifications() async {
    const AndroidInitializationSettings androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');

    const InitializationSettings initSettings =
        InitializationSettings(android: androidSettings);

    await _notifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        if (response.actionId == 'answer_call') {
          onAnswerFromNotification?.call();
        } else if (response.actionId == 'decline_call') {
          onDeclineFromNotification?.call();
        }
      },
    );

    const AndroidNotificationChannel callChannel = AndroidNotificationChannel(
      'hello_incoming_calls',
      'Incoming Calls',
      description: 'High priority incoming SIP call alerts',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    );

    final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
        _notifications.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(callChannel);
  }

  void _initAndroidForegroundTask() {
    FlutterForegroundTask.initCommunicationPort();
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'hello_sip_service',
        channelName: 'Hello Softphone Background Service',
        channelDescription:
            'Keeps your SIP account registered to receive calls in background.',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(15000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  Future<bool> startBackgroundService(String statusText) async {
    if (kIsWeb) return false;
    if (Platform.isAndroid) {
      final bool isRunning = await FlutterForegroundTask.isRunningService;
      if (!isRunning) {
        final result = await FlutterForegroundTask.startService(
          serviceId: 5060,
          notificationTitle: 'Hello Softphone',
          notificationText: statusText,
          callback: startForegroundCallback,
        );
        if (result is ServiceRequestFailure) return false;
      } else {
        await FlutterForegroundTask.updateService(
          notificationTitle: 'Hello Softphone',
          notificationText: statusText,
        );
      }
    } else if (Platform.isWindows) {
      await updateWindowsTrayStatus(statusText);
    }
    return true;
  }

  Future<void> updateStatus(String statusText) async {
    if (kIsWeb) return;
    if (Platform.isAndroid) {
      final bool isRunning = await FlutterForegroundTask.isRunningService;
      if (isRunning) {
        await FlutterForegroundTask.updateService(
          notificationTitle: 'Hello Softphone',
          notificationText: statusText,
        );
      }
    } else if (Platform.isWindows) {
      await updateWindowsTrayStatus(statusText);
    }
  }

  Future<void> stopBackgroundService() async {
    if (kIsWeb) return;
    if (Platform.isAndroid) {
      await FlutterForegroundTask.stopService();
    }
  }

  Future<void> showIncomingCallNotification({
    required String callerName,
    required String callerNumber,
  }) async {
    if (kIsWeb) return;

    if (Platform.isWindows) {
      await windowManager.show();
      await windowManager.focus();
      return;
    }

    if (Platform.isAndroid) {
      final AndroidNotificationDetails androidDetails =
          AndroidNotificationDetails(
        'hello_incoming_calls',
        'Incoming Calls',
        channelDescription: 'High priority incoming SIP call alerts',
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        ongoing: true,
        autoCancel: false,
        actions: const <AndroidNotificationAction>[
          AndroidNotificationAction(
            'answer_call',
            'Answer',
            showsUserInterface: true,
          ),
          AndroidNotificationAction(
            'decline_call',
            'Decline',
            showsUserInterface: true,
            cancelNotification: true,
          ),
        ],
      );

      final String title = callerName.isNotEmpty ? callerName : callerNumber;
      await _notifications.show(
        _incomingCallNotifId,
        'Incoming Call',
        '$title ($callerNumber)',
        NotificationDetails(android: androidDetails),
      );
    }
  }

  Future<void> cancelIncomingCallNotification() async {
    if (kIsWeb) return;
    if (Platform.isAndroid) {
      await _notifications.cancel(_incomingCallNotifId);
    }
  }

  Future<void> _initWindowsTrayAndWindow() async {
    await windowManager.ensureInitialized();
    const WindowOptions windowOptions = WindowOptions(
      size: Size(440, 760),
      minimumSize: Size(380, 660),
      center: true,
      title: 'Hello Softphone',
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);

    trayManager.addListener(this);
    await trayManager.setIcon('assets/app_icon.ico');
    await updateWindowsTrayStatus('Starting...');
  }

  Future<void> updateWindowsTrayStatus(String statusText) async {
    if (!Platform.isWindows) return;
    try {
      await trayManager.setToolTip('Hello Softphone - $statusText');
      final Menu menu = Menu(
        items: <MenuItem>[
          MenuItem(
            key: 'show_window',
            label: 'Open Hello Softphone',
          ),
          MenuItem.separator(),
          MenuItem(
            key: 'status',
            label: statusText,
            disabled: true,
          ),
          MenuItem.separator(),
          MenuItem(
            key: 'quit_app',
            label: 'Exit',
          ),
        ],
      );
      await trayManager.setContextMenu(menu);
    } catch (_) {}
  }

  @override
  void onWindowClose() async {
    if (Platform.isWindows) {
      await windowManager.hide();
    }
  }

  @override
  void onTrayIconMouseDown() async {
    await windowManager.show();
    await windowManager.focus();
  }

  @override
  void onTrayIconRightMouseDown() async {
    await trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) async {
    if (menuItem.key == 'show_window') {
      await windowManager.show();
      await windowManager.focus();
    } else if (menuItem.key == 'quit_app') {
      onQuitRequested?.call();
      await windowManager.setPreventClose(false);
      await trayManager.destroy();
      await windowManager.close();
    }
  }
}
