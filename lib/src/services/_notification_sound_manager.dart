part of 'local_notifications_service.dart';

/// 管理自定义通知声音的提取、存储与 Android Channel 生命周期。
///
/// Android 每种声音对应一个独立 Channel。切换声音时旧 Channel 会被删除，
/// 防止无限累积（#4）。
class _NotificationSoundManager {
  _NotificationSoundManager(this._plugin, this.reportError);

  final FlutterLocalNotificationsPlugin _plugin;
  final NotificationErrorReporter reportError;

  File? _customSoundFile; // Android：解包后的声音文件
  String? _darwinSoundName; // iOS/macOS：Library/Sounds 下的文件名
  static const _kDefaultChannelId = 'task_reminder_channel_default';

  // ── 声音设置 ──────────────────────────────────────────────────────────────

  /// 设置自定义通知声音（来源为 Flutter 资产）。
  ///
  /// - [assetPath] 支持完整路径（`assets/sounds/xxx.wav`）或短路径
  /// - Android：复制到 `Documents/notification_sounds`，以 `file://` 引用
  /// - iOS：仅支持 `aif`/`aiff`/`wav`/`caf`；复制到 `Library/Sounds`
  /// - macOS：不支持自定义声音（系统按内置 Bundle 资源解析声音名，沙盒容器
  ///   Library/Sounds 既写不进去也不会被系统识别），始终回退系统默认声音
  /// - 不支持的格式或 null 回退为系统默认声音
  Future<void> setAsset(String? assetPath) async {
    // 切换前捕获旧引用，用于 #4 Channel 清理 和 #6 文件清理
    final oldChannelId = _channelId();
    final oldSoundFile = _customSoundFile;
    final oldDarwinName = _darwinSoundName;

    _customSoundFile = null;
    _darwinSoundName = null;

    if (assetPath == null || assetPath.isEmpty) {
      await _deleteChannelIfCustom(oldChannelId);
      await _deleteOldAndroidFile(oldSoundFile);   // #6
      return;
    }

    final assetKey =
        assetPath.startsWith('assets/') ? assetPath : 'assets/$assetPath';

    if (Platform.isAndroid) {
      await _extractAndroidSound(assetKey, oldSoundFile);
      final newChannelId = _channelId();
      if (oldChannelId != newChannelId) {
        await _deleteChannelIfCustom(oldChannelId); // #4
      }
    } else if (Platform.isIOS) {
      await _extractDarwinSound(assetKey, oldDarwinName); // #6
    }
    // macOS 不走这条路径：系统按「App Bundle Contents/Resources 内置资源」
    // 而非「沙盒容器 Library/Sounds」解析自定义通知声音名称，运行时写入
    // 容器内 Library/Sounds 在 App Sandbox 下会被拒绝（EPERM），即使写入
    // 成功系统也找不到该文件——此路径在 macOS 上必然失败且无实际效果，
    // 因此跳过，直接回退到系统默认提醒音（与此前失败后的效果一致）。
  }

  Future<void> _extractAndroidSound(
      String assetKey, File? oldFile) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final fileName = _basename(assetKey);
      final soundsDir = Directory('${dir.path}/notification_sounds');
      if (!await soundsDir.exists()) {
        await soundsDir.create(recursive: true);
      }
      // 删除旧文件（文件名不同才删，相同则覆盖写入即可）(#6)
      if (oldFile != null && _basename(oldFile.path) != fileName) {
        await _deleteOldAndroidFile(oldFile);
      }
      final out = File('${soundsDir.path}/$fileName');
      // 强制覆盖写入，确保内容与资产一致
      final data = await rootBundle.load(assetKey);
      await out.writeAsBytes(data.buffer.asUint8List());
      _customSoundFile = out;
    } catch (e, s) {
      _customSoundFile = null;
      reportError(e, s, 'sound.extractAndroid');
    }
  }

  Future<void> _extractDarwinSound(
      String assetKey, String? oldFileName) async {
    try {
      final fileName = _basename(assetKey);
      final ext = fileName.split('.').last.toLowerCase();
      if (!{'aif', 'aiff', 'wav', 'caf'}.contains(ext)) return;

      final libDir = await getLibraryDirectory();
      final soundsDir = Directory('${libDir.path}/Sounds');
      if (!await soundsDir.exists()) {
        await soundsDir.create(recursive: true);
      }
      // 删除旧声音文件（#6）
      if (oldFileName != null && oldFileName != fileName) {
        final old = File('${soundsDir.path}/$oldFileName');
        if (await old.exists()) await old.delete();
      }
      final out = File('${soundsDir.path}/$fileName');
      final data = await rootBundle.load(assetKey);
      await out.writeAsBytes(data.buffer.asUint8List());
      _darwinSoundName = fileName;
    } catch (e, s) {
      _darwinSoundName = null;
      reportError(e, s, 'sound.extractDarwin');
    }
  }

  /// 删除 Android 沙盒中的旧声音文件（#6）
  Future<void> _deleteOldAndroidFile(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (e, s) {
      reportError(e, s, 'sound.deleteOldAndroidFile');
    }
  }

  // ── Channel 清理（#4）────────────────────────────────────────────────────

  /// 删除非默认的自定义 Channel，防止无限累积。
  Future<void> _deleteChannelIfCustom(String? channelId) async {
    if (channelId == null || channelId == _kDefaultChannelId) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.deleteNotificationChannel(channelId);
    } catch (e, s) {
      reportError(e, s, 'sound.deleteChannel');
    }
  }

  // ── Channel ID / Name ──────────────────────────────────────────────────────

  String _channelId() {
    if (_customSoundFile != null) {
      return 'task_reminder_channel_${_basename(_customSoundFile!.path).hashCode}';
    }
    return _kDefaultChannelId;
  }

  String _channelName() {
    if (_customSoundFile != null) {
      return 'Task reminders (${_basename(_customSoundFile!.path)})';
    }
    return 'Task reminders';
  }

  // ── 通知详情构建 ───────────────────────────────────────────────────────────

  AndroidNotificationDetails buildAndroidDetails({String ticker = 'ticker'}) {
    return AndroidNotificationDetails(
      _channelId(),
      _channelName(),
      channelDescription: 'Task reminder notifications',
      importance: Importance.max,
      priority: Priority.high,
      ticker: ticker,
      playSound: true,
      sound: _customSoundFile != null
          ? UriAndroidNotificationSound('file://${_customSoundFile!.path}')
          : null,
    );
  }

  DarwinNotificationDetails buildDarwinDetails({String? categoryIdentifier}) {
    return DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
      sound: _darwinSoundName,
      categoryIdentifier: categoryIdentifier,
    );
  }

  NotificationDetails buildDetails({
    String ticker = 'ticker',
    String? categoryIdentifier,
  }) {
    return NotificationDetails(
      android: buildAndroidDetails(ticker: ticker),
      iOS: buildDarwinDetails(categoryIdentifier: categoryIdentifier),
      macOS: buildDarwinDetails(categoryIdentifier: categoryIdentifier),
    );
  }

  // ── 工具 ──────────────────────────────────────────────────────────────────

  String _basename(String path) {
    final idx = path.lastIndexOf('/');
    return idx == -1 ? path : path.substring(idx + 1);
  }
}
