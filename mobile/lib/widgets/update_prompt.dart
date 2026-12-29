import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_update.dart';
import '../core/dates.dart';
import '../core/incoming.dart';
import '../state/device_prefs.dart';

/// Offers a newer version of the app, at most once a day (or right away from Settings → About when
/// [manual]). "Download" opens the APK from GitHub Releases; Android installs it over this one, so
/// nothing is lost. "Later" doesn't offer that version again for 3 days.
Future<void> offerUpdate(BuildContext context, WidgetRef ref, {bool manual = false}) async {
  final prefs = ref.read(devicePrefsProvider);
  final today = todayIst();
  if (!manual && (appVersion.isEmpty || prefs.updateCheckedOn == today)) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final update = await checkForUpdate();
  await ref.read(devicePrefsProvider.notifier).update((p) => p.copyWith(updateCheckedOn: today));
  if (!context.mounted) return;
  if (update == null) {
    if (manual) {
      messenger?.showSnackBar(SnackBar(
          content: Text(appVersion.isEmpty
              ? 'This is a development build, so there is nothing to compare.'
              : "You're on the latest version ($appVersion). If you're offline, try again later.")));
    }
    return;
  }
  if (!manual && prefs.snoozedVersion == update.version && today.compareTo(prefs.snoozedUntil) <= 0) return;
  final download = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Update available'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Fifty30 ${update.version} is out. You have $appVersion.',
                style: const TextStyle(fontWeight: FontWeight.w600)),
            if (update.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(update.notes.length > 800 ? '${update.notes.substring(0, 800)}…' : update.notes),
            ],
            const SizedBox(height: 12),
            const Text(
              'It installs over this version, and everything stays: your data is on your account. Android may ask '
              'you to allow installing from your browser the first time.',
              style: TextStyle(fontSize: 13),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Later')),
        FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Download')),
      ],
    ),
  );
  if (download == true) {
    await IncomingIntents.instance.openUrl(update.downloadUrl);
  } else {
    await ref.read(devicePrefsProvider.notifier).update(
        (p) => p.copyWith(snoozedVersion: update.version, snoozedUntil: addDays(today, 3)));
  }
}
