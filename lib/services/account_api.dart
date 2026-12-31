import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AccountError implements Exception {
  const AccountError(this.message);
  final String message;
}

class PhoneExtension {
  final String number, authUser, secret, domain, socket;
  const PhoneExtension(
      this.number, this.authUser, this.secret, this.domain, this.socket);

  factory PhoneExtension.fromLogin(Map<String, dynamic> json) {
    final user = json['user'];
    if (user is! Map) throw const AccountError('Unexpected account response.');
    final ext = user['extension'];
    if (ext is! Map) {
      throw const AccountError('No extension is linked to this account.');
    }
    if (ext['webrtc_enabled'] != true && ext['webrtc_enabled'] != 1) {
      throw const AccountError('WebRTC is disabled for your extension.');
    }
    final number = ext['extension']?.toString() ?? '';
    final name = ext['sip_username'];
    final secret = ext['sip_secret'];
    final domain = ext['sip_domain'];
    final socket = Uri.tryParse(ext['wss_url']?.toString() ?? '');
    if (number.isEmpty ||
        name is! String ||
        name.trim().isEmpty ||
        secret is! String ||
        secret.isEmpty ||
        domain is! String ||
        !RegExp(r'^[a-zA-Z0-9.-]+(:[0-9]+)?$').hasMatch(domain) ||
        socket == null ||
        socket.scheme != 'wss' ||
        socket.host.isEmpty ||
        socket.userInfo.isNotEmpty) {
      throw const AccountError(
          'Your extension has incomplete or invalid SIP settings.');
    }
    return PhoneExtension(number, name.endsWith('_ws') ? name : '${name}_ws',
        secret, domain, socket.toString());
  }
}

class AccountApi {
  static const defaultUrl = String.fromEnvironment(
    'ACCOUNT_URL',
    defaultValue: 'https://hello.devswire.com',
  );
  // Locally signed Mac builds use the login keychain without team entitlements.
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(useDataProtectionKeyChain: false),
  );
  static const _key = 'hello.account.session.v1';
  static const _limit = Duration(seconds: 15);
  final Uri _host;
  final _cookies = <String, Cookie>{};
  bool _authenticated = false;
  late final String accountKey;

  PhoneExtension _accept(Map<String, dynamic> data) {
    _authenticated = true;
    final extension = PhoneExtension.fromLogin(data);
    final id = data['user']['id'];
    if (id is! int) throw const AccountError('Invalid account ID.');
    accountKey = '${_host.origin}/$id';
    return extension;
  }

  AccountApi(String base) : _host = Uri.parse(base.trim()) {
    if (_host.scheme != 'https' ||
        _host.host.isEmpty ||
        _host.userInfo.isNotEmpty) {
      throw const AccountError('Enter a valid HTTPS account website.');
    }
  }

  static Future<AccountApi?> saved() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final api = AccountApi(data['origin'] as String);
    if (defaultUrl.isNotEmpty &&
        Uri.parse(defaultUrl).origin != api._host.origin) {
      await forget();
      return null;
    }
    (data['cookies'] as Map).forEach((key, value) {
      api._cookies[key as String] = Cookie(key, value as String);
    });
    return api;
  }

  static Future<void> forget() => _storage.delete(key: _key);

  Future<void> remember() async {
    if (!_authenticated) return;
    await _storage.write(
        key: _key,
        value: jsonEncode({
          'origin': _host.origin,
          'cookies': _cookies.map((key, cookie) => MapEntry(key, cookie.value)),
        }));
  }

  Future<Map<String, dynamic>> _send(String path,
      [Map<String, Object>? body]) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client
          .openUrl(body == null ? 'GET' : 'POST', _host.resolve(path))
          .timeout(_limit);
      req.followRedirects = false;
      req.headers.set('Accept', 'application/json');
      req.headers.set('Origin', _host.origin);
      req.headers.set('Referer', '${_host.origin}/');
      req.cookies.addAll(_cookies.values);
      if (body != null) {
        final token = _cookies['XSRF-TOKEN'];
        if (token == null) {
          throw const AccountError(
              'Account website did not issue a CSRF cookie.');
        }
        req.headers.set('X-XSRF-TOKEN', Uri.decodeComponent(token.value));
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final response = await req.close().timeout(_limit);
      for (final c in response.cookies) {
        if (c.maxAge == 0 ||
            c.value.isEmpty ||
            c.expires?.isBefore(DateTime.now()) == true) {
          _cookies.remove(c.name);
        } else {
          _cookies[c.name] = c;
        }
      }
      final data = await utf8.decoder.bind(response).join().timeout(_limit);
      switch (response.statusCode) {
        case 204:
          return {};
        case 200:
          final decoded = jsonDecode(data);
          if (decoded is Map<String, dynamic>) return decoded;
          throw const FormatException();
        case 422:
          throw const AccountError('Check your account email and password.');
        case 403:
          throw const AccountError('Your account or organization is inactive.');
        case 401:
        case 419:
          throw const AccountError('Session expired. Please sign in again.');
        case 429:
          throw const AccountError(
              'Too many attempts. Please try again later.');
        default:
          throw AccountError(
              'Account request failed (HTTP ${response.statusCode}).');
      }
    } on FormatException {
      throw const AccountError('Check your PBX account website address.');
    } finally {
      client.close(force: true);
    }
  }

  Future<PhoneExtension> login(String email, String password,
      {required bool remember}) async {
    await _send('/sanctum/csrf-cookie');
    final data = await _send('/api/v1/auth/login', {
      'email': email.trim(),
      'password': password,
      'remember': remember,
    });
    return _accept(data);
  }

  Future<PhoneExtension> me() async {
    final data = await _send('/api/v1/auth/me');
    return _accept(data);
  }

  Future<bool> logout() async {
    try {
      if (_authenticated) await _send('/api/v1/auth/logout', {});
      return true;
    } catch (_) {
      return false;
    } finally {
      _cookies.clear();
      _authenticated = false;
    }
  }
}
