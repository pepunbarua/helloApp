import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'phone.dart';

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

class BackgroundService
    with TrayListener, WindowListener, WidgetsBindingObserver {
  BackgroundService._internal();
  static const _mac = MethodChannel('hello/mac');
  static final BackgroundService instance = BackgroundService._internal();

  final FlutterLocalNotificationsPlugin _notifications =
      FlutterLocalNotificationsPlugin();

  VoidCallback? onAnswerFromNotification;
  VoidCallback? onDeclineFromNotification;
  VoidCallback? onQuitRequested;

  String? _ringingId;
  String _ringingLabel = '';
  bool _notificationPosted = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!Platform.isAndroid || _ringingId == null) return;
    if (state == AppLifecycleState.resumed) {
      _hideBanner();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _postIncoming();
    }
  }

  Future<void> _hideBanner() async {
    if (!_notificationPosted) return;
    _notificationPosted = false;
    await _notificationAction(
        () => _notifications.cancel(_incomingCallNotifId));
  }

  bool _initialized = false;
  static const int _incomingCallNotifId = 9001;

  Future<void> init({bool background = false}) async {
    if (_initialized || kIsWeb) return;
    _initialized = true;

    if (Platform.isAndroid) {
      WidgetsBinding.instance.addObserver(this);
      await _initAndroidNotifications();
      _initAndroidForegroundTask();
    } else if (Platform.isWindows) {
      await _initWindowsTrayAndWindow(background);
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
        if (_ringingId == null || response.payload != _ringingId) return;
        if (response.actionId == 'answer_call') {
          onAnswerFromNotification?.call();
        } else if (response.actionId == 'decline_call') {
          onDeclineFromNotification?.call();
        }
      },
    );

    const AndroidNotificationChannel callChannel = AndroidNotificationChannel(
      'hello_call_alerts_v2',
      'Incoming Calls',
      description: 'High priority incoming SIP call alerts',
      importance: Importance.max,
      playSound: false,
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
        channelName: 'Hello Devswire Background Service',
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
          notificationTitle: 'Hello Devswire',
          notificationText: statusText,
          callback: startForegroundCallback,
        );
        if (result is ServiceRequestFailure) return false;
      } else {
        await FlutterForegroundTask.updateService(
          notificationTitle: 'Hello Devswire',
          notificationText: statusText,
        );
      }
    } else if (Platform.isWindows) {
      await updateWindowsTrayStatus(statusText);
    } else if (Platform.isMacOS) {
      await _notificationAction(
          () => _mac.invokeMethod<void>('status', statusText));
    }
    return true;
  }

  Future<void> updateStatus(String statusText) async {
    if (kIsWeb) return;
    if (Platform.isAndroid) {
      final bool isRunning = await FlutterForegroundTask.isRunningService;
      if (isRunning) {
        await FlutterForegroundTask.updateService(
          notificationTitle: 'Hello Devswire',
          notificationText: statusText,
        );
      }
    } else if (Platform.isWindows) {
      await updateWindowsTrayStatus(statusText);
    } else if (Platform.isMacOS) {
      await _notificationAction(
          () => _mac.invokeMethod<void>('status', statusText));
    }
  }

  Future<void> stopBackgroundService() async {
    if (kIsWeb) return;
    if (Platform.isAndroid) {
      await FlutterForegroundTask.stopService();
    } else if (Platform.isMacOS) {
      _ringingId = null;
      await _notificationAction(() => _mac.invokeMethod<void>('logout'));
    }
  }

  Future<void> showIncomingCallNotification({
    required String callId,
    required String callerName,
    required String callerNumber,
  }) async {
    if (kIsWeb) return;

    if (Platform.isWindows) {
      await windowManager.show();
      await windowManager.focus();
      return;
    }

    if (Platform.isMacOS) {
      _ringingId = callId;
      await _notificationAction(() => _mac.invokeMethod<void>('incoming'));
      return;
    }
    if (!Platform.isAndroid) return;
    _ringingId = callId;
    _ringingLabel = callerName.isEmpty || callerName == callerNumber
        ? callerNumber
        : '$callerName ($callerNumber)';
    await _notificationAction(
        () => phoneChannel.invokeMethod<void>('ringStart'));
    if (_ringingId == callId &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      await _postIncoming();
    }
  }

  Future<void> _postIncoming() async {
    final id = _ringingId;
    if (id == null || _notificationPosted) return;
    _notificationPosted = true;
    final AndroidNotificationDetails androidDetails =
        AndroidNotificationDetails(
      'hello_call_alerts_v2',
      'Incoming Calls',
      channelDescription: 'High priority incoming SIP call alerts',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.call,
      fullScreenIntent: true,
      playSound: false,
      onlyAlertOnce: true,
      timeoutAfter: 120000,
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

    await _notificationAction(() => _notifications.show(
          _incomingCallNotifId,
          'Incoming call',
          _ringingLabel,
          NotificationDetails(android: androidDetails),
          payload: id,
        ));
  }

  // Android notification failures must not interrupt the SIP event queue.
  Future<void> _notificationAction(Future<void> Function() action) async {
    try {
      await action();
    } on PlatformException catch (error) {
      debugPrint('Call notification failed: ${error.code}');
    } on MissingPluginException {
      debugPrint('Call notification channel unavailable');
    }
  }

  Future<void> cancelIncomingCallNotification([String? callId]) async {
    if (kIsWeb || _ringingId == null) return;
    if (callId != null && _ringingId != callId) return;
    _ringingId = null;
    if (Platform.isMacOS) {
      await _notificationAction(() => _mac.invokeMethod<void>('stopRing'));
      return;
    }
    _ringingLabel = '';
    await _notificationAction(
        () => phoneChannel.invokeMethod<void>('ringStop'));
    await _hideBanner();
  }

  Future<void> _initWindowsTrayAndWindow(bool background) async {
    await windowManager.ensureInitialized();
    const WindowOptions windowOptions = WindowOptions(
      size: Size(396, 704),
      minimumSize: Size(324, 576),
      center: true,
      title: 'Hello Devswire',
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      if (background) return;
      await windowManager.show();
      await windowManager.focus();
    });
    await windowManager.setAspectRatio(9 / 16);
    await windowManager.setMaximizable(false);
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);

    trayManager.addListener(this);
    await trayManager.setIcon('assets/app_icon.ico');
    await updateWindowsTrayStatus('Starting...');
  }

  Future<void> updateWindowsTrayStatus(String statusText) async {
    if (!Platform.isWindows) return;
    try {
      await trayManager.setToolTip('Hello Devswire - $statusText');
      final Menu menu = Menu(
        items: <MenuItem>[
          MenuItem(
            key: 'show_window',
            label: 'Open Hello Devswire',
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
