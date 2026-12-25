import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/data/data.dart';
import '../../../core/domain/domain.dart';
import '../../../core/navigation/navigation.dart';
import '../../../core/platform/cloud_backup/cloud_backup_scheduler.dart';
import '../../../core/platform/google/gmail_suggestion_service.dart';
import '../../../core/platform/google/google_sync_controller.dart';
import '../../../core/platform/oauth/oauth_session.dart';
import '../../../core/widgets/widgets.dart';
import '../../../theme/tday_theme.dart';
import '../../calendar/presentation/google_sync_bar.dart';
import '../../settings/data/llm_runtime_controller.dart';
import '../../settings/presentation/llm_byok_card.dart';
import '../../settings/presentation/llm_settings_cards.dart';
import '../data/integration_settings.dart';
import 'brand_service_icons.dart';
import 'integrations_cloud_backup_panel.dart';

/// Identifiers for all 8 integration cards shown in SCR-013.
enum IntegrationAppId {
  googleDrive,
  googleCalendar,
  googleTasks,
  gmail,
  oneDrive,
  microsoftTodo,
  geminiApi,
  localAi,
}

enum _DetailTab { manage, overview, permissions }

/// Image-7 style Integration App Detail view (`SCR-013` detail sub-view).
class IntegrationAppDetailView extends ConsumerStatefulWidget {
  const IntegrationAppDetailView({
    super.key,
    required this.appId,
    required this.googleAccount,
    required this.microsoftAccount,
    required this.settings,
    required this.isBusy,
    required this.onBack,
    required this.onToggleEnabled,
    required this.onDeleteApp,
    required this.onGrantMissingScopes,
    required this.onToggleByok,
  });

  final IntegrationAppId appId;
  final OAuthAccount? googleAccount;
  final OAuthAccount? microsoftAccount;
  final IntegrationSettings settings;
  final bool isBusy;
  final VoidCallback onBack;
  final ValueChanged<bool> onToggleEnabled;
  final VoidCallback onDeleteApp;
  final ValueChanged<Set<String>> onGrantMissingScopes;
  final ValueChanged<bool> onToggleByok;

  @override
  ConsumerState<IntegrationAppDetailView> createState() =>
      _IntegrationAppDetailViewState();
}

class _IntegrationAppDetailViewState
    extends ConsumerState<IntegrationAppDetailView> {
  _DetailTab _tab = _DetailTab.manage;
  List<GmailScheduleCandidate> _gmailCandidates = const [];
  bool _loadingGmail = false;
  String? _gmailError;

  _AppSpec get _spec => _appSpecFor(widget.appId);

  bool _hasLocalAccount() {
    return switch (widget.appId) {
      IntegrationAppId.googleDrive ||
      IntegrationAppId.googleCalendar ||
      IntegrationAppId.googleTasks ||
      IntegrationAppId.gmail => widget.googleAccount != null,
      IntegrationAppId.oneDrive ||
      IntegrationAppId.microsoftTodo => widget.microsoftAccount != null,
      IntegrationAppId.geminiApi || IntegrationAppId.localAi => true,
    };
  }

  bool _isEnabled(TdayStore store, LlmRuntimeState llmRuntime) {
    final flagEnabled = switch (widget.appId) {
      IntegrationAppId.googleDrive => widget.settings.googleDriveBackupEnabled,
      IntegrationAppId.googleCalendar => widget.settings.googleCalendarEnabled,
      IntegrationAppId.googleTasks => widget.settings.googleTasksEnabled,
      IntegrationAppId.gmail => widget.settings.gmailSuggestionsEnabled,
      IntegrationAppId.oneDrive => widget.settings.oneDriveBackupEnabled,
      IntegrationAppId.microsoftTodo => widget.microsoftAccount != null,
      IntegrationAppId.geminiApi => !store.llmConfig.isLocalOnly,
      IntegrationAppId.localAi =>
        llmRuntime.connection == OllamaConnection.connected,
    };
    return flagEnabled && _hasLocalAccount();
  }

  bool _isMissingScope() {
    return switch (widget.appId) {
      IntegrationAppId.googleDrive =>
        widget.settings.googleDriveBackupEnabled &&
            widget.googleAccount != null &&
            !OAuthScopes.hasAllScopes(
              widget.googleAccount!.grantedScopes,
              OAuthScopes.googleDrive,
            ),
      IntegrationAppId.googleCalendar =>
        widget.settings.googleCalendarEnabled &&
            widget.googleAccount != null &&
            !OAuthScopes.hasAllScopes(
              widget.googleAccount!.grantedScopes,
              OAuthScopes.googleCalendarEvents,
            ),
      IntegrationAppId.googleTasks =>
        widget.settings.googleTasksEnabled &&
            widget.googleAccount != null &&
            !OAuthScopes.hasAllScopes(
              widget.googleAccount!.grantedScopes,
              OAuthScopes.googleTasks,
            ),
      IntegrationAppId.gmail =>
        widget.settings.gmailSuggestionsEnabled &&
            widget.googleAccount != null &&
            !OAuthScopes.hasAllScopes(
              widget.googleAccount!.grantedScopes,
              OAuthScopes.gmailReadonly,
            ),
      _ => false,
    };
  }

  Set<String>? _requiredScopes() {
    return switch (widget.appId) {
      IntegrationAppId.googleDrive => OAuthScopes.googleDrive,
      IntegrationAppId.googleCalendar => OAuthScopes.googleCalendar,
      IntegrationAppId.googleTasks => OAuthScopes.googleTasks,
      IntegrationAppId.gmail => OAuthScopes.gmailReadonly,
      _ => null,
    };
  }

  Future<void> _fetchGmailCandidates() async {
    setState(() {
      _loadingGmail = true;
      _gmailError = null;
    });
    try {
      final store = ref.read(tdayStoreProvider);
      final list = await ref
          .read(gmailSuggestionServiceProvider)
          .fetchCandidates(processedMessageIds: store.processedGmailIds);
      if (!mounted) return;
      setState(() {
        _gmailCandidates = list;
        _loadingGmail = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _gmailError = '$e';
        _loadingGmail = false;
      });
    }
  }

  Future<void> _approveGmailCandidate(GmailScheduleCandidate c) async {
    final store = ref.read(tdayStoreProvider);
    final created = TodoSchedule(
      id: 'gmail_${c.messageId}',
      title: c.suggestedTitle,
      type: c.suggestedType,
      dueAtUtc: c.suggestedDueUtc,
      endAtUtc: c.suggestedType == TodoType.schedule
          ? c.suggestedDueUtc.add(const Duration(hours: 1))
          : null,
      notes: '${c.sender}\n${c.snippet}',
      updatedAtUtc: DateTime.now().toUtc(),
    );
    store.upsertSyncedTodoSchedule(created);
    store.markGmailProcessed(c.messageId);
    final syncEnabled = created.type == TodoType.schedule
        ? widget.settings.googleCalendarEnabled
        : widget.settings.googleTasksEnabled;
    await ref
        .read(googleSyncControllerProvider.notifier)
        .pushCreateOrUpdate(created, enabled: syncEnabled);
    if (!mounted) return;
    setState(() {
      _gmailCandidates = _gmailCandidates
          .where((e) => e.messageId != c.messageId)
          .toList();
    });
    showTdaySnackBar(context, message: '${c.suggestedTitle} 일정을 추가했습니다.');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final store = ref.watch(tdayStoreProvider);
    final llmRuntime = ref.watch(llmRuntimeProvider);
    final hasLocalAccount = _hasLocalAccount();
    final isEnabled = _isEnabled(store, llmRuntime);
    final missingScope = _isMissingScope();
    final spec = _spec;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TdaySpace.s24,
            TdaySpace.s16,
            TdaySpace.s24,
            TdaySpace.listBottom,
          ),
          children: [
            Row(
              children: [
                TextButton.icon(
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('계정 연동'),
                ),
                Text(
                  ' / ',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                Expanded(
                  child: Text(
                    spec.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                TdayBrandServiceBadge(kind: spec.brandKind, size: 48),
                const SizedBox(width: TdaySpace.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        spec.title,
                        style: tt.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        spec.subtitle,
                        style: tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: TdaySpace.s12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: TdaySpace.s12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: isEnabled
                        ? cs.secondaryContainer
                        : cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(TdayRadius.full),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isEnabled
                            ? Icons.check_rounded
                            : Icons.link_off_rounded,
                        size: 16,
                        color: isEnabled
                            ? cs.onSecondaryContainer
                            : cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        widget.appId == IntegrationAppId.localAi
                            ? switch (llmRuntime.connection) {
                                OllamaConnection.connected => '연결됨',
                                OllamaConnection.checking => '확인 중',
                                OllamaConnection.notRunning => 'Ollama 미실행',
                              }
                            : (!hasLocalAccount
                                  ? '미연결'
                                  : (isEnabled ? '연결됨' : '미연결')),
                        style: tt.labelMedium?.copyWith(
                          color: isEnabled
                              ? cs.onSecondaryContainer
                              : cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: TdaySpace.s4),
                PopupMenuButton<String>(
                  key: Key('detail_menu_${widget.appId.name}'),
                  tooltip: '${spec.title} 메뉴',
                  onSelected: (v) {
                    if (v == 'toggle') widget.onToggleEnabled(!isEnabled);
                    if (v == 'delete') widget.onDeleteApp();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'toggle',
                      child: Row(
                        children: [
                          Icon(
                            isEnabled
                                ? Icons.toggle_off_outlined
                                : Icons.toggle_on_outlined,
                            size: 18,
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          Text(
                            !hasLocalAccount
                                ? '계정 연결'
                                : (isEnabled ? '비연결' : '연결'),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: cs.error,
                          ),
                          const SizedBox(width: TdaySpace.s8),
                          Text('삭제', style: TextStyle(color: cs.error)),
                        ],
                      ),
                    ),
                  ],
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: TdaySpace.s24),
            Text(
              '연결 상태',
              style: tt.labelMedium?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: TdaySpace.s8),
            Card(
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TdayRadius.lg),
                side: BorderSide(color: cs.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TdaySpace.s16,
                  vertical: TdaySpace.s12,
                ),
                child: Row(
                  children: [
                    Icon(spec.connectionIcon, size: 22, color: cs.primary),
                    const SizedBox(width: TdaySpace.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            spec.connectionLabel,
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _connectionStatusText(store, isEnabled),
                            style: tt.bodySmall?.copyWith(
                              color: missingScope
                                  ? cs.error
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (missingScope && _requiredScopes() != null) ...[
                      TextButton(
                        onPressed: widget.isBusy
                            ? null
                            : () => widget.onGrantMissingScopes(
                                _requiredScopes()!,
                              ),
                        child: const Text('권한 허용'),
                      ),
                      const SizedBox(width: TdaySpace.s8),
                    ],
                    if (widget.appId != IntegrationAppId.localAi)
                      !hasLocalAccount
                          ? FilledButton(
                              onPressed: widget.isBusy
                                  ? null
                                  : () => widget.onToggleEnabled(true),
                              style: FilledButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    TdayRadius.full,
                                  ),
                                ),
                              ),
                              child: const Text('계정 연결'),
                            )
                          : OutlinedButton(
                              onPressed: widget.isBusy
                                  ? null
                                  : () => widget.onToggleEnabled(!isEnabled),
                              style: OutlinedButton.styleFrom(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    TdayRadius.full,
                                  ),
                                ),
                              ),
                              child: Text(isEnabled ? '비연결' : '연결'),
                            ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: TdaySpace.s24),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: TdayPillTabBar<_DetailTab>(
                items: const [
                  TdayPillTabItem(value: _DetailTab.manage, label: '설정 및 관리'),
                  TdayPillTabItem(value: _DetailTab.overview, label: '개요'),
                  TdayPillTabItem(
                    value: _DetailTab.permissions,
                    label: '권한 및 보안',
                  ),
                ],
                selected: _tab,
                onChanged: (next) => setState(() => _tab = next),
              ),
            ),
            const SizedBox(height: TdaySpace.s16),
            TdaySwipeTabView(
              selectedIndex: _tab.index,
              tabCount: _DetailTab.values.length,
              onSelectIndex: (idx) =>
                  setState(() => _tab = _DetailTab.values[idx]),
              child: KeyedSubtree(
                key: ValueKey('integration_detail_tab_${_tab.name}'),
                child: switch (_tab) {
                  _DetailTab.manage => _buildManageTab(
                    context,
                    store,
                    isEnabled,
                  ),
                  _DetailTab.overview => _buildOverviewTab(context, spec),
                  _DetailTab.permissions => _buildPermissionsTab(
                    context,
                    spec,
                    missingScope,
                  ),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _connectionStatusText(TdayStore store, bool isEnabled) {
    return switch (widget.appId) {
      IntegrationAppId.googleDrive ||
      IntegrationAppId.googleCalendar ||
      IntegrationAppId.googleTasks ||
      IntegrationAppId.gmail =>
        widget.googleAccount != null
            ? '${widget.googleAccount!.email} · ${isEnabled ? '연결됨' : '미연결'}'
            : '로그인 필요 · 이 기기에 Google 계정이 연결되지 않았습니다.',
      IntegrationAppId.oneDrive || IntegrationAppId.microsoftTodo =>
        widget.microsoftAccount != null
            ? '${widget.microsoftAccount!.email} · ${isEnabled ? '연결됨' : '미연결'}'
            : '로그인 필요 · 이 기기에 Microsoft 계정이 연결되지 않았습니다.',
      IntegrationAppId.geminiApi =>
        store.llmConfig.isLocalOnly
            ? '로컬 전용 모드 (클라우드 BYOK 비활성)'
            : 'BYOK 활성화 (${store.llmConfig.modelName})',
      IntegrationAppId.localAi => switch (ref
          .watch(llmRuntimeProvider)
          .connection) {
        OllamaConnection.connected =>
          'Ollama 연결됨 · 온디바이스 100% 로컬 추론 (${store.llmConfig.modelName})',
        OllamaConnection.checking => 'Ollama 런타임 연결 확인 중...',
        OllamaConnection.notRunning => 'Ollama 미실행 — ollama.com에서 설치 후 실행하세요.',
      },
    };
  }

  Widget _buildManageTab(
    BuildContext context,
    TdayStore store,
    bool isEnabled,
  ) {
    final syncState = ref.watch(googleSyncControllerProvider);
    final runtimeState = ref.watch(llmRuntimeProvider);

    return switch (widget.appId) {
      IntegrationAppId.googleDrive => IntegrationsCloudBackupPanel(
        target: CloudBackupTargetId.googleDrive,
        account: widget.googleAccount,
        onConnectTarget: () async => widget.onToggleEnabled(true),
      ),
      IntegrationAppId.oneDrive => IntegrationsCloudBackupPanel(
        target: CloudBackupTargetId.oneDrive,
        account: widget.microsoftAccount,
        onConnectTarget: () async => widget.onToggleEnabled(true),
      ),
      IntegrationAppId.googleCalendar => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.sync_rounded),
              title: const Text('Google 캘린더 동기화'),
              subtitle: Text(
                syncState.lastSyncedAtUtc != null
                    ? '마지막 동기화: ${syncState.lastSyncedAtUtc!.toLocal()}'
                    : '일정 및 프로필별 색상을 양방향 동기화합니다.',
              ),
              trailing: FilledButton.tonal(
                onPressed: syncState.isSyncing || !isEnabled
                    ? null
                    : () => ref
                          .read(googleSyncControllerProvider.notifier)
                          .syncAll(
                            calendarEnabled:
                                widget.settings.googleCalendarEnabled,
                            tasksEnabled: widget.settings.googleTasksEnabled,
                          ),
                child: const Text('지금 동기화'),
              ),
            ),
          ),
          const SizedBox(height: TdaySpace.s12),
          const GoogleSyncBar(initiallyExpanded: true),
        ],
      ),
      IntegrationAppId.googleTasks => Card(
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Row(
            children: [
              const Icon(Icons.task_alt_rounded),
              const SizedBox(width: TdaySpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '할 일 목록 양방향 동기화',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '현재 등록된 할 일 ${store.todos.where((t) => t.type == TodoType.todo).length}건',
                      style: Theme.of(context).textTheme.bodySmall?.tabular,
                    ),
                  ],
                ),
              ),
              FilledButton.tonal(
                onPressed: syncState.isSyncing || !isEnabled
                    ? null
                    : () => ref
                          .read(googleSyncControllerProvider.notifier)
                          .syncAll(
                            calendarEnabled:
                                widget.settings.googleCalendarEnabled,
                            tasksEnabled: widget.settings.googleTasksEnabled,
                          ),
                child: const Text('지금 동기화'),
              ),
            ],
          ),
        ),
      ),
      IntegrationAppId.gmail => Card(
        child: Padding(
          padding: const EdgeInsets.all(TdaySpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('최근 메일 일정 후보 추출'),
                        SizedBox(height: 2),
                        Text('최근 14일 이내 메일에서 예약·일정 후보를 읽기 전용으로 불러옵니다.'),
                      ],
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _loadingGmail || !isEnabled
                        ? null
                        : _fetchGmailCandidates,
                    child: _loadingGmail
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('후보 스캔'),
                  ),
                ],
              ),
              if (_gmailError != null) ...[
                const SizedBox(height: TdaySpace.s8),
                Text(
                  _gmailError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              if (_gmailCandidates.isNotEmpty) ...[
                const Divider(height: TdaySpace.s16),
                for (final c in _gmailCandidates)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.suggestedTitle),
                    subtitle: Text(c.sender),
                    trailing: TextButton(
                      onPressed: () => _approveGmailCandidate(c),
                      child: const Text('추가'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
      IntegrationAppId.microsoftTodo => Card(
        child: ListTile(
          leading: const Icon(Icons.check_box_outlined),
          title: const Text('Microsoft To Do 계정 연동'),
          subtitle: Text(
            widget.microsoftAccount != null
                ? '${widget.microsoftAccount!.email} 계정이 연결되어 있습니다.'
                : '상단의 연결 버튼을 눌러 Microsoft 계정을 연결하세요.',
          ),
        ),
      ),
      IntegrationAppId.geminiApi => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: SwitchListTile(
              title: const Text('클라우드 LLM (BYOK) 사용'),
              subtitle: const Text(
                '저사양 PC용 선택 옵션 — 활성화 시 외부 API 전송 동의가 필요합니다.',
              ),
              value: !store.llmConfig.isLocalOnly,
              onChanged: widget.onToggleByok,
            ),
          ),
          const SizedBox(height: TdaySpace.s12),
          const ByokCloudCard(),
        ],
      ),
      IntegrationAppId.localAi => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HardwareCard(state: runtimeState),
          const SizedBox(height: TdaySpace.s12),
          RuntimeCard(
            state: runtimeState,
            activeModel: store.llmConfig.modelName,
          ),
          const SizedBox(height: TdaySpace.s12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              onPressed: () => context.push(TdayRoute.llm),
              icon: const Icon(Icons.memory, size: 18),
              label: const Text('로컬 모델 설치 · 상세 설정'),
            ),
          ),
        ],
      ),
    };
  }

  Widget _buildOverviewTab(BuildContext context, _AppSpec spec) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${spec.title} · Tday 연동 개요',
              style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: TdaySpace.s8),
            Text(
              spec.overviewLead,
              style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: TdaySpace.s16),
            Text(
              '포함된 기능',
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: TdaySpace.s8),
            for (final bullet in spec.features)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: tt.bodyMedium),
                    Expanded(child: Text(bullet, style: tt.bodyMedium)),
                  ],
                ),
              ),
            const SizedBox(height: TdaySpace.s16),
            Text(
              '저장 및 동작 방식',
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: TdaySpace.s8),
            Text(spec.storageDetail, style: tt.bodyMedium),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionsTab(
    BuildContext context,
    _AppSpec spec,
    bool missingScope,
  ) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TdaySpace.s24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '접근 권한 및 프라이버시 경계',
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: TdaySpace.s8),
            Text(spec.permissionDetail, style: tt.bodyMedium),
            if (missingScope && _requiredScopes() != null) ...[
              const SizedBox(height: TdaySpace.s12),
              FilledButton.tonal(
                onPressed: () =>
                    widget.onGrantMissingScopes(_requiredScopes()!),
                child: const Text('누락된 권한 허용'),
              ),
            ],
            const Divider(height: TdaySpace.s24),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: widget.onDeleteApp,
                style: OutlinedButton.styleFrom(
                  foregroundColor: cs.error,
                  side: BorderSide(color: cs.error.withValues(alpha: 0.5)),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('연동 삭제 및 인증 초기화'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppSpec {
  const _AppSpec({
    required this.brandKind,
    required this.title,
    required this.subtitle,
    required this.connectionIcon,
    required this.connectionLabel,
    required this.overviewLead,
    required this.features,
    required this.storageDetail,
    required this.permissionDetail,
  });

  final BrandServiceKind brandKind;
  final String title;
  final String subtitle;
  final IconData connectionIcon;
  final String connectionLabel;
  final String overviewLead;
  final List<String> features;
  final String storageDetail;
  final String permissionDetail;
}

_AppSpec _appSpecFor(IntegrationAppId id) => switch (id) {
  IntegrationAppId.googleDrive => const _AppSpec(
    brandKind: BrandServiceKind.googleDrive,
    title: 'Google Drive',
    subtitle: '암호화 백업(.tdayenc) 자동 저장 및 2단계 복원',
    connectionIcon: Icons.cloud_done_outlined,
    connectionLabel: 'Google Drive OAuth (drive.file)',
    overviewLead:
        'Tday 로컬 데이터를 사용자 암호로 먼저 암호화한 뒤 내 Google Drive의 전용 폴더에 안전하게 백업합니다.',
    features: [
      'Google Drive 루트에 "Tday" 폴더(backups/media/audio_inbox)를 자동 확인 및 생성',
      '기기 내에서 AES 암호화된 .tdayenc 스냅샷 파일만 업로드',
      '보관 개수 초과 스냅샷 자동 정리 및 2단계 복호화 복원',
    ],
    storageDetail: '앱이 직접 Google Drive 루트에 "Tday" 폴더를 만들고 그 안에 .tdayenc 암호화 파일만 저장·조회·복원합니다.',
    permissionDetail: 'drive.file 최소 권한만 사용하므로 Tday가 직접 생성한 "Tday" 폴더 및 파일 외 다른 Drive 문서에는 접근하지 않습니다.',
  ),
  IntegrationAppId.googleCalendar => const _AppSpec(
    brandKind: BrandServiceKind.googleCalendar,
    title: 'Google Calendar',
    subtitle: '일정 양방향 동기화 및 캘린더 프로필별 색상 구분',
    connectionIcon: Icons.calendar_today_outlined,
    connectionLabel: 'Google Calendar API',
    overviewLead: 'Google 캘린더의 여러 프로필과 일정을 Tday 캘린더와 양방향으로 동기화합니다.',
    features: [
      '내 캘린더 및 구독 캘린더 프로필 선택·색상 구분',
      'Tday 내 일정 생성·수정 시 Google 캘린더 자동 반영',
    ],
    storageDetail: '동기화된 일정은 로컬 SQLite/JSON 저장소에 캐시되어 오프라인에서도 조회할 수 있습니다.',
    permissionDetail: 'calendar.readonly 및 calendar.events 권한만 사용합니다.',
  ),
  IntegrationAppId.googleTasks => const _AppSpec(
    brandKind: BrandServiceKind.googleTasks,
    title: 'Google Tasks',
    subtitle: '할 일 목록 실시간 양방향 동기화',
    connectionIcon: Icons.task_alt_rounded,
    connectionLabel: 'Google Tasks API',
    overviewLead: 'Google Tasks 할 일을 Tday 할 일·타임라인과 실시간으로 맞춥니다.',
    features: ['할 일 제목·마감일·완료 여부 양방향 동기화', '캘린더 할 일 패널에서 바로 일과 블록으로 전환'],
    storageDetail: '로컬 저장소에 동기화 토큰을 유지해 변경분만 효율적으로 반영합니다.',
    permissionDetail: 'tasks 권한 범위 내에서만 할 일 목록을 읽고 기록합니다.',
  ),
  IntegrationAppId.gmail => const _AppSpec(
    brandKind: BrandServiceKind.gmail,
    title: 'Gmail',
    subtitle: '최근 메일에서 일정 후보 자동 추출 (읽기 전용)',
    connectionIcon: Icons.mail_outline_rounded,
    connectionLabel: 'Gmail API (Read-only)',
    overviewLead: '최근 14일 이내 수신 메일에서 예약·일정 후보를 추출해 사용자가 승인한 항목만 추가합니다.',
    features: ['항공·숙소·예약·모임 메일 후보 자동 감지', '사용자가 직접 승인하기 전까지 캘린더에 자동 등록하지 않음'],
    storageDetail: '승인/무시한 메일 ID만 로컬에 기록하여 중복 제안을 방지합니다.',
    permissionDetail: 'gmail.readonly 읽기 전용 권한만 사용하며 메일 발송·수정 권한은 요구하지 않습니다.',
  ),
  IntegrationAppId.oneDrive => const _AppSpec(
    brandKind: BrandServiceKind.oneDrive,
    title: 'Microsoft OneDrive',
    subtitle: 'OneDrive 앱 전용 폴더 암호화 백업 및 복원',
    connectionIcon: Icons.cloud_outlined,
    connectionLabel: 'Microsoft Graph (Files.ReadWrite.AppFolder)',
    overviewLead: '암호화된 .tdayenc 백업 스냅샷을 OneDrive 앱 전용 폴더에 안전하게 보관합니다.',
    features: [
      'OneDrive AppFolder 격리 저장소에 .tdayenc 업로드',
      '자동 백업 주기·보관 개수 관리 및 2단계 복호화 복원',
    ],
    storageDetail: 'OneDrive의 개인 파일과 분리된 앱 전용 폴더에만 암호화 파일을 저장합니다.',
    permissionDetail: 'Files.ReadWrite.AppFolder 최소 권한만 사용합니다.',
  ),
  IntegrationAppId.microsoftTodo => const _AppSpec(
    brandKind: BrandServiceKind.microsoftTodo,
    title: 'Microsoft To Do',
    subtitle: 'Microsoft 계정 할 일 연동 (선택)',
    connectionIcon: Icons.check_box_outlined,
    connectionLabel: 'Microsoft OAuth',
    overviewLead: 'Microsoft 계정을 연결해 할 일과 클라우드 백업을 함께 관리합니다.',
    features: ['Microsoft PKCE OAuth 로그인 및 계정 상태 관리'],
    storageDetail: '인증 토큰은 기기 내 SecretStore에 암호화 보관됩니다.',
    permissionDetail: 'User.Read 및 선택된 Microsoft 범위만 사용합니다.',
  ),
  IntegrationAppId.geminiApi => const _AppSpec(
    brandKind: BrandServiceKind.gemini,
    title: 'Gemini API',
    subtitle: 'BYOK 클라우드 AI 추론 및 일정/지출 파싱',
    connectionIcon: Icons.auto_awesome_outlined,
    connectionLabel: 'BYOK (사용자 API 키 직접 입력)',
    overviewLead: '저사양 PC에서 로컬 LLM 대신 사용자 본인의 클라우드 API 키로 AI 추론을 실행합니다.',
    features: [
      'OpenAI / Gemini / Anthropic BYOK 키 연결 및 테스트',
      '언제든 로컬 전용 모드로 즉시 복귀',
    ],
    storageDetail: '입력한 API 키는 기기 내 SecretStore에만 저장되며 Tday 서버로 전송되지 않습니다.',
    permissionDetail: '사용자가 BYOK 토글을 명시적으로 동의·활성화한 경우에만 지정한 API 엔드포인트로 요청합니다.',
  ),
  IntegrationAppId.localAi => const _AppSpec(
    brandKind: BrandServiceKind.localAi,
    title: 'Local AI Engine',
    subtitle: 'Qwen2.5 / Gemma4 온디바이스 100% 로컬 추론',
    connectionIcon: Icons.memory_rounded,
    connectionLabel: '로컬 Ollama 런타임',
    overviewLead: '외부 서버 전송 없이 PC 내 GPU/RAM에서 100% 오프라인으로 자연어 파싱과 브리핑을 수행합니다.',
    features: ['PC GPU/VRAM 하드웨어 자동 감지', 'Ollama 모델 설치 및 실시간 연결 테스트'],
    storageDetail: '모든 프롬프트와 추론 데이터는 기기 내부에서만 처리됩니다.',
    permissionDetail: '네트워크 외부 전송 0건 (완전 오프라인 로컬 실행).',
  ),
};
