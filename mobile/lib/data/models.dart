// The API's shapes the app uses. Money is always integer paise.

class Me {
  const Me({
    required this.id,
    required this.email,
    required this.name,
    required this.showName,
    required this.payDay,
    required this.openingBalancePaise,
  });

  factory Me.fromJson(Map<String, dynamic> json) => Me(
        id: json['id'] as String,
        email: json['email'] as String,
        name: json['name'] as String?,
        showName: json['showName'] as bool? ?? true,
        payDay: (json['payDay'] as num?)?.toInt(),
        openingBalancePaise: (json['openingBalancePaise'] as num?)?.toInt(),
      );

  final String id;
  final String email;
  final String? name;
  final bool showName;

  /// Null until setup is done.
  final int? payDay;
  final int? openingBalancePaise;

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
}
