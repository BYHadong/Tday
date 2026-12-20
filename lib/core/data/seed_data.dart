import '../domain/domain.dart';
import '../utils/utils.dart';

/// Realistic Korean seed data matching Tday Figma screens.
abstract final class TdaySeedData {
  static DateTime _localTimeUtc(DateTime nowUtc, int hour, int minute) {
    final local = nowUtc.toLocal();
    return DateTime(local.year, local.month, local.day, hour, minute).toUtc();
  }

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
    Category(
      id: 'cat_etc',
      name: '기타',
      type: CategoryType.both,
      tone: TdayTone.lemon,
      iconName: 'label',
      isDefault: true,
    ),
    Category(
      id: 'cat_shopping',
      name: '쇼핑',
      type: CategoryType.expense,
      tone: TdayTone.pink,
      iconName: 'shopping',
      isDefault: true,
    ),
    Category(
      id: 'cat_medical',
      name: '의료·건강',
      type: CategoryType.both,
      tone: TdayTone.mint,
      iconName: 'medical',
      isDefault: true,
    ),
    Category(
      id: 'cat_leisure',
      name: '문화·여가',
      type: CategoryType.both,
      tone: TdayTone.lavender,
      iconName: 'leisure',
      isDefault: true,
    ),
  ];

  /// IDs of all demo/sample records created by [TdaySeedData].
  static const Set<String> demoEntityIds = {
    'act_1',
    'act_2',
    'act_3',
    'act_4',
    'pay_1',
    'pay_2',
    'pay_3',
    'sub_1',
    'sub_2',
    'bud_food',
    'bud_cafe',
    'todo_1',
    'todo_2',
    'todo_3',
    'hlog_1_1',
    'hlog_1_2',
    'hlog_1_3',
    'rt_weekend',
    'rt_focus',
    'notif_1',
    'notif_2',
    'res_dental_1',
    'rag_1',
    'rag_2',
    'rag_3',
  };

  static List<ActivityBlock> activities(DateTime nowUtc) => [
    ActivityBlock(
      id: 'act_1',
      title: '오전 스프린트 회의 및 설계',
      startUtc: _localTimeUtc(nowUtc, 9, 30),
      endUtc: _localTimeUtc(nowUtc, 12, 0),
      categoryId: 'cat_work',
      note: '핵심 도메인 모델 구조 확정',
      sourceVersion: SourceVersion.userEdited,
      updatedAtUtc: nowUtc,
    ),
    ActivityBlock(
      id: 'act_2',
      title: '점심 식사 및 산책',
      startUtc: _localTimeUtc(nowUtc, 12, 30),
      endUtc: _localTimeUtc(nowUtc, 13, 30),
      categoryId: 'cat_food',
      sourceVersion: SourceVersion.aiDraft,
      updatedAtUtc: nowUtc,
    ),
    ActivityBlock(
      id: 'act_3',
      title: 'Flutter 아키텍처 학습',
      startUtc: _localTimeUtc(nowUtc, 20, 0),
      endUtc: _localTimeUtc(nowUtc, 21, 30),
      categoryId: 'cat_study',
      sourceVersion: SourceVersion.manual,
      updatedAtUtc: nowUtc,
    ),
    ActivityBlock(
      id: 'act_4',
      title: '야간 수면',
      startUtc: _localTimeUtc(nowUtc, 23, 30),
      endUtc: _localTimeUtc(nowUtc, 23, 30).add(const Duration(hours: 7)),
      categoryId: 'cat_sleep',
      sourceVersion: SourceVersion.aiDraft,
      updatedAtUtc: nowUtc,
    ),
  ];

  static List<PaymentLog> payments(DateTime nowUtc) => [
    PaymentLog(
      id: 'pay_1',
      timestampUtc: _localTimeUtc(nowUtc, 12, 40),
      amount: 12500,
      merchant: '성수 김치찌개',
      categoryId: 'cat_food',
      activityBlockId: 'act_2',
      sourceVersion: SourceVersion.aiDraft,
    ),
    PaymentLog(
      id: 'pay_2',
      timestampUtc: _localTimeUtc(nowUtc, 13, 15),
      amount: 4800,
      merchant: '스타벅스 성수역점',
      categoryId: 'cat_cafe',
      sourceVersion: SourceVersion.userEdited,
    ),
    PaymentLog(
      id: 'pay_3',
      timestampUtc: _localTimeUtc(nowUtc, 18, 10),
      amount: 1500,
      merchant: '티머니 지하철',
      categoryId: 'cat_transport',
      lowConfidenceReview: true,
      sourceVersion: SourceVersion.aiDraft,
    ),
  ];

  static List<Subscription> subscriptions(DateTime nowUtc) {
    final local = nowUtc.toLocal();
    return [
      Subscription(
        id: 'sub_1',
        name: '유튜브 프리미엄',
        amount: 14900,
        billingDay: 15,
        categoryId: 'cat_sub',
        nextBillingDateUtc: DateTime(local.year, local.month, 15).toUtc(),
      ),
      Subscription(
        id: 'sub_2',
        name: '클라우드 백업 200GB',
        amount: 3300,
        billingDay: 22,
        categoryId: 'cat_sub',
        nextBillingDateUtc: DateTime(local.year, local.month, 22).toUtc(),
      ),
    ];
  }

  static List<Budget> budgets(DateTime nowUtc) {
    final local = nowUtc.toLocal();
    final monthKey =
        '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}';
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
    const TodoSchedule(
      id: 'todo_1',
      title: '물 2L 마시기',
      type: TodoType.habit,
      categoryId: 'cat_health',
      repeatRule: 'DAILY',
      targetUnit: '2L',
      isCompleted: true,
    ),
    TodoSchedule(
      id: 'todo_2',
      title: '주간 지출 내역 점검',
      type: TodoType.todo,
      dueAtUtc: _localTimeUtc(nowUtc, 18, 0),
      categoryId: 'cat_food',
    ),
    const TodoSchedule(
      id: 'todo_3',
      title: '저녁 러닝 30분',
      type: TodoType.habit,
      categoryId: 'cat_health',
      repeatRule: 'DAILY',
      targetUnit: '30분',
    ),
  ];

  static List<HabitLog> habitLogs(DateTime nowUtc) {
    final local = nowUtc.toLocal();
    return [
      for (var d = 1; d <= 3; d++)
        HabitLog(
          id: 'hlog_1_$d',
          todoScheduleId: 'todo_1',
          dateKey: formatDateKey(local.subtract(Duration(days: d))),
          completedAtUtc: nowUtc.subtract(Duration(days: d)),
        ),
    ];
  }

  static List<RoutineTemplate> routineTemplates() => const [
    RoutineTemplate(
      id: 'rt_weekend',
      title: '주말 휴식 루틴',
      categoryId: 'cat_food',
      defaultDurationMinutes: 90,
      preferredStartMinuteOfDay: 600,
      weekdays: [6, 7],
      blocks: [
        RoutineTemplateBlock(
          title: '브런치',
          categoryId: 'cat_food',
          startMinuteOfDay: 600,
          durationMinutes: 90,
        ),
        RoutineTemplateBlock(
          title: '산책',
          categoryId: 'cat_health',
          startMinuteOfDay: 840,
          durationMinutes: 120,
        ),
      ],
    ),
    RoutineTemplate(
      id: 'rt_focus',
      title: '평일 오전 집중 루틴',
      categoryId: 'cat_work',
      defaultDurationMinutes: 120,
      preferredStartMinuteOfDay: 540,
      weekdays: [1, 2, 3, 4, 5],
      blocks: [
        RoutineTemplateBlock(
          title: '딥워크 스프린트',
          categoryId: 'cat_work',
          startMinuteOfDay: 540,
          durationMinutes: 120,
        ),
      ],
    ),
  ];

  static List<RawNotificationItem> rawNotifications(DateTime nowUtc) => [
    RawNotificationItem(
      id: 'notif_1',
      packageName: 'com.kakaopay.app',
      title: '카카오페이 결제',
      body: '스타벅스 성수역점 4,800원 승인',
      receivedAtUtc: nowUtc.subtract(const Duration(minutes: 25)),
    ),
    RawNotificationItem(
      id: 'notif_2',
      packageName: 'com.kbcard.cxh.appcard',
      title: 'KB국민카드',
      body: '성수 김치찌개 12,500원 일시불',
      receivedAtUtc: nowUtc.subtract(const Duration(minutes: 50)),
    ),
  ];

  static List<PairedDevice> pairedDevices(DateTime nowUtc) => const [];

  static List<Reservation> reservations(DateTime nowUtc) {
    final local = nowUtc.toLocal();
    return [
      Reservation(
        id: 'res_dental_1',
        title: '치과 정기검진',
        placeName: '강남역 치과',
        scheduledAtUtc: DateTime.utc(local.year, local.month, local.day, 6, 0),
        sourceVersion: SourceVersion.aiDraft,
      ),
    ];
  }

  static List<RagChunk> ragChunks(DateTime nowUtc) {
    final key = formatDateKey(nowUtc.toLocal());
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
