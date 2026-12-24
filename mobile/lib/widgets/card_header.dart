import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

/// The one card header: a title, a short muted line under it, and one action or figure on the
/// right. The website's .card-head; use it for every new card so they all look alike.
class CardHeader extends StatelessWidget {
  const CardHeader({super.key, required this.title, this.subtitle, this.trailing, this.bottomGap = 10});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final double bottomGap;

  static const titleStyle = TextStyle(fontWeight: FontWeight.w700, fontSize: 16);

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: bottomGap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: titleStyle)),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: TextStyle(color: p.muted, fontSize: 13)),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    );
  }
}
