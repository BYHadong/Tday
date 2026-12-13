import 'enums.dart';

/// Financial transaction stored in integer minor units (KRW has 0 decimals).
class PaymentLog {
  const PaymentLog({
    required this.id,
    required this.timestampUtc,
    required this.amount,
    this.currency = 'KRW',
    required this.merchant,
    required this.categoryId,
    this.activityBlockId,
    this.isCancelled = false,
    this.isRefund = false,
    this.refundedAmount = 0,
    this.isDutchPay = false,
    this.originalTotalAmount,
    this.myShareAmount,
    this.lowConfidenceReview = false,
    this.memo = '',
    this.sourceVersion = SourceVersion.manual,
    this.isDeleted = false,
  });

  final String id;
  final DateTime timestampUtc;
  final int amount;
  final String currency;
  final String merchant;
  final String categoryId;
  final String? activityBlockId;
  final bool isCancelled;
  final bool isRefund;
  final int refundedAmount;
  final bool isDutchPay;
  final int? originalTotalAmount;
  final int? myShareAmount;
  final bool lowConfidenceReview;
  final String memo;
  final SourceVersion sourceVersion;
  final bool isDeleted;

  /// Effective signed amount for daily/monthly totals (never negative).
  int get effectiveAmount {
    if (isDeleted || isCancelled) return 0;
    final base = myShareAmount ?? amount;
    final net = base - refundedAmount;
    return net < 0 ? 0 : (net > amount ? amount : net);
  }

  PaymentLog copyWith({
    String? id,
    DateTime? timestampUtc,
    int? amount,
    String? currency,
    String? merchant,
    String? categoryId,
    String? activityBlockId,
    bool? isCancelled,
    bool? isRefund,
    int? refundedAmount,
    bool? isDutchPay,
    int? originalTotalAmount,
    int? myShareAmount,
    bool? lowConfidenceReview,
    String? memo,
    SourceVersion? sourceVersion,
    bool? isDeleted,
  }) {
    return PaymentLog(
      id: id ?? this.id,
      timestampUtc: timestampUtc ?? this.timestampUtc,
      amount: amount ?? this.amount,
      currency: currency ?? this.currency,
      merchant: merchant ?? this.merchant,
      categoryId: categoryId ?? this.categoryId,
      activityBlockId: activityBlockId ?? this.activityBlockId,
      isCancelled: isCancelled ?? this.isCancelled,
      isRefund: isRefund ?? this.isRefund,
      refundedAmount: refundedAmount ?? this.refundedAmount,
      isDutchPay: isDutchPay ?? this.isDutchPay,
      originalTotalAmount: originalTotalAmount ?? this.originalTotalAmount,
      myShareAmount: myShareAmount ?? this.myShareAmount,
      lowConfidenceReview: lowConfidenceReview ?? this.lowConfidenceReview,
      memo: memo ?? this.memo,
      sourceVersion: sourceVersion ?? this.sourceVersion,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'timestampUtc': timestampUtc.toIso8601String(),
    'amount': amount,
    'currency': currency,
    'merchant': merchant,
    'categoryId': categoryId,
    'activityBlockId': activityBlockId,
    'isCancelled': isCancelled,
    'isRefund': isRefund,
    'refundedAmount': refundedAmount,
    'isDutchPay': isDutchPay,
    'originalTotalAmount': originalTotalAmount,
    'myShareAmount': myShareAmount,
    'lowConfidenceReview': lowConfidenceReview,
    'memo': memo,
    'sourceVersion': sourceVersion.name,
    'isDeleted': isDeleted,
  };

  factory PaymentLog.fromJson(Map<String, Object?> json) => PaymentLog(
    id: json['id'] as String,
    timestampUtc: DateTime.parse(json['timestampUtc'] as String),
    amount: json['amount'] as int,
    currency: json['currency'] as String? ?? 'KRW',
    merchant: json['merchant'] as String,
    categoryId: json['categoryId'] as String,
    activityBlockId: json['activityBlockId'] as String?,
    isCancelled: json['isCancelled'] as bool? ?? false,
    isRefund: json['isRefund'] as bool? ?? false,
    refundedAmount: json['refundedAmount'] as int? ?? 0,
    isDutchPay: json['isDutchPay'] as bool? ?? false,
    originalTotalAmount: json['originalTotalAmount'] as int?,
    myShareAmount: json['myShareAmount'] as int?,
    lowConfidenceReview: json['lowConfidenceReview'] as bool? ?? false,
    memo: json['memo'] as String? ?? '',
    sourceVersion: SourceVersion.values.byName(
      json['sourceVersion'] as String? ?? 'manual',
    ),
    isDeleted: json['isDeleted'] as bool? ?? false,
  );
}

/// Recurring subscription tracked in the ledger.
class Subscription {
  const Subscription({
    required this.id,
    required this.name,
    required this.amount,
    this.currency = 'KRW',
    required this.billingDay,
    required this.categoryId,
    this.isActive = true,
    required this.nextBillingDateUtc,
  });

  final String id;
  final String name;
  final int amount;
  final String currency;
  final int billingDay;
  final String categoryId;
  final bool isActive;
  final DateTime nextBillingDateUtc;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'amount': amount,
    'currency': currency,
    'billingDay': billingDay,
    'categoryId': categoryId,
    'isActive': isActive,
    'nextBillingDateUtc': nextBillingDateUtc.toIso8601String(),
  };

  factory Subscription.fromJson(Map<String, Object?> json) => Subscription(
    id: json['id'] as String,
    name: json['name'] as String,
    amount: json['amount'] as int,
    currency: json['currency'] as String? ?? 'KRW',
    billingDay: json['billingDay'] as int,
    categoryId: json['categoryId'] as String,
    isActive: json['isActive'] as bool? ?? true,
    nextBillingDateUtc: DateTime.parse(json['nextBillingDateUtc'] as String),
  );
}

/// Monthly spending limit for a category.
class Budget {
  const Budget({
    required this.id,
    required this.categoryId,
    required this.monthKey,
    required this.limitAmount,
    this.currency = 'KRW',
  });

  final String id;
  final String categoryId;
  final String monthKey;
  final int limitAmount;
  final String currency;

  Budget copyWith({
    String? id,
    String? categoryId,
    String? monthKey,
    int? limitAmount,
    String? currency,
  }) {
    return Budget(
      id: id ?? this.id,
      categoryId: categoryId ?? this.categoryId,
      monthKey: monthKey ?? this.monthKey,
      limitAmount: limitAmount ?? this.limitAmount,
      currency: currency ?? this.currency,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'categoryId': categoryId,
    'monthKey': monthKey,
    'limitAmount': limitAmount,
    'currency': currency,
  };

  factory Budget.fromJson(Map<String, Object?> json) => Budget(
    id: json['id'] as String,
    categoryId: json['categoryId'] as String,
    monthKey: json['monthKey'] as String,
    limitAmount: json['limitAmount'] as int,
    currency: json['currency'] as String? ?? 'KRW',
  );
}

/// Hierarchical category for time, expense, or both.
class Category {
  const Category({
    required this.id,
    required this.name,
    required this.type,
    this.parentCategoryId,
    required this.tone,
    this.iconName = 'label',
    this.isDefault = false,
  });

  final String id;
  final String name;
  final CategoryType type;
  final String? parentCategoryId;
  final TdayTone tone;
  final String iconName;
  final bool isDefault;

  Category copyWith({
    String? id,
    String? name,
    CategoryType? type,
    String? parentCategoryId,
    TdayTone? tone,
    String? iconName,
    bool? isDefault,
  }) {
    return Category(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      parentCategoryId: parentCategoryId ?? this.parentCategoryId,
      tone: tone ?? this.tone,
      iconName: iconName ?? this.iconName,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'type': type.name,
    'parentCategoryId': parentCategoryId,
    'tone': tone.name,
    'iconName': iconName,
    'isDefault': isDefault,
  };

  factory Category.fromJson(Map<String, Object?> json) => Category(
    id: json['id'] as String,
    name: json['name'] as String,
    type: CategoryType.values.byName(json['type'] as String),
    parentCategoryId: json['parentCategoryId'] as String?,
    tone: TdayTone.values.byName(json['tone'] as String),
    iconName: json['iconName'] as String? ?? 'label',
    isDefault: json['isDefault'] as bool? ?? false,
  );
}
