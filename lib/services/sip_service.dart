import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sip_ua/sip_ua.dart';

import '../models/call_record.dart';
import 'account_api.dart';
import 'call_audio.dart';
import 'background_service.dart';
import 'phone.dart';
import 'network_recovery.dart';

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
  final keys = KeyFeedback();
  PhoneBook _phoneBook = PhoneBook([]);
  PhoneBook get phoneBook => _phoneBook;
  Future<bool>? _loadingBook;
  bool _bookLoaded = false;
  bool get bookLoaded => _bookLoaded;

  Future<bool> refreshBook() {
    return _loadingBook ??= _readBook().whenComplete(() => _loadingBook = null);
  }

  Future<bool> _readBook() async {
    final account = _account;
    if (!Platform.isAndroid || account == null) return false;
    final allowed = await Permission.contacts.isGranted;
    final book = allowed
        ? await compute(indexPhones,
            await phoneChannel.invokeListMethod<dynamic>('contacts') ?? [])
        : PhoneBook([]);
    if (account != _account) return false;
    _phoneBook = book;
    _bookLoaded = allowed;
    notifyListeners();
    return allowed;
  }

  Future<void> _preloadBook() async {
    try {
      await refreshBook();
    } catch (_) {
      // A failed contacts query must never prevent SIP registration.
    }
  }

  PhoneExtension? _extension;
  String? callError;
  bool backgroundActive = false;
  bool _retrying = false;
  Timer? _retry;
  Timer? _restoreRetry;
  late final _network = NetworkRecovery(
    () => _isLoggingIn || _retrying || hasCalls,
    () => reconnect(fresh: true),
  );

  Future<void> _watchNetwork(bool enable) async {
    if (!enable) _network.cancel();
    if (kIsWeb || !Platform.isAndroid) return;
    phoneChannel.setMethodCallHandler(enable
        ? (call) async {
            if (call.method == 'networkChanged' && _extension != null) {
              _network.changed(call.arguments == true);
            }
          }
        : null);
    try {
      await phoneChannel.invokeMethod<void>('watchNetwork', enable);
    } catch (_) {
      debugPrint('Network callback unavailable; using SIP recovery timer.');
    }
  }

  String _sipDomain = '';
  AccountApi? _account;
  String get _prefHistory => 'call_history.${_account!.accountKey}';
  String get _prefContacts => 'quick_contacts.${_account!.accountKey}';

  SIPUAHelper _helper = SIPUAHelper();

  String _username = '';
  bool _isInitializing = true;
  bool get isInitializing => _isInitializing;
  bool _isLoggedIn = false;
  bool _isLoggingIn = false;
  SipConnectionStatus _status = SipConnectionStatus.disconnected;
  String? _statusError;

  final List<ActiveCallSession> _calls = <ActiveCallSession>[];
  String? _focusedCallId;
  final _audio = CallAudio((speaker) async {
    if (!kIsWeb && Platform.isAndroid) {
      // WebRTC prefers a connected headset, then the earpiece when false.
      await Helper.setSpeakerphoneOn(speaker);
    }
  });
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
      _retry?.cancel();
      _extension = null;
      unawaited(_watchNetwork(false));
      if (_helper.registered) {
        _helper.unregister(false);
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
  bool get isSpeakerOn => _audio.speaker;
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
    try {
      final prefs = await SharedPreferences.getInstance();
      keys.load(prefs);
      await prefs.remove('sip_username');
      await prefs.remove('sip_password');
      if (AccountApi.defaultUrl.isNotEmpty) {
        await _authenticate(null, null, null, remember: true);
      }
    } catch (_) {
      _statusError = 'Could not restore your session. Please sign in again.';
    } finally {
      _isInitializing = false;
      notifyListeners();
    }
  }

  Future<bool> login(String email, String password) async {
    if (AccountApi.defaultUrl.isEmpty) {
      _statusError = 'Sign-in is not configured for this build.';
      notifyListeners();
      return false;
    }
    return _authenticate(email, password, AccountApi.defaultUrl,
        remember: true);
  }

  Future<bool> _authenticate(String? email, String? password, String? server,
      {required bool remember}) async {
    if (_isLoggingIn || _isLoggedIn) return false;
    _restoreRetry?.cancel();
    _isLoggingIn = true;
    _statusError = null;
    notifyListeners();
    AccountApi? api;
    try {
      if (server == null) {
        api = await AccountApi.saved();
        if (api == null) return false;
      } else {
        try {
          await AccountApi.forget();
        } on PlatformException {
          if (!Platform.isMacOS) rethrow;
          debugPrint('Mac Keychain unavailable before sign-in.');
        }
        api = AccountApi(server);
      }
      final extension = server == null
          ? await api.me()
          : await api.login(email!, password!, remember: remember);
      final prefs = await SharedPreferences.getInstance();
      _account = api;
      _history = CallRecord.decodeList(prefs.getString(_prefHistory) ?? '[]');
      _contacts =
          QuickContact.decodeList(prefs.getString(_prefContacts) ?? '[]');
      if (remember) {
        try {
          await api.remember();
        } on PlatformException {
          if (!Platform.isMacOS) rethrow;
          // Keep this session in memory if Keychain access was denied.
          debugPrint('Mac Keychain did not save the session.');
        }
      }
      _extension = extension;
      _username = extension.number;
      _sipDomain = extension.domain;
      _isLoggedIn = true;
      _status = SipConnectionStatus.connecting;
      await _requestPermissions();
      unawaited(_preloadBook());
      await _watchNetwork(true);
      await _startSipRegistration(extension);
    } on AccountError catch (error) {
      _statusError = error.message;
      if (server == null) await AccountApi.forget();
    } on PlatformException catch (error) {
      debugPrint('Account platform error: ${error.code}');
      _statusError = 'Could not access local account settings.';
    } catch (error) {
      // Network access can lag behind desktop sign-in. Retry only saved
      // sessions after a transport failure, never an explicit login rejection.
      if (server == null &&
          !_isLoggedIn &&
          (Platform.isWindows || Platform.isMacOS) &&
          (error is SocketException ||
              error is TimeoutException ||
              error is HttpException)) {
        _restoreRetry = Timer(const Duration(seconds: 20), () {
          if (!_isLoggedIn && !_isLoggingIn) {
            unawaited(_authenticate(null, null, null, remember: true));
          }
        });
      }
      debugPrint('Account connection error: ${error.runtimeType}');
      _statusError = _isLoggedIn
          ? 'Could not connect your extension.'
          : 'Could not complete account login. Check the server and network.';
    } finally {
      if (!_isLoggedIn) {
        _account = null;
        await api?.logout();
      } else if (_statusError != null) {
        _status = SipConnectionStatus.failed;
      }
      _isLoggingIn = false;
      _network.flush();
      notifyListeners();
    }
    return _isLoggedIn;
  }

  Future<void> logout() async {
    if (_isLoggingIn || !_isLoggedIn) return;
    _retry?.cancel();
    _extension = null;
    await _watchNetwork(false);
    for (final ActiveCallSession c in List<ActiveCallSession>.from(_calls)) {
      c.call.hangup();
      await c.disposeRenderer();
    }
    await BackgroundService.instance.cancelIncomingCallNotification();
    if (_calls.isNotEmpty) await _audio.reset();
    _calls.clear();
    _focusedCallId = null;
    _isConferenceMode = false;
    _stopTicker();

    if (_helper.registered) {
      _helper.unregister(false);
    }
    callError = null;
    backgroundActive = false;
    _helper.stop();
    if (Platform.isAndroid) {
      await phoneChannel.invokeMethod<void>('retain', false);
    }

    final api = _account;
    _history = [];
    _contacts = [];
    _phoneBook = PhoneBook([]);
    _bookLoaded = false;
    _account = null;
    _isLoggedIn = false;
    _username = '';
    _sipDomain = '';
    _status = SipConnectionStatus.disconnected;
    _statusError = null;

    _isLoggingIn = true;
    notifyListeners();
    try {
      await AccountApi.forget();
      if (await api?.logout() == false) {
        _statusError =
            'Signed out locally. Server logout could not be confirmed.';
      }
    } catch (_) {
      await api?.logout();
      _statusError = 'Could not remove the saved session. Clear app storage.';
    } finally {
      _isLoggingIn = false;
    }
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

  Future<void> _startSipRegistration(PhoneExtension extension) async {
    final wsUser = extension.authUser;
    final UaSettings settings = UaSettings()
      ..transportType = TransportType.WS
      ..webSocketUrl = extension.socket
      ..uri = 'sip:$wsUser@$_sipDomain'
      ..authorizationUser = wsUser
      ..password = extension.secret
      ..displayName = _username
      ..userAgent = 'HelloSoftphone/1.1'
      ..dtmfMode = DtmfMode.RFC2833
      ..register = true
      ..register_expires = 120
      ..iceGatheringTimeout = 2500
      ..connectionRecoveryMinInterval = 2
      ..connectionRecoveryMaxInterval = 15
      ..iceServers = <Map<String, String>>[
        <String, String>{'urls': 'stun:stun.l.google.com:19302'},
      ];

    _scheduleRetry();
    await _helper.start(settings);
    if (_extension != extension || backgroundActive) return;
    // Android requires microphone access before starting the call service.
    if (!kIsWeb &&
        Platform.isAndroid &&
        !await Permission.microphone.isGranted) {
      return;
    }
    backgroundActive = await BackgroundService.instance
        .startBackgroundService('Extension $_username');
    if (Platform.isAndroid) {
      await phoneChannel.invokeMethod<void>('retain', backgroundActive);
    }
    notifyListeners();
  }

  void _scheduleRetry() {
    if (!_isLoggedIn || _extension == null || (_retry?.isActive ?? false)) {
      return;
    }
    _retry = Timer(const Duration(seconds: 20), () {
      if (!_isLoggedIn || _extension == null) return;
      if (_helper.connected &&
          _helper.registered &&
          _status == SipConnectionStatus.registered) return;
      if (hasCalls || _retrying || _isLoggingIn) {
        _scheduleRetry();
      } else {
        unawaited(reconnect(fresh: true));
      }
    });
  }

  Future<void> reconnect({bool fresh = false}) async {
    final extension = _extension;
    if (extension == null || _retrying || hasCalls || !_isLoggedIn) return;
    _retrying = true;
    _status = SipConnectionStatus.connecting;
    _statusError = null;
    callError = null;
    notifyListeners();
    try {
      if (!fresh && _helper.connected && backgroundActive) {
        _scheduleRetry();
        _helper.register();
      } else {
        // A stale socket may still report registered after the default route
        // changed. Isolate late disconnect events from the previous agent.
        _retry?.cancel();
        _helper.removeSipUaHelperListener(this);
        _helper.stop();
        _helper = SIPUAHelper()..addSipUaHelperListener(this);
        await _startSipRegistration(extension);
      }
    } catch (_) {
      _status = SipConnectionStatus.failed;
      _statusError = 'Unable to reconnect to your extension.';
      _scheduleRetry();
    } finally {
      _retrying = false;
      _network.flush();
      notifyListeners();
    }
  }

  bool _reject(String message) {
    callError = message;
    notifyListeners();
    return false;
  }

  Future<bool> makeCall(String target) async {
    callError = null;
    final cleanTarget = dialNumber(target);
    if (cleanTarget.isEmpty) return _reject('Check the number or extension.');
    if (!_helper.connected || !_helper.registered) {
      return _reject(
          'Extension not registered. Tap the connection status to retry.');
    }
    if (Platform.isAndroid &&
        !await Permission.microphone.request().isGranted) {
      return _reject('Allow microphone access to make calls.');
    }

    // Hold any currently unheld active call before starting a second call
    for (final ActiveCallSession c in _calls) {
      if (!c.isOnHold && c.state == CallStateEnum.CONFIRMED) {
        c.call.hold();
        c.isOnHold = true;
      }
    }
    _isConferenceMode = false;

    try {
      final uri = 'sip:${cleanTarget.replaceAll('#', '%23')}@$_sipDomain';
      if (_calls.isEmpty) await _audio.reset();
      if (await _helper.call(uri, voiceOnly: true)) return true;
    } catch (_) {
      return _reject(
          'Could not start this call. Check microphone access and registration.');
    }
    return _reject('The connection dropped. Reconnect and try again.');
  }

  Future<void> answerCall(String callId) async {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    await BackgroundService.instance.cancelIncomingCallNotification(callId);
    await _requestPermissions();
    await _audio.restore();
    if (_findSession(callId) != session || session.isAnswered) return;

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
    notifyListeners();
  }

  void hangupCall(String callId) {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    debugPrint('Hello SIP: local hangup requested');
    BackgroundService.instance.cancelIncomingCallNotification(callId);
    session.call.hangup();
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
    if (_calls.isEmpty) return;
    await _audio.toggle();
    notifyListeners();
  }

  void sendDtmf(String callId, String digit) {
    final ActiveCallSession? session = _findSession(callId);
    if (session == null) return;
    keys.press(digit);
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
    if (_account == null) return;
    await prefs.setString(_prefHistory, CallRecord.encodeList(_history));
  }

  Future<void> _saveContacts() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    if (_account == null) return;
    await prefs.setString(_prefContacts, QuickContact.encodeList(_contacts));
  }

  @override
  void transportStateChanged(TransportState state) {
    if (!_isLoggedIn || _extension == null) return;
    if (state.state == TransportStateEnum.CONNECTING) {
      _status = SipConnectionStatus.connecting;
    } else if (state.state == TransportStateEnum.DISCONNECTED &&
        _status != SipConnectionStatus.failed) {
      _status = SipConnectionStatus.disconnected;
      _scheduleRetry();
      BackgroundService.instance.updateStatus('Reconnecting...');
    }
    notifyListeners();
  }

  @override
  void registrationStateChanged(RegistrationState state) {
    if (!_isLoggedIn || _extension == null) return;
    debugPrint(
        'Hello SIP registration: ${state.state?.name} ${state.cause?.status_code ?? ""}');
    switch (state.state) {
      case RegistrationStateEnum.REGISTERED:
        _retry?.cancel();
        callError = null;
        _status = SipConnectionStatus.registered;
        _statusError = null;
        BackgroundService.instance.updateStatus('Registered as $_username');
        break;
      case RegistrationStateEnum.REGISTRATION_FAILED:
        _status = SipConnectionStatus.failed;
        final code = state.cause?.status_code;
        final reason = state.cause?.reason_phrase ??
            state.cause?.cause ??
            'Registration failed';
        _statusError = code == null ? reason : 'SIP $code · $reason';
        if (code != 401 && code != 403) {
          _scheduleRetry();
        } else {
          _retry?.cancel();
        }
        BackgroundService.instance.updateStatus('Registration failed');
        break;
      case RegistrationStateEnum.UNREGISTERED:
        _status = SipConnectionStatus.disconnected;
        _scheduleRetry();
        BackgroundService.instance.updateStatus('Disconnected');
        break;
      case RegistrationStateEnum.NONE:
      case null:
        break;
    }
    notifyListeners();
  }

  // SIP callbacks can race while a native renderer is being initialized.
  Future<void> _events = Future.value();
  @override
  void callStateChanged(Call call, CallState callState) {
    // Keep release diagnostics free of numbers, SDP, and authorization headers.
    debugPrint(
        'Hello SIP event: ${call.direction?.name} ${callState.state.name} ${callState.cause?.status_code ?? ""}');
    final owner = _account;
    _events = _events.then((_) async {
      if (owner != null && owner == _account) {
        await _processCall(call, callState);
      }
    }).catchError((Object error) {
      callError ??=
          'Call ${callState.state.name.toLowerCase()} failed (${error.runtimeType}).';
      notifyListeners();
    });
  }

  Future<void> _processCall(Call call, CallState callState) async {
    final String callId =
        call.id ?? DateTime.now().millisecondsSinceEpoch.toString();
    ActiveCallSession? session = _findSession(callId);

    if (session == null &&
        callState.state != CallStateEnum.ENDED &&
        callState.state != CallStateEnum.FAILED) {
      final bool isIncoming = call.direction == Direction.incoming;
      final String rawRemote = remoteNumber(call.remote_identity ?? 'Unknown');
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
      _calls.add(session);
      _focusedCallId = callId;
      callError = null;
      notifyListeners();

      if (isIncoming) {
        await BackgroundService.instance.showIncomingCallNotification(
          callId: callId,
          callerName: phoneBook.label(rawRemote, display),
          callerNumber: rawRemote,
        );
      }
    }

    if (callState.state == CallStateEnum.FAILED) {
      final cause = callState.cause;
      final code = cause?.status_code;
      final reason = cause?.reason_phrase ?? cause?.cause ?? 'Call failed';
      callError = code == null ? reason : 'SIP $code · $reason';
      notifyListeners();
    }
    if (session == null) return;
    if (callState.state != CallStateEnum.STREAM) {
      session.state = callState.state;
    }

    switch (callState.state) {
      case CallStateEnum.STREAM:
        // AudioSwitch can reselect its default as WebRTC attaches media.
        await _audio.restore();
        if (callState.originator == Originator.remote &&
            callState.stream != null) {
          await session.initRenderer();
          session.remoteStream = callState.stream;
          session.remoteRenderer.srcObject = callState.stream;
        }
        break;
      case CallStateEnum.CONFIRMED:
        session.connectedAt ??= DateTime.now();
        _startTicker();
        await BackgroundService.instance.cancelIncomingCallNotification(callId);
        await _audio.restore();
        break;
      case CallStateEnum.HOLD:
        session.isOnHold = true;
        break;
      case CallStateEnum.UNHOLD:
        session.isOnHold = false;
        await _audio.restore();
        break;
      case CallStateEnum.MUTED:
        session.isMuted = true;
        break;
      case CallStateEnum.UNMUTED:
        session.isMuted = false;
        break;
      case CallStateEnum.ENDED:
      case CallStateEnum.FAILED:
        await BackgroundService.instance.cancelIncomingCallNotification(callId);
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
          await _audio.reset();
          _stopTicker();
          _network.flush();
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
    _restoreRetry?.cancel();
    BackgroundService.instance.cancelIncomingCallNotification();
    _retry?.cancel();
    _extension = null;
    unawaited(_watchNetwork(false));
    _stopTicker();
    _helper.removeSipUaHelperListener(this);
    super.dispose();
  }
}
