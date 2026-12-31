part of 'local_notifications_service.dart';

/// 管理通知的发送、调度、取消与查询，以及自动递增 ID 的生命周期。
class _NotificationScheduler {
  _NotificationScheduler({
    required this.plugin,
    required this.sound,
    required this.emit,
    required this.reportError,
  });

  final FlutterLocalNotificationsPlugin plugin;
  final _NotificationSoundManager sound;
  final void Function(NotificationChange) emit;
  final NotificationErrorReporter reportError;

  int _autoId = 0;

  // ── ID 同步（#5）─────────────────────────────────────────────────────────

  /// 从已有的 pending / active 通知中推算安全的起始 ID，
  /// 避免重启后 ID 归零与现有通知发生冲突。
  Future<void> syncId() async {
    try {
      final pending = await plugin.pendingNotificationRequests();
      final active = await plugin.getActiveNotifications();
      final allIds = [
        ...pending.map((n) => n.id),
        ...active.map((n) => n.id).whereType<int>(),
      ];
      _autoId = LocalNotificationsService.nextAutoId(allIds, _autoId);
    } catch (e, s) {
      // 查询失败时保持当前值，不影响正常运行
      reportError(e, s, 'scheduler.syncId');
    }
  }

  // ── 发送 ──────────────────────────────────────────────────────────────────

  Future<void> show({
    String? title,
    String? body,
    String? payload,
    String? categoryIdentifier,
  }) async {
    try {
      final id = _autoId++;
      await plugin.show(
        id,
        title,
        body,
        sound.buildDetails(categoryIdentifier: categoryIdentifier),
        payload: payload,
      );
      emit(NotificationChange(
        type: NotificationChangeType.displayed,
        id: id,
        payload: payload,
      ));
    } catch (e, s) {
      reportError(e, s, 'scheduler.show');
    }
  }

  // ── 调度 ──────────────────────────────────────────────────────────────────

  Future<void> scheduleDaily({
    required int id,
    required DateTime time,
    String? title,
    String? body,
    String? payload,
    String? categoryIdentifier,
  }) async {
    final scheduled = LocalNotificationsService.nextDailyTime(
      tz.TZDateTime.now(tz.local),
      time.hour,
      time.minute,
      time.second,
    );
    await plugin.zonedSchedule(
      id,
      title,
      body,
      scheduled,
      sound.buildDetails(
        ticker: 'daily',
        categoryIdentifier: categoryIdentifier,
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: payload,
    );
    emit(NotificationChange(
      type: NotificationChangeType.scheduled,
      id: id,
      payload: payload,
    ));
  }

  Future<void> scheduleOnce({
    required int id,
    required DateTime dateTime,
    String? title,
    String? body,
    String? payload,
    String? categoryIdentifier,
  }) async {
    final when = tz.TZDateTime.from(dateTime, tz.local);
    if (when.isBefore(tz.TZDateTime.now(tz.local))) return;
    await plugin.zonedSchedule(
      id,
      title,
      body,
      when,
      sound.buildDetails(
        ticker: 'one_time',
        categoryIdentifier: categoryIdentifier,
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      payload: payload,
    );
    emit(NotificationChange(
      type: NotificationChangeType.scheduled,
      id: id,
      payload: payload,
    ));
  }

  // ── 取消 ──────────────────────────────────────────────────────────────────

  Future<void> cancel(int id) async {
    await plugin.cancel(id);
    emit(NotificationChange(type: NotificationChangeType.cancelled, id: id));
  }

  Future<void> cancelAll() async {
    await plugin.cancelAll();
    emit(const NotificationChange(type: NotificationChangeType.cleared));
  }

  // ── 查询 ──────────────────────────────────────────────────────────────────

  Future<int> activeCount() async =>
      (await plugin.getActiveNotifications()).length;

  Future<int> pendingCount() async =>
      (await plugin.pendingNotificationRequests()).length;

  Future<Set<int>> activeIds() async {
    return (await plugin.getActiveNotifications())
        .map((n) => n.id)
        .whereType<int>()
        .toSet();
  }

  Future<Set<int>> pendingIds() async {
    return (await plugin.pendingNotificationRequests())
        .map((n) => n.id)
        .toSet();
  }
}
