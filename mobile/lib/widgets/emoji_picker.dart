import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// Common picks for money categories, like the website; any other emoji can be typed or pasted.
const _emojis = [
  '🏠', '🛒', '🍽️', '🍔', '☕', '🚗', '🚕', '⛽', '💡', '📱',
  '💊', '🏥', '🎬', '🎮', '🎵', '📚', '🎓', '✈️', '🏖️', '🎁',
  '👕', '💄', '🐶', '👶', '🏋️', '💰', '📈', '🏦', '💳', '📦',
];

/// A grid of emoji to tap, a box for any other, and "No emoji". [value] null means none.
class EmojiPicker extends StatefulWidget {
  const EmojiPicker({super.key, required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  State<EmojiPicker> createState() => _EmojiPickerState();
}

class _EmojiPickerState extends State<EmojiPicker> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final e in _emojis)
              Semantics(
                button: true,
                selected: widget.value == e,
                label: e,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => widget.onChanged(widget.value == e ? null : e),
                  child: Container(
                    width: 48,
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: widget.value == e ? p.surface2 : null,
                      border: Border.all(color: widget.value == e ? p.border : Colors.transparent),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 24)),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _typed,
                maxLength: 16,
                decoration: fieldDecoration(context, 'Or paste one').copyWith(counterText: ''),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _typed.text.trim().isEmpty
                  ? null
                  : () {
                      widget.onChanged(_typed.text.trim());
                      _typed.clear();
                    },
              child: const Text('Use'),
            ),
          ],
        ),
        if (widget.value != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: () => widget.onChanged(null), child: const Text('No emoji')),
          ),
      ],
    );
  }
}
