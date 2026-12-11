import '../domain/domain.dart';

/// Realistic Korean seed data matching Tday Figma screens.
abstract final class TdaySeedData {
  static List<Category> categories() => const [
    Category(
      id: 'cat_work',
      name: '업무',
      type: CategoryType.time,
      tone: TdayTone.sky,
      iconName: 'work',
      isDefault: true,
    ),
    Category(
      id: 'cat_study',
      name: '학습',
      type: CategoryType.time,
      tone: TdayTone.lavender,
      iconName: 'menu_book',
      isDefault: true,
    ),
    Category(
      id: 'cat_health',
      name: '운동',
      type: CategoryType.time,
      tone: TdayTone.mint,
      iconName: 'fitness_center',
      isDefault: true,
    ),
    Category(
      id: 'cat_sleep',
      name: '수면',
      type: CategoryType.time,
      tone: TdayTone.lavender,
      iconName: 'bedtime',
      isDefault: true,
    ),
    Category(
      id: 'cat_food',
      name: '식비',
      type: CategoryType.expense,
      tone: TdayTone.peach,
      iconName: 'restaurant',
      isDefault: true,
    ),
    Category(
      id: 'cat_cafe',
      name: '카페',
      type: CategoryType.expense,
      parentCategoryId: 'cat_food',
      tone: TdayTone.pink,
      iconName: 'local_cafe',
      isDefault: true,
    ),
    Category(
      id: 'cat_sub',
      name: '구독',
      type: CategoryType.expense,
      tone: TdayTone.lemon,
      iconName: 'autorenew',
      isDefault: true,
    ),
    Category(
      id: 'cat_transport',
      name: '교통',
      type: CategoryType.both,
      tone: TdayTone.coral,
      iconName: 'directions_transit',
      isDefault: true,
    ),
  ];

  static List<ActivityBlock> activities(DateTime nowUtc) {
    final day = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
    return [
      ActivityBlock(
        id: 'act_1',
        title: '오전 스프린트 회의 및 설계',
        startUtc: day.add(const Duration(hours: 0, minutes: 30)),
        endUtc: day.add(const Duration(hours: 3, minutes: 0)),
        categoryId: 'cat_work',
        note: '핵심 도메인 모델 구조 확정',
        sourceVersion: SourceVersion.userEdited,
        updatedAtUtc: nowUtc,
      ),
      ActivityBlock(
        id: 'act_2',
        title: '점심 식사 및 산책',
        startUtc: day.add(const Duration(hours: 3, minutes: 30)),
        endUtc: day.add(const Duration(hours: 4, minutes: 30)),
        categoryId: 'cat_food',
        sourceVersion: SourceVersion.aiDraft,
        updatedAtUtc: nowUtc,
      ),
      ActivityBlock(
        id: 'act_3',
        title: 'Flutter 아키텍처 학습',
        startUtc: day.add(const Duration(hours: 11, minutes: 0)),
        endUtc: day.add(const Duration(hours: 12, minutes: 30)),
        categoryId: 'cat_study',
        sourceVersion: SourceVersion.manual,
        updatedAtUtc: nowUtc,
      ),
      ActivityBlock(
        id: 'act_4',
        title: '야간 수면',
        startUtc: day.add(const Duration(hours: 14, minutes: 30)),
        endUtc: day.add(const Duration(hours: 22, minutes: 0)),
        categoryId: 'cat_sleep',
        sourceVersion: SourceVersion.aiDraft,
        updatedAtUtc: nowUtc,
      ),
    ];
  }

  static List<PaymentLog> payments(DateTime nowUtc) {
    final day = DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day);
    return [
      PaymentLog(
        id: 'pay_1',
        timestampUtc: day.add(const Duration(hours: 3, minutes: 40)),
        amount: 12500,
        merchant: '성수 김치찌개',
        categoryId: 'cat_food',
        activityBlockId: 'act_2',
        sourceVersion: SourceVersion.aiDraft,
      ),
      PaymentLog(
        id: 'pay_2',
        timestampUtc: day.add(const Duration(hours: 4, minutes: 15)),
        amount: 4800,
        merchant: '스타벅스 성수역점',
        categoryId: 'cat_cafe',
        sourceVersion: SourceVersion.userEdited,
      ),
      PaymentLog(
        id: 'pay_3',
        timestampUtc: day.add(const Duration(hours: 9, minutes: 10)),
        amount: 1500,
        merchant: '티머니 지하철',
        categoryId: 'cat_transport',
        lowConfidenceReview: true,
        sourceVersion: SourceVersion.aiDraft,
      ),
    ];
  }

  static List<Subscription> subscriptions(DateTime nowUtc) => [
    Subscription(
      id: 'sub_1',
      name: '유튜브 프리미엄',
      amount: 14900,
      billingDay: 15,
      categoryId: 'cat_sub',
      nextBillingDateUtc: DateTime.utc(nowUtc.year, nowUtc.month, 15),
    ),
    Subscription(
      id: 'sub_2',
      name: '클라우드 백업 200GB',
      amount: 3300,
      billingDay: 22,
      categoryId: 'cat_sub',
      nextBillingDateUtc: DateTime.utc(nowUtc.year, nowUtc.month, 22),
    ),
  ];

  static List<Budget> budgets(DateTime nowUtc) {
    final monthKey =
        '${nowUtc.year.toString().padLeft(4, '0')}-${nowUtc.month.toString().padLeft(2, '0')}';
    return [
      Budget(
        id: 'bud_food',
        categoryId: 'cat_food',
        monthKey: monthKey,
        limitAmount: 450000,
      ),
      Budget(
        id: 'bud_cafe',
        categoryId: 'cat_cafe',
        monthKey: monthKey,
        limitAmount: 120000,
      ),
    ];
  }

  static List<TodoSchedule> todos(DateTime nowUtc) => [
    TodoSchedule(
      id: 'todo_1',
      title: '물 2L 마시기',
      type: TodoType.habit,
      categoryId: 'cat_health',
      repeatRule: 'DAILY',
      isCompleted: true,
    ),
    TodoSchedule(
      id: 'todo_2',
      title: '주간 지출 내역 점검',
      type: TodoType.todo,
      dueAtUtc: nowUtc.add(const Duration(hours: 6)),
      categoryId: 'cat_food',
    ),
    TodoSchedule(
      id: 'todo_3',
      title: '저녁 러닝 30분',
      type: TodoType.schedule,
      dueAtUtc: nowUtc.add(const Duration(hours: 9)),
      categoryId: 'cat_health',
    ),
  ];

  static List<PairedDevice> pairedDevices(DateTime nowUtc) => [
    PairedDevice(
      id: 'dev_pc',
      name: '내 Windows 데스크톱',
      platform: 'windows',
      host: '192.168.0.14',
      port: 48200,
      lastSyncedAtUtc: nowUtc.subtract(const Duration(minutes: 12)),
      isConnected: true,
    ),
  ];

  static List<RagChunk> ragChunks(DateTime nowUtc) {
    final key =
        '${nowUtc.year.toString().padLeft(4, '0')}-${nowUtc.month.toString().padLeft(2, '0')}-${nowUtc.day.toString().padLeft(2, '0')}';
    return [
      RagChunk(
        id: 'rag_1',
        sourceType: 'activity',
        sourceId: 'act_1',
        dateKey: key,
        text: '오전 스프린트 회의 및 설계 핵심 도메인 모델 구조 확정',
      ),
      RagChunk(
        id: 'rag_2',
        sourceType: 'payment',
        sourceId: 'pay_1',
        dateKey: key,
        text: '성수 김치찌개 점심 식비 12500원',
      ),
      RagChunk(
        id: 'rag_3',
        sourceType: 'payment',
        sourceId: 'pay_2',
        dateKey: key,
        text: '스타벅스 성수역점 카페 4800원',
      ),
    ];
  }
}
