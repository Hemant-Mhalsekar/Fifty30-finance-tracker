import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'app_card.dart';

/// A friendly empty page: one picture, one line, one action. The website's .empty-state.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.emoji,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
  });

  final String emoji;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      child: Column(
        children: [
          ExcludeSemantics(child: Text(emoji, style: const TextStyle(fontSize: 40))),
          const SizedBox(height: 10),
          Semantics(
            header: true,
            child: Text(title,
                textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
          ),
          const SizedBox(height: 6),
          Text(body, textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
          if (action != null) ...[
            const SizedBox(height: 16),
            FilledButton(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    );
  }
}
