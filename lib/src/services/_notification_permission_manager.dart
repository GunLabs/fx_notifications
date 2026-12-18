part of 'local_notifications_service.dart';

/// 管理通知权限的查询与申请。
class _NotificationPermissionManager {
  _NotificationPermissionManager(this._plugin, this.reportError);

  final FlutterLocalNotificationsPlugin _plugin;
  final NotificationErrorReporter reportError;
  bool _enabled = false;

  bool get enabled => _enabled;

  /// 静默检查 Android 通知权限（不弹窗）
  Future<void> checkAndroid() async {
    if (!Platform.isAndroid) return;
    _enabled = await _plugin
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.areNotificationsEnabled() ??
        false;
  }

  /// 主动申请通知权限（iOS/macOS/Android）
  Future<bool> request() async {
    if (Platform.isIOS) {
      _enabled = await _plugin
              .resolvePlatformSpecificImplementation<
                  IOSFlutterLocalNotificationsPlugin>()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    } else if (Platform.isMacOS) {
      _enabled = await _plugin
              .resolvePlatformSpecificImplementation<
                  MacOSFlutterLocalNotificationsPlugin>()
              ?.requestPermissions(alert: true, badge: true, sound: true) ??
          false;
    } else if (Platform.isAndroid) {
      _enabled = await _plugin
              .resolvePlatformSpecificImplementation<
                  AndroidFlutterLocalNotificationsPlugin>()
              ?.requestNotificationsPermission() ??
          false;
    }
    return _enabled;
  }

  /// 查询通知授权是否已开启（不弹窗）
  Future<bool> isGranted() async {
    try {
      if (Platform.isAndroid) {
        return await _plugin
                .resolvePlatformSpecificImplementation<
                    AndroidFlutterLocalNotificationsPlugin>()
                ?.areNotificationsEnabled() ??
            false;
      }
      if (Platform.isIOS || Platform.isMacOS) {
        final settings = await getSettings();
        return (settings?.isEnabled ?? false) ||
            (settings?.isProvisionalEnabled ?? false);
      }
      return false;
    } catch (e, s) {
      reportError(e, s, 'permission.isGranted');
      return false;
    }
  }

  /// 查询 iOS/macOS 通知权限开关（仅查询，不弹窗）
  Future<NotificationsEnabledOptions?> getSettings() async {
    final ios = await _plugin
        .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin>()
        ?.checkPermissions();
    final mac = await _plugin
        .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin>()
        ?.checkPermissions();
    return ios ?? mac;
  }
}
