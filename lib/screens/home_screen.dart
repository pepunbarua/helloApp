import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/call_record.dart';
import '../services/sip_service.dart';
import '../theme/zoiper_theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.sipService});

  final SipService sipService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedTab = 0;
  final TextEditingController _dialController = TextEditingController();

  static const List<List<String>> _dialKeys = <List<String>>[
    <String>['1', ''],
    <String>['2', 'ABC'],
    <String>['3', 'DEF'],
    <String>['4', 'GHI'],
    <String>['5', 'JKL'],
    <String>['6', 'MNO'],
    <String>['7', 'PQRS'],
    <String>['8', 'TUV'],
    <String>['9', 'WXYZ'],
    <String>['*', ''],
    <String>['0', '+'],
    <String>['#', ''],
  ];

  @override
  void dispose() {
    _dialController.dispose();
    super.dispose();
  }

  void _appendDigit(String digit) {
    HapticFeedback.selectionClick();
    setState(() {
      _dialController.text = '${_dialController.text}$digit';
    });
  }

  void _backspace() {
    final String current = _dialController.text;
    if (current.isEmpty) return;
    setState(() {
      _dialController.text = current.substring(0, current.length - 1);
    });
  }

  Future<void> _dial([String? overrideNumber]) async {
    final String target = (overrideNumber ?? _dialController.text).trim();
    if (target.isEmpty) {
      if (widget.sipService.history.isNotEmpty) {
        setState(() {
          _dialController.text = widget.sipService.history.first.number;
        });
      }
      return;
    }
    await widget.sipService.makeCall(target);
  }

  Color _statusColor(SipConnectionStatus status) {
    switch (status) {
      case SipConnectionStatus.registered:
        return ZoiperTheme.accentGreen;
      case SipConnectionStatus.connecting:
        return ZoiperTheme.accentAmber;
      case SipConnectionStatus.failed:
      case SipConnectionStatus.disconnected:
        return ZoiperTheme.accentRed;
    }
  }

  String _statusLabel(SipConnectionStatus status) {
    switch (status) {
      case SipConnectionStatus.registered:
        return 'Ready • ${widget.sipService.username}';
      case SipConnectionStatus.connecting:
        return 'Connecting...';
      case SipConnectionStatus.failed:
        return 'Extension failed';
      case SipConnectionStatus.disconnected:
        return 'Disconnected';
    }
  }

  @override
  Widget build(BuildContext context) {
    final SipConnectionStatus status = widget.sipService.status;
    final Color statusColor = _statusColor(status);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: <Widget>[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: ZoiperTheme.zoiperOrange,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.phone_in_talk_rounded,
                size: 19,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: statusColor.withOpacity( 0.14),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: statusColor.withOpacity( 0.4),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: statusColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _statusLabel(status),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Sign Out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () async {
              final bool? confirm = await showDialog<bool>(
                context: context,
                builder: (BuildContext ctx) => AlertDialog(
                  backgroundColor: ZoiperTheme.bgSurface,
                  title: const Text('Sign Out'),
                  content: const Text(
                    'Sign out from this extension and stop background registration?',
                  ),
                  actions: <Widget>[
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel'),
                    ),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Sign Out'),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                await widget.sipService.logout();
              }
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: _selectedTab,
        children: <Widget>[
          _buildDialerTab(),
          _buildRecentsTab(),
          _buildContactsTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: ZoiperTheme.bgSurface,
        indicatorColor: ZoiperTheme.zoiperOrange.withOpacity( 0.2),
        selectedIndex: _selectedTab,
        onDestinationSelected: (int index) {
          setState(() => _selectedTab = index);
        },
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.dialpad_rounded),
            selectedIcon: Icon(
              Icons.dialpad_rounded,
              color: ZoiperTheme.zoiperOrange,
            ),
            label: 'Keypad',
          ),
          NavigationDestination(
            icon: Icon(Icons.history_rounded),
            selectedIcon: Icon(
              Icons.history_rounded,
              color: ZoiperTheme.zoiperOrange,
            ),
            label: 'Recents',
          ),
          NavigationDestination(
            icon: Icon(Icons.contacts_rounded),
            selectedIcon: Icon(
              Icons.contacts_rounded,
              color: ZoiperTheme.zoiperOrange,
            ),
            label: 'Contacts',
          ),
        ],
      ),
    );
  }

  Widget _buildDialerTab() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Column(
            children: <Widget>[
              const Spacer(),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _dialController,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.5,
                        color: ZoiperTheme.textPrimary,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Enter number or ext',
                        hintStyle: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w400,
                          letterSpacing: 0,
                          color: ZoiperTheme.textSecondary,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                      ),
                      onSubmitted: (_) => _dial(),
                    ),
                  ),
                  if (_dialController.text.isNotEmpty)
                    GestureDetector(
                      onTap: _backspace,
                      onLongPress: () => setState(() => _dialController.clear()),
                      child: const Padding(
                        padding: EdgeInsets.all(8.0),
                        child: Icon(
                          Icons.backspace_outlined,
                          color: ZoiperTheme.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _dialKeys.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 16,
                  childAspectRatio: 1.45,
                ),
                itemBuilder: (BuildContext context, int index) {
                  final String digit = _dialKeys[index][0];
                  final String sub = _dialKeys[index][1];
                  return Material(
                    color: ZoiperTheme.bgCard,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _appendDigit(digit),
                      onLongPress: digit == '0' ? () => _appendDigit('+') : null,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text(
                            digit,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w600,
                              color: ZoiperTheme.textPrimary,
                            ),
                          ),
                          if (sub.isNotEmpty)
                            Text(
                              sub,
                              style: const TextStyle(
                                fontSize: 10,
                                letterSpacing: 1.2,
                                color: ZoiperTheme.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: 72,
                height: 72,
                child: ElevatedButton(
                  onPressed: () => _dial(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ZoiperTheme.accentGreen,
                    shape: const CircleBorder(),
                    padding: EdgeInsets.zero,
                  ),
                  child: const Icon(
                    Icons.call_rounded,
                    size: 32,
                    color: Colors.white,
                  ),
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentsTab() {
    final List<CallRecord> items = widget.sipService.history;
    if (items.isEmpty) {
      return const Center(
        child: Text(
          'No recent calls yet',
          style: TextStyle(color: ZoiperTheme.textSecondary, fontSize: 15),
        ),
      );
    }

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '${items.length} recent calls',
                style: const TextStyle(
                  color: ZoiperTheme.textSecondary,
                  fontSize: 13,
                ),
              ),
              TextButton.icon(
                onPressed: () => widget.sipService.clearHistory(),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Clear'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (BuildContext context, int index) {
              final CallRecord item = items[index];
              final IconData icon;
              final Color iconColor;
              switch (item.direction) {
                case CallDirection.incoming:
                  icon = Icons.call_received_rounded;
                  iconColor = ZoiperTheme.accentGreen;
                  break;
                case CallDirection.outgoing:
                  icon = Icons.call_made_rounded;
                  iconColor = ZoiperTheme.accentBlue;
                  break;
                case CallDirection.missed:
                  icon = Icons.call_missed_rounded;
                  iconColor = ZoiperTheme.accentRed;
                  break;
              }
              final String mins =
                  (item.durationSeconds ~/ 60).toString().padLeft(2, '0');
              final String secs =
                  (item.durationSeconds % 60).toString().padLeft(2, '0');

              return ListTile(
                tileColor: ZoiperTheme.bgCard,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: ZoiperTheme.borderSubtle),
                ),
                leading: CircleAvatar(
                  backgroundColor: iconColor.withOpacity( 0.14),
                  child: Icon(icon, color: iconColor, size: 20),
                ),
                title: Text(
                  item.displayName.isNotEmpty ? item.displayName : item.number,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${item.number} • $mins:$secs',
                  style: const TextStyle(
                    color: ZoiperTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
                trailing: IconButton(
                  icon: const Icon(
                    Icons.call_rounded,
                    color: ZoiperTheme.accentGreen,
                  ),
                  onPressed: () => _dial(item.number),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildContactsTab() {
    final List<QuickContact> contacts = widget.sipService.contacts;

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        backgroundColor: ZoiperTheme.zoiperOrange,
        foregroundColor: Colors.white,
        onPressed: _showAddContactDialog,
        child: const Icon(Icons.person_add_alt_1_rounded),
      ),
      body: contacts.isEmpty
          ? const Center(
              child: Text(
                'Tap + to save extensions or numbers',
                style: TextStyle(color: ZoiperTheme.textSecondary, fontSize: 15),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(12),
              itemCount: contacts.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) {
                final QuickContact contact = contacts[index];
                return ListTile(
                  tileColor: ZoiperTheme.bgCard,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: ZoiperTheme.borderSubtle),
                  ),
                  leading: CircleAvatar(
                    backgroundColor:
                        ZoiperTheme.zoiperOrange.withOpacity( 0.2),
                    child: Text(
                      contact.name.isNotEmpty
                          ? contact.name[0].toUpperCase()
                          : '#',
                      style: const TextStyle(
                        color: ZoiperTheme.zoiperOrange,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  title: Text(
                    contact.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    contact.number,
                    style: const TextStyle(
                      color: ZoiperTheme.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        icon: const Icon(
                          Icons.call_rounded,
                          color: ZoiperTheme.accentGreen,
                        ),
                        onPressed: () => _dial(contact.number),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: ZoiperTheme.textSecondary,
                        ),
                        onPressed: () =>
                            widget.sipService.removeContact(contact.id),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Future<void> _showAddContactDialog() async {
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController numCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: ZoiperTheme.bgSurface,
        title: const Text('Add Quick Contact'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: numCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Extension / Number'),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              await widget.sipService.addContact(nameCtrl.text, numCtrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
