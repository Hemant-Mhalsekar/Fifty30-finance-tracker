import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/incoming.dart';
import '../../core/theme.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';

/// "Catch payments automatically": why it matters, how to turn it on, and what it reads. The work is
/// done by PaymentNotificationListener (Android); this screen only explains it and checks it is on.
class CatchPaymentsScreen extends ConsumerStatefulWidget {
  const CatchPaymentsScreen({super.key});

  @override
  ConsumerState<CatchPaymentsScreen> createState() => _CatchPaymentsScreenState();
}

class _CatchPaymentsScreenState extends ConsumerState<CatchPaymentsScreen> with WidgetsBindingObserver {
  bool? _on;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from Android Settings: see whether it was turned on.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final on = await IncomingIntents.instance.listenerEnabled();
    if (mounted) setState(() => _on = on);
  }

  Future<void> _turnOn() async {
    // "Paid ₹450? Add it" is a notification: Android 13+ asks for those first.
    await ref.read(pushServiceProvider).allowNotifications();
    await IncomingIntents.instance.openListenerSettings();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final on = _on;

    Widget point(IconData icon, String title, String body) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 22, color: p.needText),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(body, style: TextStyle(color: p.text2)),
                  ],
                ),
              ),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Catch payments')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text('Never forget an expense', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              'A budget only works if every payment is in it. The ones you forget, a ₹40 chai, a ₹230 cab, '
              'are exactly the ones that add up. With this on, Fifty30 notices when you pay and asks:',
              style: TextStyle(color: p.text2),
            ),
            const SizedBox(height: 12),
            // What the question looks like.
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  CircleAvatar(radius: 16, backgroundColor: p.needSoft, child: Icon(Icons.payments_outlined, size: 18, color: p.needText)),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Paid ₹450 to Zomato?', style: TextStyle(fontWeight: FontWeight.w700)),
                        Text('Tap to add it to Fifty30.'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            point(Icons.touch_app_outlined, 'One tap instead of typing',
                'The amount, who you paid and the date are filled in. You check the category and save.'),
            point(Icons.local_fire_department_outlined, 'Keeps the habit alive',
                'Logging takes seconds right when you pay, so you never sit down at night to remember the day.'),
            point(Icons.shield_outlined, 'Private by design',
                'Only bank messages and UPI apps are looked at, and only payments going out. Everything else, your '
                'chats, OTPs, money coming in, is ignored on the spot. Nothing is saved or sent anywhere until you '
                'tap Add.'),
            const SizedBox(height: 12),
            AppCard(
              color: on == true ? p.saveSoft : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    on == null ? 'Checking…' : (on ? 'On: Fifty30 will ask after each payment.' : 'Off'),
                    style: TextStyle(fontWeight: FontWeight.w700, color: on == true ? p.saveText : null),
                  ),
                  const SizedBox(height: 10),
                  if (on != true) ...[
                    Text('How to turn it on', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(
                      '1. Tap the button below. Android opens "Notification access".\n'
                      '2. Turn on Fifty30 and confirm.\n'
                      '3. Greyed out? Android protects this for apps installed outside the Play Store: open '
                      'Settings → Apps → Fifty30 → ⋮ (top right) → Allow restricted settings, then try again.',
                      style: TextStyle(color: p.text2, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _turnOn, child: const Text('Turn on')),
                  ] else
                    OutlinedButton(
                      onPressed: IncomingIntents.instance.openListenerSettings,
                      child: const Text('Turn off in Android settings'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Works with SMS from any bank, and with Google Pay, PhonePe, Paytm, BHIM, Amazon Pay, CRED, MobiKwik and '
              'super.money. If a payment is missed, Smart add still takes a pasted message. On some phones '
              '(Xiaomi, Oppo, Vivo), also allow Fifty30 to run in the background in battery settings.',
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
