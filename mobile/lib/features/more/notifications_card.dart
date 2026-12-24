import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../notifications/push_service.dart';
import '../../state/data.dart';
import '../../state/providers.dart';
import '../../widgets/app_card.dart';

const _kinds = [
  ('recurringDue', 'Recurring payment due', 'In the morning on the day rent, a SIP or a bill is due.'),
  ('eveningReminder', 'Evening reminder', 'At about 9 pm, only if nothing was logged that day.'),
  ('budgetAlerts', 'Budget alerts', 'When needs, wants or a category with a limit reach 80% and 100%.'),
  ('cycleSummary', 'New cycle and weekly summary', 'On pay day, and a short summary on Sunday evening.'),
  ('goalMilestones', 'Goal milestones', 'When a goal is a quarter, half, three quarters and all saved.'),
];

const _hints = {
  PushState.unavailable: 'This phone cannot receive notifications (Google Play services are missing).',
  PushState.notSetUpOnServer: 'Notifications are not set up on the server yet.',
  PushState.blocked: 'Notifications are blocked for Fifty30. Allow them in Android Settings › Apps › Fifty30 › Notifications.',
  PushState.off: 'Turn on to get reminders on this phone.',
  PushState.on: 'On for this phone.',
};

/// This phone's switch, a test, and which kinds to get (saved for the account).
class NotificationsCard extends ConsumerStatefulWidget {
  const NotificationsCard({super.key});

  @override
  ConsumerState<NotificationsCard> createState() => _NotificationsCardState();
}

class _NotificationsCardState extends ConsumerState<NotificationsCard> {
  PushState? _device;
  Map<String, bool>? _kindsOn;
  bool _busy = false;
  String? _status;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final device = await ref.read(pushServiceProvider).state();
      final saved = await ref.read(apiClientProvider).get('/api/notifications/settings') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _device = device;
        _kindsOn = {for (final k in _kinds) k.$1: saved[k.$1] == true};
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggleDevice(bool on) => _run(() async {
        final push = ref.read(pushServiceProvider);
        if (on) {
          final state = await push.enable();
          setState(() {
            _device = state;
            if (state == PushState.on) _status = 'Notifications are on for this phone.';
          });
        } else {
          await push.disable();
          setState(() {
            _device = PushState.off;
            _status = 'Notifications are off for this phone.';
          });
        }
      });

  void _sendTest() => _run(() async {
        final result = await ref.read(pushServiceProvider).sendTest();
        setState(() => _status = 'Test sent to ${result['delivered']} of ${result['devices']} devices.');
      });

  void _toggleKind(String key, bool on) {
    final previous = _kindsOn!;
    final next = {...previous, key: on};
    setState(() => _kindsOn = next);
    _run(() async {
      try {
        await ref.read(apiClientProvider).put('/api/notifications/settings', next);
      } on ApiException {
        if (mounted) setState(() => _kindsOn = previous);
        rethrow;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final device = _device;
    final kinds = _kindsOn;
    final canToggle = device == PushState.on || device == PushState.off;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Notifications', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Notifications on this phone'),
            subtitle: Text(device == null ? 'Checking…' : _hints[device]!, style: TextStyle(color: p.muted)),
            value: device == PushState.on,
            onChanged: _busy || !canToggle ? null : _toggleDevice,
          ),
          if (device == PushState.on)
            OutlinedButton(onPressed: _busy ? null : _sendTest, child: const Text('Send a test')),
          if (kinds != null) ...[
            const SizedBox(height: 8),
            Text('Notify me about', style: TextStyle(color: p.muted, fontWeight: FontWeight.w600)),
            for (final k in _kinds)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(k.$2),
                subtitle: Text(k.$3, style: TextStyle(color: p.muted)),
                value: kinds[k.$1] ?? true,
                onChanged: _busy ? null : (on) => _toggleKind(k.$1, on),
              ),
          ],
          if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
          if (_status != null) ...[
            const SizedBox(height: 8),
            Text(_status!, style: TextStyle(color: p.success, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
    );
  }
}
