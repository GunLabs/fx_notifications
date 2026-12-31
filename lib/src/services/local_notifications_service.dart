import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:framework/framework_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

part '_notification_sound_manager.dart';
part '_notification_permission_manager.dart';
part '_notification_scheduler.dart';

// ─── 模型 ────────────────────────────────────────────────────────────────────

/// 通知状态变更类型
enum NotificationChangeType {
  /// 通知已展示（前台展示或立即发送）
  displayed,

  /// 通知已调度（定时或每日重复）
  scheduled,

  /// 指定 ID 的通知已取消
  cancelled,

  /// 通知被点击/清除
  cleared,

  /// 冷启动：App 由点击通知唤起
  launched,

  /// 通知动作被点击（非导航动作）
  action,
}

/// 通知状态变更事件，携带类型与可选的通知 ID、payload
class NotificationChange {
  const NotificationChange({
    required this.type,
    this.id,
    this.payload,
    this.actionId,
  });

  final NotificationChangeType type;
  final int? id;
  final String? payload;
  final String? actionId;
}

/// 通知内部失败的错误上报回调：error、stack、发生位置 context。
typedef NotificationErrorReporter = void Function(
    Object error, StackTrace stack, String context);

// ─── 常量 ────────────────────────────────────────────────────────────────────

/// 冷启动时由通知唤起 App 的 payload（在 [LocalNotificationsService.init] 后可读）
String? selectedNotificationPayload;

/// 用于触发"打开外部链接"的通知操作 ID
const String urlLaunchActionId = 'id_1';

/// 用于触发"应用内导航"的通知操作 ID
const String navigationActionId = 'id_3';

/// iOS/macOS 文本输入类型的通知分类 ID
const String darwinNotificationCategoryText = 'textCategory';

/// iOS/macOS 普通按钮类型的通知分类 ID
const String darwinNotificationCategoryPlain = 'plainCategory';

// ─── 后台回调（须为顶层函数）────────────────────────────────────────────────

@pragma('vm:entry-point')
void notificationTapBackground(NotificationResponse notificationResponse) {
  LogService.instance.info('LocalNotifications',
      'notification(${notificationResponse.id}) action tapped: ${notificationResponse.actionId} with payload: ${notificationResponse.payload}');
  if (notificationResponse.input?.isNotEmpty ?? false) {
    LogService.instance.info('LocalNotifications',
        'notification action tapped with input: ${notificationResponse.input}');
  }
}

// ─── 服务主类 ─────────────────────────────────────────────────────────────────

/// 本地通知服务。
///
/// 通过 [instance] 获取单例；调用 [init] 完成初始化后方可使用其他 API。
/// 所有通知生命周期事件（展示、调度、取消、点击、冷启动）均通过
/// [notificationChanges] 统一发出。
class LocalNotificationsService {
  /// 生产用构造：plugin 由内部创建。
  LocalNotificationsService._()
      : _plugin = FlutterLocalNotificationsPlugin();

  /// 测试用构造：注入自定义 [plugin]，使各初始化阶段可单独验证（#8）。
  @visibleForTesting
  LocalNotificationsService.withPlugin(FlutterLocalNotificationsPlugin plugin)
      : _plugin = plugin;

  static LocalNotificationsService? _instance;

  /// 返回已注册的实例；若无则返回内置默认实例。
  ///
  /// 与 `FxServiceLocator` 同款 find-or-default 模式，便于测试时替换。
  static LocalNotificationsService get instance =>
      _instance ??= LocalNotificationsService._();

  /// 注册自定义实例（用于测试或依赖注入）
  static void registerInstance(LocalNotificationsService instance) =>
      _instance = instance;

  /// 集成测试多场景重进：丢弃旧单例并创建全新实例。
  @visibleForTesting
  static void resetForIntegrationRelaunch() {
    _instance = LocalNotificationsService._();
  }

  factory LocalNotificationsService() => instance;

  // ── 内部成员 ──────────────────────────────────────────────────────────────

  final FlutterLocalNotificationsPlugin _plugin;

  final StreamController<NotificationChange> _changeController =
      StreamController<NotificationChange>.broadcast();

  late final _NotificationSoundManager _sound;
  late final _NotificationPermissionManager _permission;
  late final _NotificationScheduler _scheduler;

  bool _initialized = false;

  NotificationErrorReporter? _onError;
  List<DarwinNotificationCategory>? _darwinCategories;
  DidReceiveBackgroundNotificationResponseCallback?
      _backgroundResponseHandler;

  // ── 公开 Stream ───────────────────────────────────────────────────────────

  /// 统一事件流：所有通知生命周期事件（展示、调度、取消、点击、冷启动）
  Stream<NotificationChange> get notificationChanges =>
      _changeController.stream;

  void _emit(NotificationChange change) {
    if (!_changeController.isClosed) _changeController.add(change);
  }

  /// 集中错误上报：注册了 [init] 的 onError 时回调，否则 debug 模式下打印。
  /// 不向上抛，保持各调用点原有的成功/失败语义不变。
  void _reportError(Object error, StackTrace stack, String context) {
    final reporter = _onError;
    if (reporter != null) {
      reporter(error, stack, context);
    } else if (kDebugMode) {
      LogService.instance.error('LocalNotifications', '$context 失败', error: error);
    }
  }

  // ── 初始化 ────────────────────────────────────────────────────────────────

  /// 初始化通知服务。
  ///
  /// - [onNotificationLaunchApp]：冷启动时 App 由通知唤起的回调（payload 非空）。
  ///   冷启动事件同时也会通过 [notificationChanges] 以
  ///   [NotificationChangeType.launched] 发出，但因为 Stream 订阅通常晚于
  ///   init 完成，建议在此回调内处理冷启动导航。
  Future<void> init({
    ValueChanged<String>? onNotificationLaunchApp,
    NotificationErrorReporter? onError,
    List<DarwinNotificationCategory>? darwinCategories,
    DidReceiveBackgroundNotificationResponseCallback?
        onDidReceiveBackgroundNotificationResponse,
  }) async {
    if (_initialized) {
      _onError = onError;
      return;
    }
    _onError = onError;
    _darwinCategories = darwinCategories;
    _backgroundResponseHandler = onDidReceiveBackgroundNotificationResponse;
    _sound = _NotificationSoundManager(_plugin, _reportError);
    _permission = _NotificationPermissionManager(_plugin, _reportError);
    _scheduler = _NotificationScheduler(
      plugin: _plugin,
      sound: _sound,
      emit: _emit,
      reportError: _reportError,
    );

    await _configureLocalTimeZone();
    await _checkLaunchDetails(onNotificationLaunchApp);
    await _permission.checkAndroid();
    await _initPlugin();
    await _scheduler.syncId();
    _initialized = true;
  }

  Future<void> _configureLocalTimeZone() async {
    tz.initializeTimeZones();
    final timeZoneName = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(tz.getLocation(timeZoneName));
  }

  Future<void> _checkLaunchDetails(
      ValueChanged<String>? onNotificationLaunchApp) async {
    final details = !kIsWeb && Platform.isLinux
        ? null
        : await _plugin.getNotificationAppLaunchDetails();
    if (!(details?.didNotificationLaunchApp ?? false)) return;

    selectedNotificationPayload = details!.notificationResponse?.payload;
    LogService.instance.info('LocalNotifications',
        'App launched by notification with payload: $selectedNotificationPayload');
    _emit(NotificationChange(
      type: NotificationChangeType.launched,
      id: details.notificationResponse?.id,
      payload: selectedNotificationPayload,
    ));
    if (onNotificationLaunchApp != null &&
        selectedNotificationPayload != null) {
      onNotificationLaunchApp(selectedNotificationPayload!);
    }
  }

  Future<void> _initPlugin() async {
    const android = AndroidInitializationSettings('app_icon');

    final darwinCategories = _darwinCategories ?? <DarwinNotificationCategory>[
      DarwinNotificationCategory(
        darwinNotificationCategoryText,
        actions: [
          DarwinNotificationAction.text(
            'text_1',
            'Action 1',
            buttonTitle: 'Send',
            placeholder: 'Placeholder',
          ),
        ],
      ),
      DarwinNotificationCategory(
        darwinNotificationCategoryPlain,
        actions: [
          DarwinNotificationAction.plain('id_1', 'Action 1'),
          DarwinNotificationAction.plain(
            'id_2',
            'Action 2 (destructive)',
            options: {DarwinNotificationActionOption.destructive},
          ),
          DarwinNotificationAction.plain(
            navigationActionId,
            'Action 3 (foreground)',
            options: {DarwinNotificationActionOption.foreground},
          ),
          DarwinNotificationAction.plain(
            'id_4',
            'Action 4 (auth required)',
            options: {DarwinNotificationActionOption.authenticationRequired},
          ),
        ],
        options: {DarwinNotificationCategoryOption.hiddenPreviewShowTitle},
      ),
    ];

    final darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: darwinCategories,
    );

    final linux = LinuxInitializationSettings(
      defaultActionName: 'Open notification',
      defaultIcon: AssetsLinuxIcon('icons/app_icon.png'),
    );

    await _plugin.initialize(
      InitializationSettings(
          android: android, iOS: darwin, macOS: darwin, linux: linux),
      onDidReceiveNotificationResponse: (NotificationResponse response) {
        switch (response.notificationResponseType) {
          case NotificationResponseType.selectedNotification:
            _emit(NotificationChange(
              type: NotificationChangeType.cleared,
              id: response.id,
              payload: response.payload,
            ));
          case NotificationResponseType.selectedNotificationAction:
            if (response.actionId == navigationActionId) {
              _emit(NotificationChange(
                type: NotificationChangeType.cleared,
                id: response.id,
                payload: response.payload,
              ));
            } else if (response.actionId != null) {
              _emit(NotificationChange(
                type: NotificationChangeType.action,
                id: response.id,
                payload: response.payload,
                actionId: response.actionId,
              ));
            }
        }
      },
      onDidReceiveBackgroundNotificationResponse:
          _backgroundResponseHandler ?? notificationTapBackground,
    );
  }

  // ── 公开 API 委托 ──────────────────────────────────────────────────────────

  /// 设置自定义通知声音；null 或不支持格式时回退为系统默认声音。
  Future<void> setCustomSoundAsset(String? assetPath) =>
      _sound.setAsset(assetPath);

  /// 主动申请通知权限（iOS/macOS/Android）
  Future<bool> requestPermissions() => _permission.request();

  /// 查询通知授权是否已开启（不弹窗）
  Future<bool> isPermissionGranted() => _permission.isGranted();

  /// 查询 iOS/macOS 通知权限开关（仅查询，不弹窗）
  Future<NotificationsEnabledOptions?> getNotificationSettings() =>
      _permission.getSettings();

  /// 立即展示通知
  Future<void> showNotificationImmediately({
    String? title,
    String? body,
    String? payload,
    String? categoryIdentifier,
  }) =>
      _scheduler.show(
        title: title,
        body: body,
        payload: payload,
        categoryIdentifier: categoryIdentifier,
      );

  /// 每日定时通知（按时分秒重复；若今日时间已过则顺延至明日）
  Future<void> scheduleDailyNotification({
    required int id,
    required DateTime time,
    String? title,
    String? body,
    String? payload,
    String? categoryIdentifier,
  }) =>
      _scheduler.scheduleDaily(
        id: id,
        time: time,
        title: title,
        body: body,
        payload: payload,
        categoryIdentifier: categoryIdentifier,
      );

  /// 一次性精确调度（时间已过则忽略）
  Future<void> scheduleOneTimeNotification({
    required int id,
    required DateTime dateTime,
    String? title,
    String? body,
    String? payload,
    String? categoryIdentifier,
  }) =>
      _scheduler.scheduleOnce(
        id: id,
        dateTime: dateTime,
        title: title,
        body: body,
        payload: payload,
        categoryIdentifier: categoryIdentifier,
      );

  /// 取消指定 ID 的通知
  Future<void> cancelNotification(int id) => _scheduler.cancel(id);

  /// 取消所有通知
  Future<void> cancelAllNotifications() => _scheduler.cancelAll();

  /// 当前正在展示的通知数量
  Future<int> activeNotifyCount() => _scheduler.activeCount();

  /// 待触发的调度通知数量
  Future<int> pendingNotificationCount() => _scheduler.pendingCount();

  /// 当前正在展示的通知 ID 集合
  Future<Set<int>> activeNotificationIds() => _scheduler.activeIds();

  /// 待触发的调度通知 ID 集合
  Future<Set<int>> pendingNotificationIds() => _scheduler.pendingIds();

  // ── 纯逻辑（@visibleForTesting）─────────────────────────────────────────────

  /// 从现有 pending/active 通知 ID 推算下一个安全自增 ID（重启后避免冲突）。
  @visibleForTesting
  static int nextAutoId(Iterable<int> existingIds, int current) {
    final ids = existingIds.toList();
    if (ids.isEmpty) return current;
    return ids.reduce(max) + 1;
  }

  /// 计算每日通知的下一次触发时刻：取今天的 hour:minute:second，
  /// 若已早于 [now] 则顺延到明天。
  @visibleForTesting
  static tz.TZDateTime nextDailyTime(
      tz.TZDateTime now, int hour, int minute, int second) {
    var scheduled = tz.TZDateTime(
        tz.local, now.year, now.month, now.day, hour, minute, second);
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }
}
