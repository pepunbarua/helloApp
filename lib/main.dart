import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'screens/call_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/background_service.dart';
import 'services/sip_service.dart';
import 'services/dial_links.dart';
import 'theme/zoiper_theme.dart';
import 'theme/hello_mark.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final SipService sipService = SipService();
  runApp(HelloSoftphoneApp(sipService: sipService));
  await DialLinks.instance.init(args);
  await BackgroundService.instance
      .init(background: args.contains('--background'));
  await sipService.initialize();
}

class HelloSoftphoneApp extends StatelessWidget {
  const HelloSoftphoneApp({super.key, required this.sipService});

  final SipService sipService;

  @override
  Widget build(BuildContext context) {
    return WithForegroundTask(
      child: MaterialApp(
        title: 'Hello Devswire',
        debugShowCheckedModeBanner: false,
        theme: ZoiperTheme.darkTheme,
        home: ListenableBuilder(
          listenable: sipService,
          builder: (BuildContext context, _) {
            if (sipService.isInitializing) {
              return const Scaffold(
                body: Center(child: HelloMark(loading: true)),
              );
            }
            if (!sipService.isLoggedIn) {
              return LoginScreen(sipService: sipService);
            }
            if (sipService.hasCalls) {
              return CallScreen(sipService: sipService);
            }
            return HomeScreen(sipService: sipService);
          },
        ),
      ),
    );
  }
}
