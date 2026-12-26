// The API's shapes the app uses. Money is always integer paise.

class Me {
  const Me({
    required this.id,
    required this.email,
    required this.name,
    required this.showName,
    required this.payDay,
    required this.openingBalancePaise,
    this.pendingPayDay,
    this.pendingPayDayFrom,
    this.demo = false,
  });

  factory Me.fromJson(Map<String, dynamic> json) => Me(
        id: json['id'] as String,
        email: json['email'] as String,
        name: json['name'] as String?,
        showName: json['showName'] as bool? ?? true,
        payDay: (json['payDay'] as num?)?.toInt(),
        openingBalancePaise: (json['openingBalancePaise'] as num?)?.toInt(),
        pendingPayDay: (json['pendingPayDay'] as num?)?.toInt(),
        pendingPayDayFrom: json['pendingPayDayFrom'] as String?,
        demo: json['demo'] as bool? ?? false,
      );

  final String id;
  final String email;
  final String? name;
  final bool showName;

  /// Null until setup is done.
  final int? payDay;
  final int? openingBalancePaise;

  /// A pay day change waiting for its first cycle (it waits one full cycle).
  final int? pendingPayDay;
  final String? pendingPayDayFrom;

  /// The shared, read-only demo account ("Try the demo").
  final bool demo;

  bool get isSetUp => payDay != null;
}

/// The budget splits the server accepts.
enum SplitPreset {
  balanced('BALANCED', 'Balanced', 'The classic 50/30/20 rule', 50, 30, 20),
  highRent('HIGH_RENT', 'High rent', 'More for rent and EMIs in a costly city', 60, 20, 20),
  saver('SAVER', 'Saver', 'Less on wants, more saved', 50, 20, 30),
  lowCost('LOW_COST', 'Low cost', 'Low fixed costs, like living with family', 40, 30, 30);

  const SplitPreset(this.apiName, this.label, this.description, this.needs, this.wants, this.savings);

  final String apiName;
  final String label;
  final String description;
  final int needs;
  final int wants;
  final int savings;

  String get ratio => '$needs/$wants/$savings';

  /// The preset a cycle uses, or null when its percentages match none (older data).
  static SplitPreset? of(Cycle cycle) {
    for (final s in values) {
      if (s.needs == cycle.needsPct && s.wants == cycle.wantsPct && s.savings == cycle.savingsPct) return s;
    }
    return null;
  }
}

enum BudgetType {
  need('NEED', 'Needs'),
  want('WANT', 'Wants'),
  investment('INVESTMENT', 'Investments');

  const BudgetType(this.apiName, this.label);

  final String apiName;
  final String label;

  static BudgetType parse(String value) => values.firstWhere((t) => t.apiName == value);

  static BudgetType? tryParse(Object? value) {
    for (final t in values) {
      if (t.apiName == value) return t;
    }
    return null;
  }
}

int _int(Object? value) => (value as num).toInt();

class Cycle {
  const Cycle({
    required this.periodStart,
    required this.periodEnd,
    required this.salaryPaise,
    required this.bonusPaise,
    required this.needsPaise,
    required this.wantsPaise,
    required this.savingsPaise,
    required this.needsPct,
    required this.wantsPct,
    required this.savingsPct,
    required this.salaryConfirmed,
  });

  factory Cycle.fromJson(Map<String, dynamic> json) => Cycle(
        periodStart: json['periodStart'] as String,
        periodEnd: json['periodEnd'] as String,
        salaryPaise: _int(json['salaryPaise']),
        bonusPaise: (json['bonusPaise'] as num?)?.toInt() ?? 0,
        needsPaise: _int(json['needsPaise']),
        wantsPaise: _int(json['wantsPaise']),
        savingsPaise: _int(json['savingsPaise']),
        needsPct: _int(json['needsPct']),
        wantsPct: _int(json['wantsPct']),
        savingsPct: _int(json['savingsPct']),
        salaryConfirmed: json['salaryConfirmed'] as bool? ?? true,
      );

  final String periodStart;
  final String periodEnd;
  final int salaryPaise;
  final int bonusPaise;
  final int needsPaise;
  final int wantsPaise;
  final int savingsPaise;
  final int needsPct;
  final int wantsPct;
  final int savingsPct;

  /// False until "Did your salary change?" is answered for this cycle.
  final bool salaryConfirmed;

  int get incomePaise => salaryPaise + bonusPaise;
}

class BudgetLine {
  const BudgetLine({required this.allocatedPaise, required this.spentPaise, required this.remainingPaise, required this.overspent});

  factory BudgetLine.fromJson(Map<String, dynamic> json) => BudgetLine(
        allocatedPaise: _int(json['allocatedPaise']),
        spentPaise: _int(json['spentPaise']),
        remainingPaise: _int(json['remainingPaise']),
        overspent: json['overspent'] as bool? ?? false,
      );

  final int allocatedPaise;
  final int spentPaise;

  /// Negative when overspent.
  final int remainingPaise;
  final bool overspent;
}

class CycleReport {
  const CycleReport({
    required this.cycle,
    required this.daysTotal,
    required this.daysElapsed,
    required this.daysRemaining,
    required this.needs,
    required this.wants,
    required this.plannedSavingsPaise,
    required this.savedPaise,
    required this.investedPaise,
    required this.expenseCount,
    this.categories = const [],
    this.daily = const [],
  });

  factory CycleReport.fromJson(Map<String, dynamic> json) {
    final days = json['days'] as Map<String, dynamic>;
    final savings = json['savings'] as Map<String, dynamic>;
    return CycleReport(
      cycle: Cycle.fromJson(json['cycle'] as Map<String, dynamic>),
      daysTotal: _int(days['total']),
      daysElapsed: _int(days['elapsed']),
      daysRemaining: _int(days['remaining']),
      needs: BudgetLine.fromJson(json['needs'] as Map<String, dynamic>),
      wants: BudgetLine.fromJson(json['wants'] as Map<String, dynamic>),
      plannedSavingsPaise: _int(savings['plannedPaise']),
      savedPaise: _int(savings['savedPaise']),
      investedPaise: _int(savings['investedPaise']),
      expenseCount: _int(json['expenseCount']),
      categories: [
        for (final c in (json['categories'] as List<dynamic>? ?? const []))
          CategorySpend.fromJson(c as Map<String, dynamic>),
      ],
      daily: [
        for (final d in (json['daily'] as List<dynamic>? ?? const []))
          DailySpend.fromJson(d as Map<String, dynamic>),
      ],
    );
  }

  final Cycle cycle;
  final int daysTotal;
  final int daysElapsed;

  /// Days after today in this cycle.
  final int daysRemaining;
  final BudgetLine needs;
  final BudgetLine wants;
  final int plannedSavingsPaise;

  /// Income minus needs and wants spent; negative is a deficit.
  final int savedPaise;
  final int investedPaise;
  final int expenseCount;

  /// Spending per category in this cycle, biggest first ("Other" once per type it was logged as).
  final List<CategorySpend> categories;

  /// One row per day and type with something logged, oldest first.
  final List<DailySpend> daily;
}

class DailySpend {
  const DailySpend({required this.date, required this.type, required this.spentPaise});

  factory DailySpend.fromJson(Map<String, dynamic> json) => DailySpend(
        date: json['date'] as String,
        type: BudgetType.parse(json['type'] as String),
        spentPaise: _int(json['spentPaise']),
      );

  final String date;
  final BudgetType type;
  final int spentPaise;
}

/// Spending in one category in one cycle (cycles are known by their first day).
class CycleCategorySpend {
  const CycleCategorySpend({
    required this.periodStart,
    required this.categoryId,
    required this.name,
    required this.archived,
    required this.type,
    required this.spentPaise,
  });

  factory CycleCategorySpend.fromJson(Map<String, dynamic> json) => CycleCategorySpend(
        periodStart: json['periodStart'] as String,
        categoryId: json['categoryId'] as String,
        name: json['name'] as String,
        archived: json['archived'] as bool? ?? false,
        type: BudgetType.parse(json['type'] as String),
        spentPaise: _int(json['spentPaise']),
      );

  final String periodStart;
  final String categoryId;
  final String name;
  final bool archived;
  final BudgetType type;
  final int spentPaise;
}

/// Cycles (oldest first) and the spending per category in each.
class CategoryTrendsData {
  const CategoryTrendsData({required this.cycles, required this.rows});

  factory CategoryTrendsData.fromJson(Map<String, dynamic> json) => CategoryTrendsData(
        cycles: [for (final c in json['cycles'] as List<dynamic>) Cycle.fromJson(c as Map<String, dynamic>)],
        rows: [for (final r in json['rows'] as List<dynamic>) CycleCategorySpend.fromJson(r as Map<String, dynamic>)],
      );

  final List<Cycle> cycles;
  final List<CycleCategorySpend> rows;
}

/// The days from a Monday to today, the cycles overlapping them, and the daily totals.
class WeeklyData {
  const WeeklyData({required this.from, required this.to, required this.cycles, required this.daily});

  factory WeeklyData.fromJson(Map<String, dynamic> json) => WeeklyData(
        from: json['from'] as String,
        to: json['to'] as String,
        cycles: [for (final c in json['cycles'] as List<dynamic>) Cycle.fromJson(c as Map<String, dynamic>)],
        daily: [for (final d in json['daily'] as List<dynamic>) DailySpend.fromJson(d as Map<String, dynamic>)],
      );

  final String from;
  final String to;
  final List<Cycle> cycles;
  final List<DailySpend> daily;
}

class CategorySpend {
  const CategorySpend({
    required this.categoryId,
    required this.name,
    required this.archived,
    required this.type,
    required this.spentPaise,
    required this.expenseCount,
  });

  factory CategorySpend.fromJson(Map<String, dynamic> json) => CategorySpend(
        categoryId: json['categoryId'] as String,
        name: json['name'] as String,
        archived: json['archived'] as bool? ?? false,
        type: BudgetType.parse(json['type'] as String),
        spentPaise: _int(json['spentPaise']),
        expenseCount: _int(json['expenseCount']),
      );

  final String categoryId;
  final String name;
  final bool archived;
  final BudgetType type;
  final int spentPaise;
  final int expenseCount;
}

/// One past cycle's totals, for "Past cycles" and the overspend warning.
class CycleTotals {
  const CycleTotals({
    required this.cycle,
    required this.needsSpentPaise,
    required this.wantsSpentPaise,
    required this.investedPaise,
    required this.savedPaise,
    required this.expenseCount,
  });

  factory CycleTotals.fromJson(Map<String, dynamic> json) => CycleTotals(
        cycle: Cycle.fromJson(json['cycle'] as Map<String, dynamic>),
        needsSpentPaise: _int(json['needsSpentPaise']),
        wantsSpentPaise: _int(json['wantsSpentPaise']),
        investedPaise: _int(json['investedPaise']),
        savedPaise: _int(json['savedPaise']),
        expenseCount: (json['expenseCount'] as num?)?.toInt() ?? 0,
      );

  final Cycle cycle;
  final int needsSpentPaise;
  final int wantsSpentPaise;
  final int investedPaise;
  final int savedPaise;
  final int expenseCount;
}

class Category {
  const Category({
    required this.id,
    required this.name,
    required this.type,
    required this.archived,
    this.emoji,
    this.limitPaise,
  });

  factory Category.fromJson(Map<String, dynamic> json) => Category(
        id: json['id'] as String,
        name: json['name'] as String,
        type: BudgetType.tryParse(json['type']),
        archived: json['archived'] as bool? ?? false,
        emoji: json['emoji'] as String?,
        limitPaise: (json['limitPaise'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() =>
      {
        'id': id,
        'name': name,
        'type': type?.apiName,
        'archived': archived,
        'emoji': emoji,
        'limitPaise': limitPaise,
      };

  final String id;
  final String name;

  /// Null for "Other": the type is picked per expense.
  final BudgetType? type;
  final bool archived;

  /// The person's own emoji for it, shown in place of the type icon; null until they pick one.
  final String? emoji;

  /// A limit per pay cycle, alerted at 80% and 100%; null: none.
  final int? limitPaise;
}

/// How an expense was paid; optional on every expense.
enum PaymentMethod {
  upi('UPI', 'UPI'),
  card('CARD', 'Card'),
  cash('CASH', 'Cash'),
  bank('BANK', 'Bank transfer');

  const PaymentMethod(this.apiName, this.label);

  final String apiName;
  final String label;

  static PaymentMethod? tryParse(Object? value) => values.where((m) => m.apiName == value).firstOrNull;
}

class Expense {
  const Expense({
    required this.id,
    required this.categoryId,
    required this.type,
    required this.amountPaise,
    required this.expenseDate,
    required this.description,
    this.paymentMethod,
    this.sharedPaise = 0,
    this.accountId,
  });

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
        id: json['id'] as String,
        categoryId: json['categoryId'] as String,
        type: BudgetType.parse(json['type'] as String),
        amountPaise: _int(json['amountPaise']),
        expenseDate: json['expenseDate'] as String,
        description: json['description'] as String,
        paymentMethod: PaymentMethod.tryParse(json['paymentMethod']),
        sharedPaise: json['sharedPaise'] == null ? 0 : _int(json['sharedPaise']),
        accountId: json['accountId'] as String?,
      );

  final String id;
  final String categoryId;
  final BudgetType type;

  /// Your share when the expense is split ([sharedPaise] is what friends owe).
  final int amountPaise;
  final String expenseDate;
  final String description;
  final PaymentMethod? paymentMethod;
  final int sharedPaise;

  /// The account it came out of (net worth), if given.
  final String? accountId;
}

/// What Add expense sends. type only for a category without one (Other); clientId makes a retry
/// safe: the server stores one expense per clientId.
class NewExpense {
  const NewExpense({
    required this.amountPaise,
    required this.categoryId,
    required this.description,
    required this.expenseDate,
    this.type,
    this.paymentMethod,
    this.accountId,
  });

  factory NewExpense.fromJson(Map<String, dynamic> json) => NewExpense(
        amountPaise: _int(json['amountPaise']),
        categoryId: json['categoryId'] as String,
        description: json['description'] as String,
        expenseDate: json['expenseDate'] as String,
        type: BudgetType.tryParse(json['type']),
        paymentMethod: PaymentMethod.tryParse(json['paymentMethod']),
        accountId: json['accountId'] as String?,
      );

  final int amountPaise;
  final String categoryId;
  final String description;
  final String expenseDate;
  final BudgetType? type;

  /// The account it came out of (net worth). Optional; editing replaces it too.
  final String? accountId;

  /// Optional. Editing replaces it, so leaving it out clears it.
  final PaymentMethod? paymentMethod;

  Map<String, dynamic> toJson({String? clientId}) => {
        'amountPaise': amountPaise,
        'categoryId': categoryId,
        'description': description,
        'expenseDate': expenseDate,
        'type': ?type?.apiName,
        'paymentMethod': ?paymentMethod?.apiName,
        'accountId': ?accountId,
        'clientId': ?clientId,
      };
}

class ExpensePage {
  const ExpensePage({
    required this.items,
    required this.page,
    required this.totalPages,
    required this.totalItems,
    this.totalPaise = 0,
    this.dayTotals = const {},
  });

  factory ExpensePage.fromJson(Map<String, dynamic> json) => ExpensePage(
        items: [for (final item in json['items'] as List<dynamic>) Expense.fromJson(item as Map<String, dynamic>)],
        page: _int(json['page']),
        totalPages: _int(json['totalPages']),
        totalItems: _int(json['totalItems']),
        totalPaise: (json['totalPaise'] as num?)?.toInt() ?? 0,
        dayTotals: {
          for (final d in (json['dayTotals'] as List<dynamic>? ?? const []))
            (d as Map<String, dynamic>)['date'] as String: _int(d['totalPaise']),
        },
      );

  final List<Expense> items;
  final int page;
  final int totalPages;
  final int totalItems;

  /// Every match, not only this page.
  final int totalPaise;

  /// Per date on this page, counting matches on other pages too.
  final Map<String, int> dayTotals;
}

/// What the expense list shows. Null fields mean "any"; dates are YYYY-MM-DD, both included.
class ExpenseFilter {
  const ExpenseFilter({this.from, this.to, this.categoryId, this.type, this.query = ''});

  final String? from;
  final String? to;
  final String? categoryId;
  final BudgetType? type;

  /// Words in the description, any case.
  final String query;

  ExpenseFilter copyWith({
    String? Function()? from,
    String? Function()? to,
    String? Function()? categoryId,
    BudgetType? Function()? type,
    String? query,
  }) =>
      ExpenseFilter(
        from: from == null ? this.from : from(),
        to: to == null ? this.to : to(),
        categoryId: categoryId == null ? this.categoryId : categoryId(),
        type: type == null ? this.type : type(),
        query: query ?? this.query,
      );

  /// The query string of GET /api/expenses, without paging.
  String toQuery() {
    final q = query.trim();
    return [
      if (from != null) 'from=$from',
      if (to != null) 'to=$to',
      if (categoryId != null) 'categoryId=${Uri.encodeQueryComponent(categoryId!)}',
      if (type != null) 'type=${type!.apiName}',
      if (q.isNotEmpty) 'q=${Uri.encodeQueryComponent(q)}',
    ].join('&');
  }
}

enum Frequency {
  weekly('WEEKLY', 'Weekly'),
  monthly('MONTHLY', 'Monthly'),
  yearly('YEARLY', 'Yearly');

  const Frequency(this.apiName, this.label);

  final String apiName;
  final String label;

  /// A missing frequency is monthly, like on the server (older rules).
  static Frequency parse(Object? value) => values.firstWhere((f) => f.apiName == value, orElse: () => monthly);
}

/// When a recurring payment comes due: only the fields of its frequency are set.
class Schedule {
  const Schedule({required this.frequency, this.dayOfMonth, this.dayOfWeek, this.monthOfYear});

  final Frequency frequency;

  /// 1..31, for monthly and yearly.
  final int? dayOfMonth;

  /// 1 (Monday) .. 7 (Sunday), for weekly.
  final int? dayOfWeek;

  /// 1..12, for yearly.
  final int? monthOfYear;

  Map<String, dynamic> toJson() => {
        'frequency': frequency.apiName,
        'dayOfMonth': ?dayOfMonth,
        'dayOfWeek': ?dayOfWeek,
        'monthOfYear': ?monthOfYear,
      };
}

class RecurringExpense {
  const RecurringExpense({
    required this.id,
    required this.categoryId,
    required this.amountPaise,
    required this.description,
    required this.nextDueDate,
    required this.paused,
    required this.due,
    this.type,
    this.schedule = const Schedule(frequency: Frequency.monthly, dayOfMonth: 1),
  });

  factory RecurringExpense.fromJson(Map<String, dynamic> json) => RecurringExpense(
        id: json['id'] as String,
        categoryId: json['categoryId'] as String,
        type: BudgetType.tryParse(json['type']),
        amountPaise: _int(json['amountPaise']),
        description: json['description'] as String,
        nextDueDate: json['nextDueDate'] as String,
        paused: json['paused'] as bool? ?? false,
        due: json['due'] as bool? ?? false,
        schedule: Schedule(
          frequency: Frequency.parse(json['frequency']),
          dayOfMonth: (json['dayOfMonth'] as num?)?.toInt(),
          dayOfWeek: (json['dayOfWeek'] as num?)?.toInt(),
          monthOfYear: (json['monthOfYear'] as num?)?.toInt(),
        ),
      );

  final String id;
  final String categoryId;

  /// Only for a category without a type (Other).
  final BudgetType? type;
  final int amountPaise;
  final String description;
  final String nextDueDate;
  final bool paused;

  /// Waiting for Add or Skip.
  final bool due;
  final Schedule schedule;
}

/// What the recurring form sends; paused only when editing.
class RecurringInput {
  const RecurringInput({
    required this.categoryId,
    required this.amountPaise,
    required this.description,
    required this.schedule,
    this.type,
  });

  final String categoryId;
  final int amountPaise;
  final String description;
  final Schedule schedule;
  final BudgetType? type;

  Map<String, dynamic> toJson({bool? paused}) => {
        'categoryId': categoryId,
        'amountPaise': amountPaise,
        'description': description,
        'type': ?type?.apiName,
        ...schedule.toJson(),
        'paused': ?paused,
      };
}

/// One expense read out of text by Smart add, to check before saving. categoryId is null when no
/// category could be guessed.
class SmartAddDraft {
  const SmartAddDraft({
    required this.amountPaise,
    required this.description,
    required this.expenseDate,
    required this.categoryId,
    required this.usedAi,
    this.alternativeAmountPaise,
    this.paymentMethod,
  });

  factory SmartAddDraft.fromJson(Map<String, dynamic> json) => SmartAddDraft(
        paymentMethod: PaymentMethod.tryParse(json['paymentMethod']),
        amountPaise: _int(json['amountPaise']),
        description: json['description'] as String,
        expenseDate: json['expenseDate'] as String,
        categoryId: json['categoryId'] as String?,
        usedAi: json['usedAi'] as bool? ?? false,
        alternativeAmountPaise: json['alternativeAmountPaise'] == null ? null : _int(json['alternativeAmountPaise']),
      );

  final int amountPaise;
  final String description;
  final String expenseDate;
  final String? categoryId;
  final bool usedAi;

  /// Set for spoken text when "for" or "to" may have been heard as a digit ("254 groceries").
  final int? alternativeAmountPaise;

  /// When the text says how it was paid ("via UPI", "Card XX1234").
  final PaymentMethod? paymentMethod;
}

/// The drafts, or why there are none.
class SmartAddResult {
  const SmartAddResult({required this.drafts, this.message});

  factory SmartAddResult.fromJson(Map<String, dynamic> json) => SmartAddResult(
        drafts: [
          for (final d in (json['drafts'] as List<dynamic>? ?? const [])) SmartAddDraft.fromJson(d as Map<String, dynamic>),
        ],
        message: json['message'] as String?,
      );

  final List<SmartAddDraft> drafts;
  final String? message;
}

/// A payment that looks monthly (same description in 3+ months at about the same amount and day),
/// to offer as a recurring payment.
class RecurringSuggestion {
  const RecurringSuggestion({
    required this.description,
    required this.amountPaise,
    required this.categoryId,
    required this.type,
    required this.dayOfMonth,
    required this.timesSeen,
  });

  factory RecurringSuggestion.fromJson(Map<String, dynamic> json) => RecurringSuggestion(
        description: json['description'] as String,
        amountPaise: _int(json['amountPaise']),
        categoryId: json['categoryId'] as String,
        type: BudgetType.parse(json['type'] as String),
        dayOfMonth: _int(json['dayOfMonth']),
        timesSeen: _int(json['timesSeen']),
      );

  final String description;
  final int amountPaise;
  final String categoryId;
  final BudgetType type;
  final int dayOfMonth;
  final int timesSeen;
}

/// The last finished cycle in 2–3 plain lines. Fifty30 works out every number; [usedAi] means the
/// AI worded them. No cycle and no lines until a finished cycle has expenses.
class CycleSummary {
  const CycleSummary({required this.cycle, required this.lines, required this.usedAi});

  factory CycleSummary.fromJson(Map<String, dynamic> json) => CycleSummary(
        cycle: json['cycle'] == null ? null : Cycle.fromJson(json['cycle'] as Map<String, dynamic>),
        lines: [for (final l in (json['lines'] as List<dynamic>? ?? const [])) l as String],
        usedAi: json['usedAi'] as bool? ?? false,
      );

  final Cycle? cycle;
  final List<String> lines;
  final bool usedAi;
}

/// One row of an Ask Fifty30 breakdown: a category or a payee.
class AskPart {
  const AskPart({required this.label, required this.totalPaise});

  factory AskPart.fromJson(Map<String, dynamic> json) =>
      AskPart(label: json['label'] as String, totalPaise: _int(json['totalPaise']));

  final String label;
  final int totalPaise;
}

/// Ask Fifty30's answer, written by Fifty30 from its own totals (the AI only turned the question
/// into [filter]). Without an answer, [message] says why.
class AskResult {
  const AskResult({
    required this.answer,
    required this.message,
    required this.filter,
    required this.count,
    required this.breakdown,
  });

  factory AskResult.fromJson(Map<String, dynamic> json) {
    final f = json['filter'] as Map<String, dynamic>?;
    return AskResult(
      answer: json['answer'] as String?,
      message: json['message'] as String?,
      filter: f == null
          ? null
          : ExpenseFilter(
              from: f['from'] as String?,
              to: f['to'] as String?,
              categoryId: f['categoryId'] as String?,
              type: BudgetType.tryParse(f['type']),
              query: f['search'] as String? ?? '',
            ),
      count: _int(json['count'] ?? 0),
      breakdown: [
        for (final p in (json['breakdown'] as List<dynamic>? ?? const [])) AskPart.fromJson(p as Map<String, dynamic>),
      ],
    );
  }

  final String? answer;
  final String? message;
  final ExpenseFilter? filter;
  final int count;
  final List<AskPart> breakdown;
}

/// done: saved, or marked bought. dropped: given up for now, kept with its history to restore.
enum GoalStatus { active, done, pastDue, dropped }

/// One line of a goal's history: START (saved when it was made), ADD ("Put aside"), EDIT or
/// WITHDRAW (taken out, negative).
class GoalContribution {
  const GoalContribution({required this.amountPaise, required this.kind, required this.createdAt});

  factory GoalContribution.fromJson(Map<String, dynamic> json) => GoalContribution(
        amountPaise: _int(json['amountPaise']),
        kind: json['kind'] as String,
        createdAt: json['createdAt'] as String,
      );

  final int amountPaise;
  final String kind;

  /// ISO time; its first 10 characters are the date.
  final String createdAt;

  String get label => switch (kind) {
        'START' => 'Already saved',
        'EDIT' => 'Changed by hand',
        'WITHDRAW' => 'Taken out',
        _ => 'Put aside',
      };
}

/// Realistic on this income? Fits the savings plan, a stretch (some from wants), or out of reach.
enum GoalFit { fits, stretch, outOfReach }

/// Which goals get the savings plan first (then the sooner date).
enum GoalPriority {
  high('HIGH', 'High'),
  medium('MEDIUM', 'Medium'),
  low('LOW', 'Low');

  const GoalPriority(this.apiName, this.label);

  final String apiName;
  final String label;

  static GoalPriority parse(Object? value) => values.firstWhere((p) => p.apiName == value, orElse: () => medium);
}

/// Short or long term (within a year is short, unless the person chose).
enum GoalHorizon {
  short('SHORT', 'Short term'),
  long('LONG', 'Long term');

  const GoalHorizon(this.apiName, this.label);

  final String apiName;
  final String label;

  static GoalHorizon parse(Object? value) => value == 'LONG' ? long : short;
}

/// A saving goal with its plan: [perCyclePaise] is what to put aside each pay cycle from this one on.
class Goal {
  const Goal({
    required this.id,
    required this.name,
    required this.targetPaise,
    required this.savedPaise,
    required this.targetDate,
    required this.remainingPaise,
    required this.cyclesLeft,
    required this.perCyclePaise,
    required this.percent,
    required this.status,
    this.fit,
    this.incomePercent = 0,
    this.fromSavingsPaise = 0,
    this.realisticDate,
    this.realisticCycles = 0,
    this.priority = GoalPriority.medium,
    this.horizon = GoalHorizon.short,
    this.horizonChosen = false,
    this.plannedPaise,
    this.plannedDate,
    this.droppedAt,
    this.completedAt,
  });

  factory Goal.fromJson(Map<String, dynamic> json) => Goal(
        id: json['id'] as String,
        name: json['name'] as String,
        targetPaise: _int(json['targetPaise']),
        savedPaise: _int(json['savedPaise']),
        targetDate: json['targetDate'] as String,
        remainingPaise: _int(json['remainingPaise']),
        cyclesLeft: _int(json['cyclesLeft']),
        perCyclePaise: _int(json['perCyclePaise']),
        percent: _int(json['percent']),
        status: switch (json['status']) {
          'DONE' => GoalStatus.done,
          'PAST_DUE' => GoalStatus.pastDue,
          'DROPPED' => GoalStatus.dropped,
          _ => GoalStatus.active,
        },
        fit: switch (json['fit']) {
          'FITS' => GoalFit.fits,
          'STRETCH' => GoalFit.stretch,
          'OUT_OF_REACH' => GoalFit.outOfReach,
          _ => null,
        },
        incomePercent: json['incomePercent'] == null ? 0 : _int(json['incomePercent']),
        fromSavingsPaise: json['fromSavingsPaise'] == null ? 0 : _int(json['fromSavingsPaise']),
        realisticDate: json['realisticDate'] as String?,
        realisticCycles: json['realisticCycles'] == null ? 0 : _int(json['realisticCycles']),
        priority: GoalPriority.parse(json['priority']),
        horizon: GoalHorizon.parse(json['horizon']),
        horizonChosen: json['horizonChosen'] as bool? ?? false,
        plannedPaise: json['plannedPaise'] == null ? null : _int(json['plannedPaise']),
        plannedDate: json['plannedDate'] as String?,
        droppedAt: json['droppedAt'] as String?,
        completedAt: json['completedAt'] as String?,
      );

  final String id;
  final String name;
  final int targetPaise;
  final int savedPaise;
  final String targetDate;
  final int remainingPaise;
  final int cyclesLeft;
  final int perCyclePaise;
  final int percent;
  final GoalStatus status;

  /// Null once reached.
  final GoalFit? fit;

  /// [perCyclePaise] as a share of income.
  final int incomePercent;

  /// What the savings plan has left for it after goals due sooner.
  final int fromSavingsPaise;

  /// When it's reached putting the savings plan into goals in date order; null if 50+ years.
  final String? realisticDate;
  final int realisticCycles;
  final GoalPriority priority;
  final GoalHorizon horizon;
  final bool horizonChosen;

  /// What the person plans to put aside each cycle, and when that reaches the target.
  final int? plannedPaise;
  final String? plannedDate;

  /// When it was dropped or marked bought (ISO time); null otherwise.
  final String? droppedAt;
  final String? completedAt;

  /// Still being saved for: not reached, bought or dropped.
  bool get open => status == GoalStatus.active || status == GoalStatus.pastDue;
}

/// What the goal form sends. [targetDate] may be null when [plannedPaise] is given; a null
/// [horizon] follows the date.
class GoalInput {
  const GoalInput({
    required this.name,
    required this.targetPaise,
    required this.savedPaise,
    this.targetDate,
    this.priority = GoalPriority.medium,
    this.horizon,
    this.plannedPaise,
  });

  final String name;
  final int targetPaise;
  final int savedPaise;
  final String? targetDate;
  final GoalPriority priority;
  final GoalHorizon? horizon;
  final int? plannedPaise;

  Map<String, dynamic> toJson() => {
        'name': name,
        'targetPaise': targetPaise,
        'savedPaise': savedPaise,
        'targetDate': ?targetDate,
        'priority': priority.apiName,
        'horizon': ?horizon?.apiName,
        'plannedPaise': ?plannedPaise,
      };
}

/// Every goal, what they need together each pay cycle, the savings plan, and the average actually
/// saved in the last finished cycles (null before there are any).
class GoalsOverview {
  const GoalsOverview({
    required this.goals,
    required this.perCyclePaise,
    required this.plannedSavingsPaise,
    required this.averageSavedPaise,
    this.incomePaise = 0,
    this.wantsPlanPaise = 0,
  });

  factory GoalsOverview.fromJson(Map<String, dynamic> json) => GoalsOverview(
        goals: [for (final g in json['goals'] as List<dynamic>) Goal.fromJson(g as Map<String, dynamic>)],
        perCyclePaise: _int(json['perCyclePaise']),
        plannedSavingsPaise: _int(json['plannedSavingsPaise']),
        averageSavedPaise: json['averageSavedPaise'] == null ? null : _int(json['averageSavedPaise']),
        incomePaise: json['incomePaise'] == null ? 0 : _int(json['incomePaise']),
        wantsPlanPaise: json['wantsPlanPaise'] == null ? 0 : _int(json['wantsPlanPaise']),
      );

  final List<Goal> goals;
  final int perCyclePaise;
  final int plannedSavingsPaise;
  final int? averageSavedPaise;
  final int incomePaise;
  final int wantsPlanPaise;
}

/// A statement line from a CSV, with the category the server guessed and whether it's already logged.
class ImportGuess {
  const ImportGuess({
    required this.date,
    required this.description,
    required this.amountPaise,
    required this.categoryId,
    required this.type,
    required this.duplicate,
  });

  final String date;
  final String description;
  final int amountPaise;
  final String? categoryId;
  final BudgetType? type;
  final bool duplicate;

  factory ImportGuess.fromJson(Map<String, dynamic> json) => ImportGuess(
        date: json['date'] as String,
        description: json['description'] as String,
        amountPaise: (json['amountPaise'] as num).toInt(),
        categoryId: json['categoryId'] as String?,
        type: BudgetType.tryParse(json['type']),
        duplicate: json['duplicate'] as bool? ?? false,
      );
}

/// A friend (just a name) and what they owe you from split expenses.
class Friend {
  const Friend({required this.id, required this.name, required this.owedPaise});

  factory Friend.fromJson(Map<String, dynamic> json) => Friend(
        id: json['id'] as String,
        name: json['name'] as String,
        owedPaise: (json['owedPaise'] as num).toInt(),
      );

  final String id;
  final String name;
  final int owedPaise;
}

/// A line of a friend's history: their share of an expense, or money they paid back.
class FriendEntry {
  const FriendEntry({required this.paidBack, required this.date, required this.description, required this.amountPaise});

  factory FriendEntry.fromJson(Map<String, dynamic> json) => FriendEntry(
        paidBack: json['kind'] == 'PAID',
        date: json['date'] as String,
        description: json['description'] as String?,
        amountPaise: (json['amountPaise'] as num).toInt(),
      );

  final bool paidBack;
  final String date;
  final String? description;
  final int amountPaise;
}

/// An expense's split: the whole amount, your share and each friend's.
class ExpenseSplit {
  const ExpenseSplit({required this.totalPaise, required this.yourPaise, required this.shares});

  factory ExpenseSplit.fromJson(Map<String, dynamic> json) => ExpenseSplit(
        totalPaise: (json['totalPaise'] as num).toInt(),
        yourPaise: (json['yourPaise'] as num).toInt(),
        shares: {
          for (final s in json['shares'] as List<dynamic>)
            (s as Map<String, dynamic>)['friendId'] as String: (s['amountPaise'] as num).toInt(),
        },
      );

  final int totalPaise;
  final int yourPaise;

  /// Friend id to their share.
  final Map<String, int> shares;
}

/// What kind of account: something you have, or a card or loan you owe on.
enum AccountKind {
  bank('BANK', 'Bank account'),
  cash('CASH', 'Cash'),
  wallet('WALLET', 'UPI wallet'),
  investment('INVESTMENT', 'Investments'),
  gold('GOLD', 'Gold'),
  property('PROPERTY', 'Property or vehicle'),
  otherAsset('OTHER_ASSET', 'Something else you have'),
  creditCard('CREDIT_CARD', 'Credit card'),
  loan('LOAN', 'Loan'),
  otherLoan('OTHER_LOAN', 'Something else you owe');

  const AccountKind(this.apiName, this.label);

  final String apiName;
  final String label;

  bool get owed => this == creditCard || this == loan || this == otherLoan;

  static AccountKind parse(String value) => values.firstWhere((k) => k.apiName == value, orElse: () => otherAsset);
}

/// An account with today's balance: the last typed one, moved by expenses paid from it since.
class Account {
  const Account({
    required this.id,
    required this.name,
    required this.kind,
    required this.balancePaise,
    required this.typedPaise,
    required this.typedOn,
    required this.spentSincePaise,
  });

  factory Account.fromJson(Map<String, dynamic> json) => Account(
        id: json['id'] as String,
        name: json['name'] as String,
        kind: AccountKind.parse(json['kind'] as String),
        balancePaise: (json['balancePaise'] as num).toInt(),
        typedPaise: (json['typedPaise'] as num).toInt(),
        typedOn: json['typedOn'] as String,
        spentSincePaise: (json['spentSincePaise'] as num).toInt(),
      );

  final String id;
  final String name;
  final AccountKind kind;
  final int balancePaise;
  final int typedPaise;
  final String typedOn;
  final int spentSincePaise;
}

class NetWorth {
  const NetWorth({
    required this.netWorthPaise,
    required this.assetsPaise,
    required this.liabilitiesPaise,
    required this.friendsOwePaise,
    required this.accounts,
    required this.history,
  });

  factory NetWorth.fromJson(Map<String, dynamic> json) => NetWorth(
        netWorthPaise: (json['netWorthPaise'] as num).toInt(),
        assetsPaise: (json['assetsPaise'] as num).toInt(),
        liabilitiesPaise: (json['liabilitiesPaise'] as num).toInt(),
        friendsOwePaise: (json['friendsOwePaise'] as num).toInt(),
        accounts: [for (final a in json['accounts'] as List<dynamic>) Account.fromJson(a as Map<String, dynamic>)],
        history: [
          for (final h in json['history'] as List<dynamic>)
            (month: (h as Map<String, dynamic>)['month'] as String, netWorthPaise: (h['netWorthPaise'] as num).toInt()),
        ],
      );

  final int netWorthPaise;
  final int assetsPaise;
  final int liabilitiesPaise;
  final int friendsOwePaise;
  final List<Account> accounts;

  /// Month ("2026-07") by month, each account as it stood at the month's end.
  final List<({String month, int netWorthPaise})> history;
}
