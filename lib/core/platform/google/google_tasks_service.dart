import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/domain.dart';
import '../cloud_endpoints.dart';
import 'google_calendar_service.dart';

class GoogleTaskListInfo {
  const GoogleTaskListInfo({required this.id, required this.title});

  final String id;
  final String title;

  factory GoogleTaskListInfo.fromJson(Map<String, dynamic> json) {
    return GoogleTaskListInfo(
      id: json['id'] as String,
      title: json['title'] as String? ?? json['id'] as String,
    );
  }
}

abstract interface class GoogleTasksService {
  Future<List<GoogleTaskListInfo>> listTaskLists();

  Future<List<TodoSchedule>> listTasks({
    String taskListId = '@default',
    bool showCompleted = true,
    DateTime? updatedMin,
  });

  Future<TodoSchedule> insertTask(String taskListId, TodoSchedule schedule);

  Future<TodoSchedule> patchTask(String taskListId, TodoSchedule schedule);

  Future<void> deleteTask(String taskListId, String taskId);
}

class HttpGoogleTasksService implements GoogleTasksService {
  HttpGoogleTasksService({
    required http.Client client,
    required CloudEndpoints endpoints,
  }) : _client = client,
       _endpoints = endpoints;

  final http.Client _client;
  final CloudEndpoints _endpoints;

  String get _base => '${_endpoints.googleApisBase}/tasks/v1';

  @override
  Future<List<GoogleTaskListInfo>> listTaskLists() async {
    final uri = Uri.parse('$_base/users/@me/lists');
    final resp = await _client.get(uri);
    _throwIfError(resp, '할 일 목록 조회 실패');
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final items = (data['items'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return items.map(GoogleTaskListInfo.fromJson).toList();
  }

  @override
  Future<List<TodoSchedule>> listTasks({
    String taskListId = '@default',
    bool showCompleted = true,
    DateTime? updatedMin,
  }) async {
    final params = <String, String>{
      'showCompleted': showCompleted.toString(),
      'showHidden': showCompleted.toString(),
      'maxResults': '100',
    };
    if (updatedMin != null) {
      params['updatedMin'] = updatedMin.toUtc().toIso8601String();
    }
    final encodedList = Uri.encodeComponent(taskListId);
    final uri = Uri.parse('$_base/lists/$encodedList/tasks')
        .replace(queryParameters: params);
    final resp = await _client.get(uri);
    _throwIfError(resp, '할 일 조회 실패');
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final items = (data['items'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    return items.map((t) => taskFromJson(t, taskListId)).toList();
  }

  @override
  Future<TodoSchedule> insertTask(
    String taskListId,
    TodoSchedule schedule,
  ) async {
    final encodedList = Uri.encodeComponent(taskListId);
    final uri = Uri.parse('$_base/lists/$encodedList/tasks');
    final resp = await _client.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(taskToJson(schedule)),
    );
    _throwIfError(resp, '할 일 추가 실패');
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return taskFromJson(data, taskListId).copyWith(id: schedule.id);
  }

  @override
  Future<TodoSchedule> patchTask(
    String taskListId,
    TodoSchedule schedule,
  ) async {
    final taskId = schedule.externalId;
    if (taskId == null || taskId.isEmpty) {
      return insertTask(taskListId, schedule);
    }
    final encodedList = Uri.encodeComponent(taskListId);
    final encodedTask = Uri.encodeComponent(taskId);
    final uri = Uri.parse('$_base/lists/$encodedList/tasks/$encodedTask');
    final resp = await _client.patch(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(taskToJson(schedule)),
    );
    _throwIfError(resp, '할 일 수정 실패');
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    return taskFromJson(data, taskListId).copyWith(id: schedule.id);
  }

  @override
  Future<void> deleteTask(String taskListId, String taskId) async {
    final encodedList = Uri.encodeComponent(taskListId);
    final encodedTask = Uri.encodeComponent(taskId);
    final uri = Uri.parse('$_base/lists/$encodedList/tasks/$encodedTask');
    final resp = await _client.delete(uri);
    if (resp.statusCode == 404 || resp.statusCode == 410) return;
    _throwIfError(resp, '할 일 삭제 실패');
  }

  static TodoSchedule taskFromJson(
    Map<String, dynamic> json,
    String taskListId,
  ) {
    final extId = json['id'] as String;
    final isCompleted = json['status'] == 'completed';
    return TodoSchedule(
      id: 'gtask_$extId',
      title: (json['title'] as String?)?.trim().isNotEmpty == true
          ? json['title'] as String
          : '(제목 없음)',
      type: TodoType.todo,
      dueAtUtc: json['due'] != null
          ? DateTime.parse(json['due'] as String).toUtc()
          : null,
      isCompleted: isCompleted,
      notes: json['notes'] as String?,
      isDeleted: json['deleted'] as bool? ?? false,
      externalSource: 'googleTasks',
      externalId: extId,
      externalEtag: json['etag'] as String?,
      externalCalendarId: taskListId,
      updatedAtUtc: json['updated'] != null
          ? DateTime.parse(json['updated'] as String).toUtc()
          : null,
    );
  }

  static Map<String, Object?> taskToJson(TodoSchedule s) {
    return {
      'title': s.title,
      if (s.notes != null) 'notes': s.notes,
      'status': s.isCompleted ? 'completed' : 'needsAction',
      if (s.dueAtUtc != null) 'due': s.dueAtUtc!.toUtc().toIso8601String(),
    };
  }

  void _throwIfError(http.Response resp, String message) {
    if (resp.statusCode >= 200 && resp.statusCode < 300) return;
    throw GoogleApiException(
      resp.statusCode,
      '$message (HTTP ${resp.statusCode})',
    );
  }
}
