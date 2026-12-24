import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/theme.dart';
import '../data/models.dart';

/// A goal was just reached: a short burst of confetti and a well done, like the website.
Future<void> showGoalReached(BuildContext context, Goal goal) {
  HapticFeedback.heavyImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black38,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (context, _, _) => _Celebration(goal: goal),
    transitionBuilder: (context, animation, _, child) => ScaleTransition(
      scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
      child: FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _Celebration extends StatefulWidget {
  const _Celebration({required this.goal});

  final Goal goal;

  @override
  State<_Celebration> createState() => _CelebrationState();
}

class _CelebrationState extends State<_Celebration> with SingleTickerProviderStateMixin {
  late final AnimationController _fall =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // No falling confetti when the phone asks for less motion.
    if (!MediaQuery.of(context).disableAnimations && !_fall.isAnimating && _fall.value == 0) _fall.forward();
  }

  @override
  void dispose() {
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final colors = [p.need, p.want, p.save, p.danger, p.text2];
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _fall,
              builder: (context, _) => CustomPaint(painter: _Confetti(_fall.value, colors)),
            ),
          ),
        ),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Material(
              color: p.surface,
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(color: p.saveSoft, shape: BoxShape.circle),
                      child: Icon(Icons.check_circle_outline, color: p.saveText, size: 40),
                    ),
                    const SizedBox(height: 10),
                    Semantics(
                      header: true,
                      child: Text('You reached ${widget.goal.name}!',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(height: 6),
                    Text('${formatPaiseShort(widget.goal.savedPaise)} saved. Well done.',
                        style: TextStyle(color: p.muted)),
                    const SizedBox(height: 18),
                    FilledButton(
                      autofocus: true,
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Nice!'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 28 pieces falling from the top, each at its own speed and spin; fixed, so every run looks alike.
class _Confetti extends CustomPainter {
  _Confetti(this.t, this.colors);

  final double t;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    if (t == 0) return;
    final paint = Paint();
    for (var i = 0; i < 28; i++) {
      final delay = (i % 7) * 0.04;
      final progress = ((t - delay) / (0.7 + (i * 53 % 30) / 100)).clamp(0.0, 1.0);
      if (progress == 0) continue;
      final x = size.width * ((i * 37) % 100) / 100 + math.sin(progress * math.pi * 2 + i) * 12;
      final y = -16 + (size.height + 32) * Curves.easeOut.transform(progress);
      paint.color = colors[i % colors.length].withValues(alpha: 1 - progress * 0.3);
      canvas
        ..save()
        ..translate(x, y)
        ..rotate((i * 47 % 360) * math.pi / 180 + progress * math.pi * 3)
        ..drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -6, 8, 12), const Radius.circular(2)), paint)
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_Confetti old) => old.t != t;
}
