import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:sip_ua/sip_ua.dart';

import '../services/sip_service.dart';
import '../theme/zoiper_theme.dart';

class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.sipService});

  final SipService sipService;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  bool _showDtmf = false;

  String _formatDuration(int seconds) {
    final String mins = (seconds ~/ 60).toString().padLeft(2, '0');
    final String secs = (seconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  String _callStateLabel(ActiveCallSession call) {
    if (call.isOnHold) return 'On Hold';
    switch (call.state) {
      case CallStateEnum.CALL_INITIATION:
        return call.isIncoming ? 'Incoming Call...' : 'Calling...';
      case CallStateEnum.CONNECTING:
        return 'Connecting...';
      case CallStateEnum.PROGRESS:
        return call.isIncoming ? 'Incoming Call...' : 'Ringing...';
      case CallStateEnum.ACCEPTED:
      case CallStateEnum.CONFIRMED:
        return _formatDuration(call.elapsedSeconds);
      default:
        return 'In Call';
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<ActiveCallSession> calls = widget.sipService.activeCalls;
    final ActiveCallSession? current = widget.sipService.focusedCall;
    if (current == null) return const SizedBox.shrink();

    final name = widget.sipService.phoneBook
        .label(current.remoteNumber, current.remoteName);
    final bool isRingingIncoming = current.isIncoming &&
        !current.isAnswered &&
        (current.state == CallStateEnum.CALL_INITIATION ||
            current.state == CallStateEnum.PROGRESS);

    return Scaffold(
      backgroundColor: ZoiperTheme.bgPrimary,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            // Hidden WebRTC audio renderers for all active calls
            ...calls.where((c) => c.rendererInitialized).map(
                  (ActiveCallSession c) => SizedBox(
                    width: 1,
                    height: 1,
                    child: RTCVideoView(c.remoteRenderer),
                  ),
                ),
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Column(
                    children: <Widget>[
                      if (calls.length > 1) _buildMultiCallBar(calls, current),
                      const SizedBox(height: 12),
                      if (widget.sipService.isConferenceMode)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: ZoiperTheme.accentGreen.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: ZoiperTheme.accentGreen.withOpacity(0.4),
                            ),
                          ),
                          child: Text(
                            '3-Way Conference Active (${calls.length} calls)',
                            style: const TextStyle(
                              color: ZoiperTheme.accentGreen,
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      const Spacer(),
                      CircleAvatar(
                        radius: 48,
                        backgroundColor: ZoiperTheme.brand.withOpacity(0.2),
                        child: Text(
                          name.isNotEmpty
                              ? name.characters.first.toUpperCase()
                              : '#',
                          style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w700,
                            color: ZoiperTheme.brand,
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: ZoiperTheme.textPrimary,
                        ),
                      ),
                      if (current.remoteNumber != name) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          current.remoteNumber,
                          style: const TextStyle(
                            fontSize: 15,
                            color: ZoiperTheme.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        _callStateLabel(current),
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w500,
                          color: current.isOnHold
                              ? ZoiperTheme.accentAmber
                              : ZoiperTheme.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      if (isRingingIncoming)
                        _buildIncomingActions(current)
                      else ...<Widget>[
                        if (_showDtmf)
                          _buildDtmfPad(current)
                        else
                          _buildCallControlGrid(current, calls),
                        if (calls.length >= 2) _buildConferenceRow(),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: 72,
                          height: 72,
                          child: ElevatedButton(
                            onPressed: () =>
                                widget.sipService.hangupCall(current.id),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: ZoiperTheme.accentRed,
                              shape: const CircleBorder(),
                              padding: EdgeInsets.zero,
                            ),
                            child: const Icon(
                              Icons.call_end_rounded,
                              size: 32,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMultiCallBar(
    List<ActiveCallSession> calls,
    ActiveCallSession current,
  ) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: calls.map((ActiveCallSession c) {
          final bool selected = c.id == current.id;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              selected: selected,
              selectedColor: ZoiperTheme.brand,
              backgroundColor: ZoiperTheme.bgCard,
              label: Text(
                '${widget.sipService.phoneBook.label(c.remoteNumber, c.remoteName)}${c.isOnHold ? ' (Hold)' : ''}',
                style: TextStyle(
                  color: selected ? Colors.white : ZoiperTheme.textPrimary,
                  fontSize: 12,
                ),
              ),
              onSelected: (_) => widget.sipService.focusCall(c.id),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildIncomingActions(ActiveCallSession call) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: <Widget>[
          Column(
            children: <Widget>[
              SizedBox(
                width: 72,
                height: 72,
                child: ElevatedButton(
                  onPressed: () => widget.sipService.hangupCall(call.id),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: ZoiperTheme.accentRed,
                    shape: const CircleBorder(),
                    padding: EdgeInsets.zero,
                  ),
                  child: const Icon(
                    Icons.call_end_rounded,
                    size: 32,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text('Decline',
                  style: TextStyle(color: ZoiperTheme.textSecondary)),
            ],
          ),
          Column(
            children: <Widget>[
              SizedBox(
                width: 72,
                height: 72,
                child: ElevatedButton(
                  onPressed: () => widget.sipService.answerCall(call.id),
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
              const SizedBox(height: 8),
              const Text('Answer',
                  style: TextStyle(color: ZoiperTheme.textSecondary)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCallControlGrid(
    ActiveCallSession call,
    List<ActiveCallSession> allCalls,
  ) {
    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 3,
      mainAxisSpacing: 14,
      crossAxisSpacing: 14,
      childAspectRatio: 1.15,
      children: <Widget>[
        _CallActionButton(
          icon: call.isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
          label: call.isMuted ? 'Unmute' : 'Mute',
          active: call.isMuted,
          onTap: () => widget.sipService.toggleMute(call.id),
        ),
        _CallActionButton(
          icon: Icons.dialpad_rounded,
          label: 'Keypad',
          active: _showDtmf,
          onTap: () => setState(() => _showDtmf = !_showDtmf),
        ),
        _CallActionButton(
          icon: widget.sipService.isSpeakerOn
              ? Icons.volume_up_rounded
              : Icons.volume_down_rounded,
          label: 'Speaker',
          active: widget.sipService.isSpeakerOn,
          onTap: () => widget.sipService.toggleSpeaker(),
        ),
        _CallActionButton(
          icon: call.isOnHold ? Icons.play_arrow_rounded : Icons.pause_rounded,
          label: call.isOnHold ? 'Resume' : 'Hold',
          active: call.isOnHold,
          onTap: () => widget.sipService.toggleHold(call.id),
        ),
        _CallActionButton(
          icon: Icons.phone_forwarded_rounded,
          label: 'Transfer',
          onTap: () => _showTransferDialog(call, allCalls),
        ),
        _CallActionButton(
          icon: Icons.add_call,
          label: 'Add Call',
          onTap: () => _showAddCallDialog(),
        ),
      ],
    );
  }

  Widget _buildConferenceRow() {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: <Widget>[
          OutlinedButton.icon(
            onPressed: () => widget.sipService.swapCalls(),
            icon: const Icon(Icons.swap_calls_rounded, size: 18),
            label: const Text('Swap'),
          ),
          ElevatedButton.icon(
            onPressed: () => widget.sipService.mergeConference(),
            style: ElevatedButton.styleFrom(
              backgroundColor: ZoiperTheme.accentGreen,
            ),
            icon: const Icon(Icons.groups_rounded, size: 18),
            label: const Text('Merge Conf'),
          ),
          OutlinedButton.icon(
            onPressed: () => widget.sipService.attendedTransfer(),
            icon: const Icon(Icons.call_merge_rounded, size: 18),
            label: const Text('Attended Xfer'),
          ),
        ],
      ),
    );
  }

  Widget _buildDtmfPad(ActiveCallSession call) {
    const List<String> keys = <String>[
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
      '*',
      '0',
      '#',
    ];
    return Column(
      children: <Widget>[
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: keys.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 12,
            childAspectRatio: 1.7,
          ),
          itemBuilder: (BuildContext context, int index) {
            final String key = keys[index];
            return OutlinedButton(
              onPressed: () => widget.sipService.sendDtmf(call.id, key),
              style: OutlinedButton.styleFrom(
                enableFeedback: false,
                backgroundColor: ZoiperTheme.bgCard,
                side: const BorderSide(color: ZoiperTheme.borderSubtle),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                key,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: ZoiperTheme.textPrimary,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: () => setState(() => _showDtmf = false),
          child: const Text('Hide Keypad'),
        ),
      ],
    );
  }

  Future<void> _showTransferDialog(
    ActiveCallSession call,
    List<ActiveCallSession> allCalls,
  ) async {
    final TextEditingController ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: ZoiperTheme.bgSurface,
        title: const Text('Transfer Call'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: ctrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Target extension or number',
                hintText: 'e.g. 102',
              ),
            ),
            if (allCalls.length >= 2) ...<Widget>[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  widget.sipService.attendedTransfer();
                },
                icon: const Icon(Icons.call_merge_rounded),
                label: const Text('Attended Transfer (Connect 2 Calls)'),
              ),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              widget.sipService.blindTransfer(call.id, ctrl.text);
              Navigator.pop(ctx);
            },
            child: const Text('Blind Transfer'),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddCallDialog() async {
    final TextEditingController ctrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: ZoiperTheme.bgSurface,
        title: const Text('Add 2nd Call'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Extension or phone number',
            hintText: 'e.g. 102',
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final String target = ctrl.text.trim();
              Navigator.pop(ctx);
              if (target.isNotEmpty) {
                widget.sipService.makeCall(target);
              }
            },
            child: const Text('Call'),
          ),
        ],
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  const _CallActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? ZoiperTheme.brand.withOpacity(0.22) : ZoiperTheme.bgCard,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active ? ZoiperTheme.brand : ZoiperTheme.borderSubtle,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                icon,
                size: 26,
                color: active ? ZoiperTheme.brand : ZoiperTheme.textPrimary,
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: active ? ZoiperTheme.brand : ZoiperTheme.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
