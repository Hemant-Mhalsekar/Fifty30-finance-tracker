import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Fades its child in and lifts it a few pixels the first time it is shown, so a screen's cards
/// arrive softly instead of popping in. Skipped when the phone asks for fewer animations.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.child});

  final Widget child;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  late final Animation<double> _shown = CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shown,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _shown.value,
        child: Transform.translate(offset: Offset(0, 8 * (1 - _shown.value)), child: child),
      ),
    );
  }
}

/// Fills from 0 to 1 the first time it is shown, for bars and rings; at once with fewer animations.
class FillIn extends StatelessWidget {
  const FillIn({super.key, required this.builder});

  final Widget Function(BuildContext context, double t) builder;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: still ? 1.0 : 0.0, end: 1.0),
      duration: still ? Duration.zero : const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) => builder(context, t),
    );
  }
}

/// A bottom tab's page: a quick fade between tabs instead of a jump.
Page<void> tabPage({LocalKey? key, required Widget child}) => CustomTransitionPage<void>(
      key: key,
      child: child,
      transitionDuration: const Duration(milliseconds: 200),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: CurveTween(curve: Curves.easeOut).animate(animation), child: child),
    );
