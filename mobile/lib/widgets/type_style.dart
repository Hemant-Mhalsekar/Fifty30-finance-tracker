import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/models.dart';

/// The colours and icon of a budget type, the same on every screen.
({Color color, Color soft, Color text, IconData icon}) typeStyle(BuildContext context, BudgetType type) {
  final p = Palette.of(context);
  return switch (type) {
    BudgetType.need => (color: p.need, soft: p.needSoft, text: p.needText, icon: Icons.home_outlined),
    BudgetType.want => (color: p.want, soft: p.wantSoft, text: p.wantText, icon: Icons.local_mall_outlined),
    BudgetType.investment => (color: p.save, soft: p.saveSoft, text: p.saveText, icon: Icons.trending_up),
  };
}
