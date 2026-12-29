import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sip_ua/sip_ua.dart';

import '../models/call_record.dart';
import 'background_service.dart';

enum SipConnectionStatus {
  disconnected,
  connecting,
  registered,
  failed,
}

class ActiveCallSession {
  ActiveCallSession({
    required this.id,
    required this.call,
    required this.remoteNumber,
    required this.remoteName,
    required this.isIncoming,
  });

  final String id;
  final Call call;
  final String remoteNumber;
  final String remoteName;
  final bool isIncoming;

  CallStateEnum state = CallStateEnum.CALL_INITIATION;
  bool isMuted = false;
  bool isOnHold = false;
  bool isRecording = false;
  bool isAnswered = false;
  DateTime? connectedAt;
  MediaStream? remoteStream;
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool rendererInitialized = false;

  int get elapsedSeconds {
    if (connectedAt == null) return 0;
    return DateTime.now().difference(connectedAt!).inSeconds;
  }

  Future<void> initRenderer() async {
    if (rendererInitialized) return;
    await remoteRenderer.initialize();
    rendererInitialized = true;
  }

  Future<void> disposeRenderer() async {
    if (rendererInitialized) {
      remoteRenderer.srcObject = null;
      await remoteRenderer.dispose();
      rendererInitialized = false;
    }
  }
}

class SipService extends ChangeNotifier implements SipUaHelperListener {
  static const String _wssUrl = 'wss://pbx-rad.devswire.com/ws';
  static const String _sipDomain = 'pbx-rad.devswire.com';

  static const String _prefUsername = 'sip_username';
  static const String _prefPassword = 'sip_password';
  static const String _prefHistory = 'call_history';
  static const String _prefContacts = 'quick_contacts';

  final SIPUAHelper _helper = SIPUAHelper();

  String _username = '';
  String _password = '';
  bool _isLoggedIn = false;
  bool _isLoggingIn = false;
  SipConnectionStatus _status = SipConnectionStatus.disconnected;
  String? _statusError;

  final List<ActiveCallSession> _calls = <ActiveCallSession>[];
  String? _focusedCallId;
  bool _isSpeakerOn = false;
  bool _isConferenceMode = false;

  List<CallRecord> _history = <CallRecord>[];
  List<QuickContact> _contacts = <QuickContact>[];
  Timer? _durationTicker;

  SipService() {
    _helper.addSipUaHelperListener(this);
    BackgroundService.instance.onAnswerFromNotification = () {
      final ActiveCallSession? incoming = incomingCall;
      if (incoming != null) {
        answerCall(incoming.id);
      }
    };
    BackgroundService.instance.onDeclineFromNotification = () {
      final ActiveCallSession? incoming = incomingCall;
      if (incoming != null) {
        hangupCall(incoming.id);
      }
    };
    BackgroundService.instance.onQuitRequested = () {
      if (_helper.registered) {
        _helper.unregister();
      }
      _helper.stop();
    };
  }

  String get username => _username;
  bool get isLoggedIn => _isLoggedIn;
  bool get isLoggingIn => _isLoggingIn;
  SipConnectionStatus get status => _status;
  String? get statusError => _statusError;
  List<ActiveCallSession> get activeCalls =>
      List<ActiveCallSession>.unmodifiable(_calls);
  bool get hasCalls => _calls.isNotEmpty;
  bool get isSpeakerOn => _isSpeakerOn;
  bool get isConferenceMode => _isConferenceMode;
  List<CallRecord> get history => List<CallRecord>.unmodifiable(_history);
  List<QuickContact> get contacts => List<QuickContact>.unmodifiable(_contacts);

  ActiveCallSession? get focusedCall {
    if (_calls.isEmpty) return null;
    if (_focusedCallId != null) {
      for (final ActiveCallSession c in _calls) {
        if (c.id == _focusedCallId) return c;
      }
    }
    return _calls.first;
  }

  ActiveCallSession? get incomingCall {
    for (final ActiveCallSession c in _calls) {
      if (c.isIncoming &&
          !c.isAnswered &&
          (c.state == CallStateEnum.CALL_INITIATION ||
              c.state == CallStateEnum.PROGRESS)) {
        return c;
      }
    }
    return null;
  }

  Future<void> initialize() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? rawHistory = prefs.getString(_prefHistory);
    if (rawHistory != null) {
      _history = CallRecord.decodeList(rawHistory);
    }
    final String? rawContacts = prefs.getString(_prefContacts);
    if (rawContacts != null) {
      _contacts = QuickContact.decodeList(rawContacts);
    }

    final String savedUser = prefs.getString(_prefUsername) ?? '';
    final String savedPass = prefs.getString(_prefPassword) ?? '';
    if (savedUser.isNotEmpty && savedPass.isNotEmpty) {
      _username = savedUser;
      _password = savedPass;
      _isLoggedIn = true;
      notifyListeners();
      await _startSipRegistration();
    } else {
      notifyListeners();
    }
  }

  Future<bool> login(String username, String password) async {
    final String cleanUser = username.trim();
    final String cleanPass = password.trim();
    if (cleanUser.isEmpty || cleanPass.isEmpty) {
      _statusError = 'Please enter both username and password.';
      notifyListeners();
      return false;
    }

    _isLoggingIn = true;
    _statusError = null;
    _username = cleanUser;
    _password = cleanPass;
    notifyListeners();

    await _requestPermissions();
    await _startSipRegistration();

    final Completer<bool> completer = Completer<bool>();
    late void Function() listener;
    Timer? timeoutTimer;

    listener = () {
      if (_status == SipConnectionStatus.registered) {
        timeoutTimer?.cancel();
        removeListener(listener);
        if (!completer.isCompleted) completer.complete(true);
      } else if (_status == SipConnectionStatus.failed) {
        timeoutTimer?.cancel();
        removeListener(listener);
        if (!completer.isCompleted) completer.complete(false);
      }
    };

    addListener(listener);
    timeoutTimer = Timer(const Duration(seconds: 12), () {
      removeListener(listener);
      if (!completer.isCompleted) {
        _status = SipConnectionStatus.failed;
        _statusError ??= 'Registration timed out. Check your connection.';
        completer.complete(false);
      }
    });

    final bool ok = await completer.future;
    _isLoggingIn = false;
    if (ok) {
      _isLoggedIn = true;
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefUsername, cleanUser);
      await prefs.setString(_prefPassword, cleanPass);
    } else {
      _isLoggedIn = false;
      _helper.stop();
    }
    notifyListeners();
    return ok;
  }

  Future<void> logout() async {
    for (final ActiveCallSession c in List<ActiveCallSession>.from(_calls)) {
      c.call.hangup();
      await c.disposeRenderer();
    }
    _calls.clear();
    _focusedCallId = null;
    _isConferenceMode = false;
    _stopTicker();

    if (_helper.registered) {
      _helper.unregister();
    }
    _helper.stop();

    _isLoggedIn = false;
    _username = '';
    _password = '';
    _status = SipConnectionStatus.disconnected;
    _statusError = null;

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefUsername);
    await prefs.remove(_prefPassword);
    await BackgroundService.instance.stopBackgroundService();
    notifyListeners();
  }

  Future<void> _requestPermissions() async {
    if (kIsWeb) return;
    if (Platform.isAndroid) {
      await Permission.microphone.request();
      await Permission.notification.request();
    }
  }

  Future<void> _startSipRegistration() async {
    await _requestPermissions();
    _status = SipConnectionStatus.connecting;
    _statusError = null;
    notifyListeners();

    final String wsUser =
        _username.endsWith('_ws') ? _username : '${_username}_ws';

    final UaSettings settings = UaSettings()
      ..transportType = TransportType.WS
      ..webSocketUrl = _wssUrl
      ..uri = 'sip:$wsUser@$_sipDomain'
      ..authorizationUser = wsUser
      ..password = _password
      ..displayName = _username
      ..userAgent = 'HelloSoftphone/1.0'
      ..dtmfMode = DtmfMode.RFC2833
      ..register = true
      ..register_expires = 120
      ..connectionRecoveryMinInterval = 2
      ..connectionRecoveryMaxInterval = 15
      ..iceServers = <Map<String, String>>[
        <String, String>{'urls': 'stun:stun.l.google.com:19302'},
      ];

    await _helper.start(settings);
    await BackgroundService.instance
        .startBackgroundService('Connecting as $_username...');
  }

  Future<bool> makeCall(String target) async {
    final String cleanTarget = target.trim();
    if (cleanTarget.isEmpty) return false;
    if (!_helper.connected) {
      _statusError = 'Not connected to PBX.';
      notifyListeners();
      return false;
    }

    // Hold any currently unheld active call before starting a second call
    for (final ActiveCallSession c in _calls) {
      if (!c.isOnHold && c.state == CallStateEnum.CONFIRMED) {
        c.call.hold();
        c.isOnHold = true;
      }
    }
    _isConferenceMode = false;

    final String sipTarget = cleanTarget.contains('@')
        ? cleanTarget
        : 'sip:$cleanTarget@$_sipDomain';

    final bool started = await _helper.call(sipTarget, voiceOnly: true);
    notifyListeners();
    return started;
  }

  Future<void> answerCall(String callId) async {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    await _requestPermissions();

    // Put other active calls on hold
    for (final ActiveCallSession c in _calls) {
      if (c.id != callId && !c.isOnHold && c.state == CallStateEnum.CONFIRMED) {
        c.call.hold();
        c.isOnHold = true;
      }
    }

    session.isAnswered = true;
    session.call.answer(_helper.buildCallOptions(true));
    _focusedCallId = callId;
    await BackgroundService.instance.cancelIncomingCallNotification();
    notifyListeners();
  }

  void hangupCall(String callId) {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    session.call.hangup();
    BackgroundService.instance.cancelIncomingCallNotification();
  }

  void toggleMute(String callId) {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    if (session.isMuted) {
      session.call.unmute(true, false);
      session.isMuted = false;
    } else {
      session.call.mute(true, false);
      session.isMuted = true;
    }
    notifyListeners();
  }

  void toggleHold(String callId) {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    if (session.isOnHold) {
      session.call.unhold();
      session.isOnHold = false;
    } else {
      session.call.hold();
      session.isOnHold = true;
      _isConferenceMode = false;
    }
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    _isSpeakerOn = !_isSpeakerOn;
    if (!kIsWeb && Platform.isAndroid) {
      await Helper.setSpeakerphoneOn(_isSpeakerOn);
    }
    notifyListeners();
  }

  void sendDtmf(String callId, String digit) {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    session.call.sendDTMF(digit);
  }

  void toggleRecord(String callId) {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    session.call.sendDTMF('*');
    session.call.sendDTMF('1');
    session.isRecording = !session.isRecording;
    notifyListeners();
  }

  void blindTransfer(String callId, String targetNumber) {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    final String clean = targetNumber.trim();
    if (clean.isEmpty) return;
    final String targetUri =
        clean.contains('@') ? clean : 'sip:$clean@$_sipDomain';
    session.call.refer(targetUri);
  }

  void attendedTransfer() {
    if (_calls.length < 2) return;
    final ActiveCallSession? primary = focusedCall;
    if (primary == null) return;
    final ActiveCallSession other = _calls.firstWhere(
      (ActiveCallSession c) => c.id != primary.id,
    );
    final String target = primary.remoteNumber.contains('@')
        ? primary.remoteNumber
        : 'sip:${primary.remoteNumber}@$_sipDomain';
    other.call.refer(target);
    primary.call.hangup();
  }

  void swapCalls() {
    if (_calls.length < 2) return;
    final ActiveCallSession? current = focusedCall;
    if (current == null) return;
    final ActiveCallSession next = _calls.firstWhere(
      (ActiveCallSession c) => c.id != current.id,
    );
    if (!current.isOnHold) {
      current.call.hold();
      current.isOnHold = true;
    }
    if (next.isOnHold) {
      next.call.unhold();
      next.isOnHold = false;
    }
    _isConferenceMode = false;
    _focusedCallId = next.id;
    notifyListeners();
  }

  void mergeConference() {
    if (_calls.length < 2) return;
    for (final ActiveCallSession c in _calls) {
      if (c.isOnHold) {
        c.call.unhold();
        c.isOnHold = false;
      }
      if (c.isMuted) {
        c.call.unmute(true, false);
        c.isMuted = false;
      }
    }
    _isConferenceMode = true;
    notifyListeners();
  }

  void focusCall(String callId) {
    _focusedCallId = callId;
    notifyListeners();
  }

  Future<void> addContact(String name, String number) async {
    final String cleanName = name.trim();
    final String cleanNumber = number.trim();
    if (cleanName.isEmpty || cleanNumber.isEmpty) return;

    _contacts.insert(
      0,
      QuickContact(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: cleanName,
        number: cleanNumber,
      ),
    );
    await _saveContacts();
    notifyListeners();
  }

  Future<void> removeContact(String id) async {
    _contacts.removeWhere((QuickContact c) => c.id == id);
    await _saveContacts();
    notifyListeners();
  }

  Future<void> clearHistory() async {
    _history.clear();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefHistory);
    notifyListeners();
  }

  ActiveCallSession? _findSession(String id) {
    for (final ActiveCallSession c in _calls) {
      if (c.id == id) return c;
    }
    return null;
  }

  void _startTicker() {
    _durationTicker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (_calls.isNotEmpty) {
        notifyListeners();
      } else {
        _stopTicker();
      }
    });
  }

  void _stopTicker() {
    _durationTicker?.cancel();
    _durationTicker = null;
  }

  Future<void> _recordCallEnd(ActiveCallSession session) async {
    final CallDirection dir;
    if (session.isIncoming) {
      dir = session.connectedAt == null
          ? CallDirection.missed
          : CallDirection.incoming;
    } else {
      dir = CallDirection.outgoing;
    }

    final CallRecord record = CallRecord(
      id: '${session.id}_${DateTime.now().millisecondsSinceEpoch}',
      number: session.remoteNumber,
      displayName: session.remoteName,
      direction: dir,
      timestamp: DateTime.now(),
      durationSeconds: session.elapsedSeconds,
    );
    _history.insert(0, record);
    if (_history.length > 100) {
      _history = _history.sublist(0, 100);
    }
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefHistory, CallRecord.encodeList(_history));
  }

  Future<void> _saveContacts() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefContacts, QuickContact.encodeList(_contacts));
  }

  @override
  void transportStateChanged(TransportState state) {
    if (state.state == TransportStateEnum.CONNECTING) {
      _status = SipConnectionStatus.connecting;
    } else if (state.state == TransportStateEnum.DISCONNECTED &&
        _status != SipConnectionStatus.failed) {
      _status = SipConnectionStatus.disconnected;
      BackgroundService.instance.updateStatus('Reconnecting...');
    }
    notifyListeners();
  }

  @override
  void registrationStateChanged(RegistrationState state) {
    switch (state.state) {
      case RegistrationStateEnum.REGISTERED:
        _status = SipConnectionStatus.registered;
        _statusError = null;
        BackgroundService.instance
            .updateStatus('Registered as $_username');
        break;
      case RegistrationStateEnum.REGISTRATION_FAILED:
        _status = SipConnectionStatus.failed;
        _statusError = state.cause?.reason_phrase ?? 'Authentication failed';
        BackgroundService.instance.updateStatus('Registration failed');
        break;
      case RegistrationStateEnum.UNREGISTERED:
        _status = SipConnectionStatus.disconnected;
        BackgroundService.instance.updateStatus('Disconnected');
        break;
      case RegistrationStateEnum.NONE:
      case null:
        break;
    }
    notifyListeners();
  }

  @override
  void callStateChanged(Call call, CallState callState) async {
    final String callId = call.id ?? DateTime.now().millisecondsSinceEpoch.toString();
    ActiveCallSession? session = _findSession(callId);

    if (session == null &&
        callState.state != CallStateEnum.ENDED &&
        callState.state != CallStateEnum.FAILED) {
      final bool isIncoming = call.direction == 'INCOMING';
      final String rawRemote = call.remote_identity ?? 'Unknown';
      final String display = (call.remote_display_name ?? '').isNotEmpty
          ? call.remote_display_name!
          : rawRemote;

      session = ActiveCallSession(
        id: callId,
        call: call,
        remoteNumber: rawRemote,
        remoteName: display,
        isIncoming: isIncoming,
      );
      await session.initRenderer();
      _calls.add(session);
      _focusedCallId ??= callId;

      if (isIncoming) {
        await BackgroundService.instance.showIncomingCallNotification(
          callerName: display,
          callerNumber: rawRemote,
        );
      }
    }

    if (session == null) return;
    session.state = callState.state;

    switch (callState.state) {
      case CallStateEnum.STREAM:
        if (callState.originator == 'remote' && callState.stream != null) {
          session.remoteStream = callState.stream;
          session.remoteRenderer.srcObject = callState.stream;
        }
        break;
      case CallStateEnum.CONFIRMED:
        session.connectedAt ??= DateTime.now();
        _startTicker();
        await BackgroundService.instance.cancelIncomingCallNotification();
        break;
      case CallStateEnum.HOLD:
        session.isOnHold = true;
        break;
      case CallStateEnum.UNHOLD:
        session.isOnHold = false;
        break;
      case CallStateEnum.MUTED:
        session.isMuted = true;
        break;
      case CallStateEnum.UNMUTED:
        session.isMuted = false;
        break;
      case CallStateEnum.ENDED:
      case CallStateEnum.FAILED:
        await _recordCallEnd(session);
        await session.disposeRenderer();
        _calls.removeWhere((ActiveCallSession c) => c.id == callId);
        if (_focusedCallId == callId) {
          _focusedCallId = _calls.isNotEmpty ? _calls.first.id : null;
        }
        if (_calls.length < 2) {
          _isConferenceMode = false;
        }
        if (_calls.isEmpty) {
          _isSpeakerOn = false;
          _stopTicker();
          await BackgroundService.instance.cancelIncomingCallNotification();
        }
        break;
      default:
        break;
    }

    notifyListeners();
  }

  @override
  void onNewMessage(SIPMessageRequest msg) {}

  @override
  void onNewNotify(Notify ntf) {}

  @override
  void onNewReinvite(ReInvite event) {}

  @override
  void dispose() {
    _stopTicker();
    _helper.removeSipUaHelperListener(this);
    super.dispose();
  }
}
