import '../data/models.dart';

enum Tone { good, warn, bad }

/// What you can spend per day on needs and wants for the rest of the cycle, today included,
/// in whole rupees rounded down, so following it never overspends. 0 when nothing is left.
int dailyAllowancePaise(CycleReport report) {
  final left = report.needs.remainingPaise + report.wants.remainingPaise;
  final daysLeft = report.daysRemaining + 1;
  if (left <= 0) return 0;
  return left ~/ daysLeft ~/ 100 * 100;
}

/// The same pace pill as the website: over plan, ahead of an even pace by more than 5%, on track.
({String label, Tone tone}) paceStatus(CycleReport report) {
  if (report.needs.overspent || report.wants.overspent) return (label: 'Over plan', tone: Tone.bad);
  final budget = report.needs.allocatedPaise + report.wants.allocatedPaise;
  final spent = report.needs.spentPaise + report.wants.spentPaise;
  final pace = report.daysTotal > 0 ? budget * report.daysElapsed / report.daysTotal : budget.toDouble();
  if (spent > pace * 1.05) return (label: 'Ahead of pace', tone: Tone.warn);
  return (label: 'On track', tone: Tone.good);
}

enum AlertLevel { near, reached }

/// 'near' from exactly 80% of a bucket's plan, 'reached' from 100%. Integer maths, like the server.
AlertLevel? alertLevel(int spentPaise, int allocatedPaise) {
  if (allocatedPaise <= 0) return spentPaise > 0 ? AlertLevel.reached : null;
  if (spentPaise >= allocatedPaise) return AlertLevel.reached;
  if (spentPaise * 100 >= allocatedPaise * 80) return AlertLevel.near;
  return null;
}

/// Whole percent of a part, for labels; 0 without a whole.
int percentOf(int part, int whole) => whole > 0 ? (part * 100 / whole).round() : 0;
