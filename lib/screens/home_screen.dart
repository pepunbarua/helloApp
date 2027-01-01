import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../models/call_record.dart';
import '../services/phone.dart';
import '../services/dial_links.dart';
import '../services/sip_service.dart';
import '../theme/zoiper_theme.dart';
import 'login_startup_tile.dart';

const brand = ZoiperTheme.brand;
const muted = ZoiperTheme.textSecondary;
const panel = ZoiperTheme.bgSurface;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.sipService});
  final SipService sipService;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  SipService get sip => widget.sipService;
  int tab = 0;
  String digits = '', query = '';
  final search = TextEditingController();
  List<Person>? people;
  List<Person> visible = [];
  bool loading = false, denied = false, settings = false;
  String? loadError;
  bool placing = false;
  String _ringtone = 'Phone default';
  bool _fullScreen = false;
  bool _canConfigure = false;

  Future<void> _readAlerts() async {
    if (!Platform.isAndroid) return;
    try {
      final values =
          await phoneChannel.invokeMapMethod<String, dynamic>('ringSettings');
      if (values == null || !mounted) return;
      setState(() {
        _ringtone = values['title'] as String;
        _fullScreen = values['allowed'] == true;
        _canConfigure = values['configurable'] == true;
      });
    } on PlatformException {
      if (mounted && settings) message('Call settings are unavailable.');
    }
  }

  Future<void> _alertAction(String method) async {
    try {
      await phoneChannel.invokeMethod<void>(method);
      if (method == 'ringDefault') await _readAlerts();
    } on PlatformException {
      if (mounted) message('Open Android sound or notification settings.');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    digits = DialLinks.instance.take() ?? '';
    DialLinks.instance.addListener(_openLink);
    _readAlerts();
    if (Platform.isAndroid && sip.bookLoaded) {
      people = sip.phoneBook.people;
      _filter('');
    } else {
      _load(ask: false);
    }
  }

  void _openLink() {
    final number = DialLinks.instance.take();
    if (number == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      digits = number;
      settings = false;
      tab = 0;
    });
  }

  @override
  void dispose() {
    DialLinks.instance.removeListener(_openLink);
    WidgetsBinding.instance.removeObserver(this);
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && settings) _readAlerts();
    if (state == AppLifecycleState.resumed && mounted) {
      _load(ask: false);
    }
  }

  Future<void> _allowContacts() async {
    if (await Permission.contacts.isPermanentlyDenied) {
      await openAppSettings();
    } else if (mounted) {
      await _load(ask: true);
    }
  }

  Future<void> _load({required bool ask}) async {
    if (!Platform.isAndroid || loading) return;
    setState(() {
      loading = true;
      loadError = null;
    });
    try {
      if (ask && !await Permission.contacts.isGranted) {
        await Permission.contacts.request();
      }
      if (!mounted) return;
      final allowed = await sip.refreshBook();
      if (!mounted) return;
      denied = !allowed;
      people = allowed ? sip.phoneBook.people : null;
      _filter(search.text);
    } catch (_) {
      loadError = 'Could not load contacts. Please try again.';
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _filter(String text) {
    query = latinDigits(text.trim().toLowerCase());
    if (RegExp(r'^[+0-9\s().-]+$').hasMatch(query)) {
      query = query
          .replaceAll(RegExp(r'[\s().-]'), '')
          .replaceFirst(RegExp(r'^(?:\+|00)?880(?=1)'), '0');
    }
    final all = people ?? [];
    visible = query.isEmpty ? all : all.where((p) => p.matches(query)).toList();
  }

  void _erase({bool all = false}) {
    if (digits.isEmpty) return;
    sip.keys.vibrate();
    setState(() => digits = all ? '' : digits.substring(0, digits.length - 1));
  }

  void _type(String d) {
    if (digits.length >= 20) return;
    sip.keys.press(d == '+' ? '0' : d);
    setState(() => digits += d);
  }

  Future<void> _dial([String? value]) async {
    if (placing) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final n = value ?? digits;
    if (n.isEmpty) {
      if (sip.history.isNotEmpty) {
        setState(() => digits = sip.history.first.number);
      }
      return;
    }
    placing = true;
    try {
      final ok = await sip.makeCall(n);
      if (!ok && mounted) message(sip.callError ?? 'Unable to call.');
    } finally {
      placing = false;
    }
  }

  void message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pick(Person p) async {
    final numbers = p.numbers;
    final number = numbers.length == 1
        ? numbers.keys.first
        : await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            useSafeArea: true,
            builder: (ctx) => SafeArea(
                    child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                        children: [
                      ListTile(
                          title: Text(p.name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 22)),
                          subtitle: const Text('Choose a number to call')),
                      for (final e in numbers.entries)
                        ListTile(
                            title: Text(e.key),
                            subtitle: Text(e.value),
                            trailing:
                                const Icon(Icons.call_rounded, color: brand),
                            onTap: () => Navigator.pop(ctx, e.key)),
                    ])));
    if (number != null && mounted && !sip.hasCalls) await _dial(number);
  }

  Future<void> _confirm(bool logout) async {
    final action = logout ? 'Sign out' : 'Clear history';
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text('$action?'),
                content: Text(logout
                    ? 'Incoming calls will stop on this device.'
                    : 'Remove all recent calls from this device?'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancel')),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(action))
                ]));
    if (yes == true && mounted) {
      await (logout ? sip.logout() : sip.clearHistory());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ready = sip.status == SipConnectionStatus.registered;
    final busy = sip.status == SipConnectionStatus.connecting;
    final color = ready
        ? ZoiperTheme.accentGreen
        : busy
            ? ZoiperTheme.accentAmber
            : ZoiperTheme.accentRed;
    final state = ready
        ? 'Online'
        : busy
            ? 'Connecting'
            : 'Retry';
    return PopScope(
        canPop: !settings && tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            setState(() {
              if (settings) {
                settings = false;
              } else {
                tab = 0;
              }
            });
          }
        },
        child: Scaffold(
            appBar: AppBar(
                backgroundColor: Colors.transparent,
                scrolledUnderElevation: 0,
                leading: settings
                    ? BackButton(
                        onPressed: () => setState(() => settings = false))
                    : null,
                title: !settings && tab == 0
                    ? Image.asset('assets/branding/small.png',
                        width: 132,
                        height: 32,
                        fit: BoxFit.contain,
                        alignment: Alignment.centerLeft,
                        semanticLabel: 'Devswire')
                    : Text(
                        settings
                            ? 'Settings'
                            : tab == 1
                                ? 'Recents'
                                : 'Contacts',
                        style: const TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.8)),
                actions: [
                  if (!settings)
                    TextButton(
                        onPressed: ready
                            ? () => setState(() => settings = true)
                            : sip.reconnect,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.circle, size: 8, color: color),
                          const SizedBox(width: 7),
                          Text('$state · ${sip.username}',
                              style: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13)),
                        ])),
                  if (!settings)
                    PopupMenuButton<String>(
                        tooltip: 'Menu',
                        icon: const Icon(Icons.more_vert_rounded),
                        onSelected: (value) {
                          if (value == 'settings') {
                            setState(() => settings = true);
                          } else {
                            _confirm(value == 'logout');
                          }
                        },
                        itemBuilder: (_) => [
                              const PopupMenuItem(
                                  value: 'settings',
                                  child: ListTile(
                                      leading: Icon(Icons.tune_rounded),
                                      title: Text('Settings'))),
                              if (tab == 1)
                                const PopupMenuItem(
                                    value: 'clear',
                                    child: ListTile(
                                        leading: Icon(Icons.delete_outline),
                                        title: Text('Clear history'))),
                              const PopupMenuItem(
                                  value: 'logout',
                                  child: ListTile(
                                      leading: Icon(Icons.logout),
                                      title: Text('Sign out'))),
                            ]),
                ]),
            body: SafeArea(
                child: Center(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: settings
                            ? _settings()
                            : Column(children: [
                                if (denied &&
                                    (tab == 1 ||
                                        (tab == 0 && digits.isNotEmpty)))
                                  TextButton.icon(
                                    icon: const Icon(Icons.contacts_outlined,
                                        size: 18),
                                    label: const Text(
                                        'Allow contacts to see names'),
                                    onPressed: _allowContacts,
                                  ),
                                if (sip.callError != null ||
                                    sip.statusError != null)
                                  Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 20, vertical: 5),
                                      child: Text(
                                          sip.callError ?? sip.statusError!,
                                          style: const TextStyle(
                                              color: ZoiperTheme.accentAmber),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis)),
                                Expanded(
                                    child:
                                        [_keypad, _recent, _contacts][tab]()),
                              ])))),
            bottomNavigationBar: settings
                ? null
                : NavigationBar(
                    height: 72,
                    backgroundColor: panel,
                    indicatorColor: brand.withOpacity(.16),
                    selectedIndex: tab,
                    onDestinationSelected: (i) {
                      FocusScope.of(context).unfocus();
                      setState(() => tab = i);
                      if (i == 2 && people == null && !denied) _load(ask: true);
                    },
                    destinations: const [
                        NavigationDestination(
                            icon: Icon(Icons.dialpad_rounded),
                            selectedIcon:
                                Icon(Icons.dialpad_rounded, color: brand),
                            label: 'Keypad'),
                        NavigationDestination(
                            icon: Icon(Icons.history_rounded),
                            selectedIcon:
                                Icon(Icons.history_rounded, color: brand),
                            label: 'Recents'),
                        NavigationDestination(
                            icon: Icon(Icons.people_outline),
                            selectedIcon:
                                Icon(Icons.people_rounded, color: brand),
                            label: 'Contacts'),
                      ])));
  }

  Widget _suggestions(List<PhoneMatch> hits) {
    return SizedBox(
        height: 70,
        child: ListView.separated(
            key: ValueKey(digits),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
            itemCount: hits.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, index) {
              final hit = hits[index];
              return Material(
                  color: panel,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => setState(() => digits = hit.number),
                    child: Padding(
                        padding: const EdgeInsets.only(left: 12, right: 4),
                        child: Row(children: [
                          CircleAvatar(
                              radius: 17,
                              backgroundColor: brand.withOpacity(.12),
                              child: Text(
                                  hit.name.characters.first.toUpperCase(),
                                  style: const TextStyle(
                                      color: brand,
                                      fontWeight: FontWeight.w600))),
                          const SizedBox(width: 10),
                          SizedBox(
                              width: 126,
                              child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(hit.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600)),
                                    Text(hit.number,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: muted, fontSize: 13)),
                                  ])),
                          IconButton(
                              tooltip: 'Call ${hit.name} · ${hit.number}',
                              onPressed: () => _dial(hit.number),
                              icon: const Icon(Icons.call_rounded,
                                  color: brand, size: 21)),
                        ])),
                  ));
            }));
  }

  Widget _keypad() => LayoutBuilder(builder: (context, box) {
        const labels = [
          '',
          'ABC',
          'DEF',
          'GHI',
          'JKL',
          'MNO',
          'PQRS',
          'TUV',
          'WXYZ',
          '',
          '+',
          ''
        ];
        final hits =
            digits.isEmpty ? <PhoneMatch>[] : sip.phoneBook.suggest(digits);
        final h = math.max(455.0, box.maxHeight);
        final size =
            math.min(82.0, math.min((h - 171) / 5, box.maxWidth / 3.8));
        Widget key(int i) {
          final d = '123456789*0#'[i];
          return SizedBox.square(
              dimension: size,
              child: Material(
                  color: panel,
                  shape: const CircleBorder(),
                  child: InkWell(
                      enableFeedback: false,
                      customBorder: const CircleBorder(),
                      onTap: () => _type(d),
                      onLongPress: i == 10 ? () => _type('+') : null,
                      child: Center(
                          child: FittedBox(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                            Text(d,
                                style: const TextStyle(
                                    fontSize: 30,
                                    height: 1.1,
                                    fontWeight: FontWeight.w500)),
                            if (labels[i].isNotEmpty)
                              Text(labels[i],
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 10,
                                      letterSpacing: 1.9,
                                      color: muted)),
                          ]))))));
        }

        return SingleChildScrollView(
            child: SizedBox(
                height: h,
                child: Center(
                    child: SizedBox(
                        width: math.min(366, box.maxWidth - 16),
                        child: Column(children: [
                          Expanded(
                              child: Center(
                                  child: GestureDetector(
                                      onLongPress: () async {
                                        final data = await Clipboard.getData(
                                            Clipboard.kTextPlain);
                                        if (!mounted) return;
                                        final n = dialNumber(data?.text ?? '');
                                        if (n.isNotEmpty) {
                                          setState(() => digits = n);
                                        }
                                      },
                                      child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          child: FittedBox(
                                              child: Text(
                                                  digits.isEmpty
                                                      ? 'Enter a number'
                                                      : digits,
                                                  style: TextStyle(
                                                      fontSize: digits.isEmpty
                                                          ? 20
                                                          : 38,
                                                      color: digits.isEmpty
                                                          ? muted
                                                          : Colors.white,
                                                      letterSpacing:
                                                          digits.isEmpty
                                                              ? 0
                                                              : 1,
                                                      fontWeight: FontWeight
                                                          .w500))))))),
                          if (hits.isNotEmpty) _suggestions(hits),
                          for (int row = 0; row < 4; row++)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceAround,
                                    children: [
                                      for (int col = 0; col < 3; col++)
                                        key(row * 3 + col)
                                    ])),
                          Padding(
                              padding:
                                  const EdgeInsets.only(top: 5, bottom: 16),
                              child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceAround,
                                  children: [
                                    SizedBox.square(
                                        dimension: size,
                                        child: Center(
                                            child: IconButton(
                                                tooltip: 'Paste number',
                                                color: muted,
                                                icon: const Icon(Icons
                                                    .content_paste_rounded),
                                                onPressed: () async {
                                                  final data =
                                                      await Clipboard.getData(
                                                          Clipboard.kTextPlain);
                                                  if (!mounted) return;
                                                  final n = dialNumber(
                                                      data?.text ?? '');
                                                  if (n.isNotEmpty) {
                                                    setState(() => digits = n);
                                                  } else {
                                                    message(
                                                        'No valid number on clipboard.');
                                                  }
                                                }))),
                                    SizedBox.square(
                                        dimension: size,
                                        child: FloatingActionButton(
                                            shape: const CircleBorder(),
                                            backgroundColor: brand,
                                            foregroundColor:
                                                ZoiperTheme.bgPrimary,
                                            elevation: 0,
                                            tooltip: 'Call',
                                            onPressed: () => _dial(),
                                            child: const Icon(
                                                Icons.call_rounded,
                                                size: 32))),
                                    SizedBox.square(
                                        dimension: size,
                                        child: Center(
                                            child: Tooltip(
                                          message: 'Backspace',
                                          triggerMode:
                                              TooltipTriggerMode.manual,
                                          child: InkResponse(
                                            enableFeedback: false,
                                            onTap: digits.isEmpty
                                                ? null
                                                : () => _erase(),
                                            onLongPress: digits.isEmpty
                                                ? null
                                                : () => _erase(all: true),
                                            child: Padding(
                                              padding: const EdgeInsets.all(14),
                                              child: Icon(
                                                  Icons.backspace_outlined,
                                                  color: digits.isEmpty
                                                      ? muted.withOpacity(.45)
                                                      : muted),
                                            ),
                                          ),
                                        ))),
                                  ])),
                        ])))));
      });
  Widget _empty(IconData icon, String text,
          {String? action, VoidCallback? onTap}) =>
      Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, color: brand, size: 42),
                const SizedBox(height: 16),
                Text(text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: muted, fontSize: 16)),
                if (action != null)
                  TextButton(onPressed: onTap, child: Text(action))
              ])));
  Widget _recent() {
    final history = sip.history;
    if (history.isEmpty) {
      return _empty(
          Icons.history_rounded, 'Your recent calls will appear here.');
    }
    return ListView.builder(
        itemCount: history.length,
        itemBuilder: (context, i) {
          final c = history[i], missed = c.direction == CallDirection.missed;
          final color = missed ? ZoiperTheme.accentRed : brand;
          final date = c.timestamp.toLocal();
          final name = sip.phoneBook.label(c.number, c.displayName);
          return ListTile(
              leading: CircleAvatar(
                  backgroundColor: color.withOpacity(.1),
                  foregroundColor: color,
                  child: Icon(missed
                      ? Icons.call_missed
                      : c.direction == CallDirection.incoming
                          ? Icons.call_received
                          : Icons.call_made)),
              title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                  '${name == c.number ? "" : "${c.number} · "}${date.day}/${date.month} · ${TimeOfDay.fromDateTime(date).format(context)} · ${c.durationSeconds}s',
                  style: const TextStyle(color: muted)),
              trailing: const Icon(Icons.call_outlined, color: brand),
              onTap: () => _dial(remoteNumber(c.number)));
        });
  }

  Widget _contacts() {
    if (!Platform.isAndroid) {
      return _empty(
          Icons.contacts_outlined, 'Device contacts are available on Android.');
    }
    if (loading && people == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (denied) {
      return _empty(Icons.contacts_outlined,
          'Allow access to find and call people on this phone.',
          action: 'Allow contacts', onTap: _allowContacts);
    }
    if (loadError != null) {
      return _empty(Icons.sync_problem, loadError!,
          action: 'Retry', onTap: () => _load(ask: true));
    }
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: TextField(
              controller: search,
              onChanged: (value) => setState(() => _filter(value)),
              decoration: InputDecoration(
                  hintText: 'Search name or number',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: IconButton(
                      tooltip: search.text.isEmpty ? 'Refresh' : 'Clear search',
                      icon: Icon(
                          search.text.isEmpty ? Icons.refresh : Icons.close),
                      onPressed: () {
                        if (search.text.isEmpty) {
                          _load(ask: true);
                        } else {
                          search.clear();
                          setState(() => _filter(''));
                        }
                      })))),
      if (loading) const LinearProgressIndicator(minHeight: 2),
      Expanded(
          child: visible.isEmpty
              ? _empty(
                  Icons.person_search_outlined,
                  query.isEmpty
                      ? 'No phone numbers found.'
                      : 'No matching contacts.')
              : ListView.builder(
                  key: ValueKey(query),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemExtent: 76,
                  itemCount: visible.length,
                  itemBuilder: (ctx, i) {
                    final p = visible[i];
                    final color = [
                      brand,
                      const Color(0xffff9898),
                      const Color(0xffffc790),
                      const Color(0xffffadbf)
                    ][p.name.hashCode % 4];
                    return ListTile(
                        leading: CircleAvatar(
                            backgroundColor: color.withOpacity(.12),
                            foregroundColor: color,
                            child: Text(p.name.isEmpty
                                ? '?'
                                : p.name.characters.first.toUpperCase())),
                        title: Text(p.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                            '${p.numbers.keys.first}${p.numbers.length > 1 ? "   +${p.numbers.length - 1} more" : ""}',
                            style: const TextStyle(color: muted)),
                        trailing: const Icon(Icons.call_rounded, color: brand),
                        onTap: () => _pick(p));
                  })),
    ]);
  }

  Widget _settings() => ListView(padding: const EdgeInsets.all(16), children: [
        Card(
            child: ListTile(
                leading: Image.asset('assets/hello.png', width: 42, height: 42),
                title: Text('Extension ${sip.username}'),
                subtitle: Text(sip.statusError ?? sip.status.name),
                trailing: IconButton(
                    tooltip: 'Reconnect',
                    onPressed: sip.reconnect,
                    icon: const Icon(Icons.refresh)))),
        const SizedBox(height: 18),
        Card(
            child: Column(children: [
          SwitchListTile(
              secondary: const Icon(Icons.vibration),
              title: const Text('Haptic feedback'),
              value: sip.keys.haptic,
              onChanged: (v) {
                setState(() => sip.keys.haptic = v);
                if (v) sip.keys.vibrate();
                sip.keys.save();
              }),
          SwitchListTile(
              secondary: const Icon(Icons.volume_up_outlined),
              title: const Text('Keypad tones'),
              value: sip.keys.sound,
              onChanged: (v) {
                setState(() => sip.keys.sound = v);
                sip.keys.save();
              }),
        ])),
        if (Platform.isMacOS || Platform.isWindows) ...[
          const SizedBox(height: 18),
          const LoginStartupTile(),
        ],
        if (Platform.isAndroid) ...[
          const SizedBox(height: 18),
          Card(
              child: Column(children: [
            ListTile(
              leading: const Icon(Icons.music_note_rounded),
              title: const Text('Call ringtone'),
              subtitle: Text(_ringtone),
              onTap: () => _alertAction('ringPick'),
              trailing: IconButton(
                tooltip: 'Use phone default',
                icon: const Icon(Icons.restore_rounded),
                onPressed: () => _alertAction('ringDefault'),
              ),
            ),
            if (_canConfigure)
              ListTile(
                leading: const Icon(Icons.fullscreen_rounded),
                title: const Text('Full-screen calls'),
                subtitle: Text(_fullScreen
                    ? 'Allowed on the lock screen'
                    : 'Tap to allow full-screen call alerts'),
                trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                onTap: () => _alertAction('ringFullScreen'),
              ),
            ListTile(
                leading: const Icon(Icons.notifications_outlined),
                title: const Text('Background calls'),
                subtitle: Text(sip.backgroundActive
                    ? 'Service running · Manage permissions'
                    : 'Check microphone access, then reconnect'),
                onTap: openAppSettings),
            ListTile(
                leading: const Icon(Icons.battery_saver_outlined),
                title: const Text('Battery optimization'),
                subtitle:
                    const Text('Allow background activity for incoming calls'),
                onTap: () async {
                  if (await Permission.ignoreBatteryOptimizations.isGranted) {
                    if (mounted) {
                      message('Background activity is already allowed.');
                    }
                  } else {
                    await Permission.ignoreBatteryOptimizations.request();
                  }
                }),
          ])),
        ],
        const SizedBox(height: 20),
        TextButton.icon(
            onPressed: () => _confirm(true),
            icon: const Icon(Icons.logout),
            label: const Text('Sign out')),
      ]);
}
