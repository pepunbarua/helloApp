import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hello_app/services/account_api.dart';

// Route test requests to a local server without changing production TLS settings.
class _Loopback implements HttpClient {
  final HttpClient client;
  final int port;
  _Loopback(this.client, this.port);

  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    expect(url.origin, Uri.parse(AccountApi.defaultUrl).origin);
    return client.openUrl(method, Uri.http('127.0.0.1:$port', url.path));
  }

  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Sanctum login, rotated cookies, restore, extension change and logout',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final paths = <String>[];
    server.listen((req) async {
      final path = req.uri.path;
      paths.add(path);
      final res = req.response;
      expect(
          req.headers.value('Origin'), Uri.parse(AccountApi.defaultUrl).origin);
      if (path == '/sanctum/csrf-cookie') {
        res.cookies.add(Cookie('XSRF-TOKEN', 'test%3D'));
        res.cookies.add(Cookie('session', 'first'));
        res.statusCode = 204;
      } else {
        final login = path.endsWith('/login');
        expect(req.cookies.firstWhere((c) => c.name == 'session').value,
            login ? 'first' : 'second');
        if (req.method == 'POST') {
          expect(
              req.headers.value('X-XSRF-TOKEN'), login ? 'test=' : 'rotated');
          final body = jsonDecode(await utf8.decoder.bind(req).join());
          if (login) {
            expect(body, {
              'email': 'user@example.org',
              'password': ' pass ',
              'remember': true
            });
            res.cookies.add(Cookie('session', 'second'));
            res.cookies.add(Cookie('XSRF-TOKEN', 'rotated'));
          }
        }
        res.write(jsonEncode({
          'user': {
            'id': 7,
            'extension': {
              'extension': login ? '101' : '102',
              'sip_username': 'tenant_101',
              'sip_secret': 'sip-only',
              'webrtc_enabled': true,
              'sip_domain': 'example.org',
              'wss_url': 'wss://example.org/ws'
            }
          }
        }));
      }
      await res.close();
    });
    final create = HttpClient.new;
    final clients = List.generate(4, (_) => create());
    await HttpOverrides.runZoned(() async {
      final api = AccountApi('${AccountApi.defaultUrl}/login');
      final ext = await api.login('user@example.org', ' pass ', remember: true);
      expect(ext.authUser, 'tenant_101_ws');
      await api.remember();
      final stored =
          (await const FlutterSecureStorage().readAll()).values.join();
      expect(stored, isNot(contains('sip-only')));
      expect(stored, isNot(contains(' pass ')));
      final restored = (await AccountApi.saved())!;
      expect((await restored.me()).number, '102');
      expect(await restored.logout(), isTrue);
      await AccountApi.forget();
      expect(await AccountApi.saved(), isNull);
    }, createHttpClient: (_) => _Loopback(clients.removeLast(), server.port));
    expect(paths, [
      '/sanctum/csrf-cookie',
      '/api/v1/auth/login',
      '/api/v1/auth/me',
      '/api/v1/auth/logout'
    ]);
  });
}
