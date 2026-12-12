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
}
