import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../config.dart';
import '../../core/theme.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';
import 'notifications_card.dart';

/// The account and what is still only on the website.
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
        children: [
          Text('More', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(session.me.name ?? 'Your account', style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(session.me.email, style: TextStyle(color: p.muted)),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () => ref.read(sessionProvider.notifier).logout(),
                  icon: const Icon(Icons.logout),
                  label: const Text('Log out'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.tune),
                  title: const Text('Settings'),
                  subtitle: Text('Salary, split, bonus, pay day, look, account', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/settings'),
                ),
                ListTile(
                  leading: const Icon(Icons.bolt_outlined),
                  title: const Text('Catch payments'),
                  subtitle: Text('Add each UPI or card payment in one tap', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/catch-payments'),
                ),
                ListTile(
                  leading: const Icon(Icons.pie_chart_outline),
                  title: const Text('Budgets'),
                  subtitle: Text('Each bucket by category, past cycles', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/budgets'),
                ),
                ListTile(
                  leading: const Icon(Icons.savings_outlined),
                  title: const Text('Saving goals'),
                  subtitle: Text('What to put aside each cycle, with tips', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/goals'),
                ),
                ListTile(
                  leading: const Icon(Icons.event_repeat_outlined),
                  title: const Text('Recurring payments'),
                  subtitle: Text('Rent, SIPs, subscriptions', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/recurring'),
                ),
                ListTile(
                  leading: const Icon(Icons.subscriptions_outlined),
                  title: const Text('Subscriptions'),
                  subtitle: Text('What your recurring wants cost a year', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/subscriptions'),
                ),
                ListTile(
                  leading: const Icon(Icons.account_balance_outlined),
                  title: const Text('Net worth'),
                  subtitle: Text('What you have minus what you owe', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/net-worth'),
                ),
                ListTile(
                  leading: const Icon(Icons.group_outlined),
                  title: const Text('Friends and splits'),
                  subtitle: Text('Who owes you, and settling up', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/friends'),
                ),
                ListTile(
                  leading: const Icon(Icons.upload_file),
                  title: const Text('Import a statement'),
                  subtitle: Text('Add expenses from a bank or UPI CSV', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/import'),
                ),
                ListTile(
                  leading: const Icon(Icons.category_outlined),
                  title: const Text('Categories'),
                  subtitle: Text('Add, rename, archive', style: TextStyle(color: p.muted)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('/categories'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const NotificationsCard(),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Also on the web', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                  'The same account works in any browser, with bigger charts on a laptop.',
                  style: TextStyle(color: p.muted),
                ),
                const SizedBox(height: 8),
                SelectableText(apiBase, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
