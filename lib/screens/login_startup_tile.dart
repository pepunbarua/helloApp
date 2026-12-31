import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class LoginStartupTile extends StatefulWidget {
  const LoginStartupTile({super.key});
  @override
  State<LoginStartupTile> createState() => _LoginStartupTileState();
}

class _LoginStartupTileState extends State<LoginStartupTile>
    with WidgetsBindingObserver {
  final channel =
      MethodChannel(Platform.isMacOS ? 'hello/mac' : 'hello/windows');
  String state = 'loading';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    update();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState value) {
    if (value == AppLifecycleState.resumed && !busy) update();
  }

  Future<void> update([bool? enable]) async {
    setState(() => busy = true);
    try {
      state = await channel.invokeMethod<String>('launchAtLogin', enable) ??
          'unavailable';
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content:
                Text('Could not access login items. Check system settings.')));
      }
    } on MissingPluginException {
      state = 'unavailable';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unavailable = state == 'unsupported' || state == 'unavailable';
    return Card(
        child: Column(children: [
      SwitchListTile(
        secondary: const Icon(Icons.power_settings_new),
        title: const Text('Launch at Login'),
        subtitle: Text(state == 'unsupported'
            ? 'Requires macOS 13 or later.'
            : unavailable
                ? 'Login items unavailable.'
                : 'Start in the background when you sign in to this computer.'),
        value: state == 'enabled' || state == 'approval',
        onChanged: busy || unavailable ? null : update,
      ),
      if (state == 'approval')
        TextButton(
            onPressed: () => channel.invokeMethod<void>('loginSettings'),
            child: const Text('Approve in Login Items')),
    ]));
  }
}
