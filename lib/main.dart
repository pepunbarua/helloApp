import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import 'screens/call_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/background_service.dart';
import 'services/sip_service.dart';
import 'theme/zoiper_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await BackgroundService.instance.init();
  final SipService sipService = SipService();
  await sipService.initialize();
  runApp(HelloSoftphoneApp(sipService: sipService));
}

class HelloSoftphoneApp extends StatelessWidget {
  const HelloSoftphoneApp({super.key, required this.sipService});

  final SipService sipService;

  @override
  Widget build(BuildContext context) {
    return WithForegroundTask(
      child: MaterialApp(
        title: 'Hello Softphone',
        debugShowCheckedModeBanner: false,
        theme: ZoiperTheme.darkTheme,
        home: ListenableBuilder(
          listenable: sipService,
          builder: (BuildContext context, _) {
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
