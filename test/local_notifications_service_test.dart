import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fx_notifications/main.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

void main() {
  // ── 模型 ──────────────────────────────────────────────────────────────────

  group('NotificationChange 模型', () {
    test('存储 type、id、payload', () {
      const change = NotificationChange(
        type: NotificationChangeType.displayed,
        id: 42,
        payload: 'task:123',
      );
      expect(change.type, NotificationChangeType.displayed);
      expect(change.id, 42);
      expect(change.payload, 'task:123');
    });

    test('id 和 payload 可为 null', () {
      const change = NotificationChange(type: NotificationChangeType.cleared);
      expect(change.id, isNull);
      expect(change.payload, isNull);
    });

    test('所有 NotificationChangeType 枚举值均存在', () {
      expect(
        NotificationChangeType.values,
        containsAllInOrder([
          NotificationChangeType.displayed,
          NotificationChangeType.scheduled,
          NotificationChangeType.cancelled,
          NotificationChangeType.cleared,
          NotificationChangeType.launched,
          NotificationChangeType.action,
        ]),
      );
      expect(NotificationChangeType.values, hasLength(6));
    });
  });

  // ── 依赖注入 ───────────────────────────────────────────────────────────────

  group('LocalNotificationsService DI', () {
    late LocalNotificationsService svc;

    setUp(() {
      svc = LocalNotificationsService.withPlugin(
        FlutterLocalNotificationsPlugin(),
      );
      LocalNotificationsService.registerInstance(svc);
    });

    test('instance 返回 registerInstance 注入的实例', () {
      expect(identical(LocalNotificationsService.instance, svc), isTrue);
    });

    test('factory 构造委托给 instance', () {
      // ignore: prefer_const_constructors
      expect(identical(LocalNotificationsService(), svc), isTrue);
    });

    test('registerInstance 可替换单例', () {
      final other = LocalNotificationsService.withPlugin(
        FlutterLocalNotificationsPlugin(),
      );
      LocalNotificationsService.registerInstance(other);
      expect(identical(LocalNotificationsService.instance, other), isTrue);
    });

    test('withPlugin 创建的实例与当前 instance 相互独立', () {
      final extra = LocalNotificationsService.withPlugin(
        FlutterLocalNotificationsPlugin(),
      );
      expect(identical(extra, svc), isFalse);
    });

    test('多次调用 instance 返回同一对象', () {
      final a = LocalNotificationsService.instance;
      final b = LocalNotificationsService.instance;
      expect(identical(a, b), isTrue);
    });
  });

  // ── notificationChanges 流 ─────────────────────────────────────────────────

  group('notificationChanges 流', () {
    late LocalNotificationsService svc;

    setUp(() {
      svc = LocalNotificationsService.withPlugin(
        FlutterLocalNotificationsPlugin(),
      );
    });

    test('是 broadcast 流（允许多订阅者）', () {
      expect(svc.notificationChanges.isBroadcast, isTrue);
    });

    test('可同时被多个订阅者监听，不抛异常', () {
      final sub1 = svc.notificationChanges.listen((_) {});
      final sub2 = svc.notificationChanges.listen((_) {});
      addTearDown(() {
        sub1.cancel();
        sub2.cancel();
      });
      // 到达此处即表示无异常
    });
  });

  // ── 常量 ──────────────────────────────────────────────────────────────────

  group('公开常量', () {
    test('urlLaunchActionId 为 id_1', () {
      expect(urlLaunchActionId, 'id_1');
    });

    test('navigationActionId 为 id_3', () {
      expect(navigationActionId, 'id_3');
    });

    test('darwinNotificationCategoryText 非空', () {
      expect(darwinNotificationCategoryText, isNotEmpty);
    });

    test('darwinNotificationCategoryPlain 非空', () {
      expect(darwinNotificationCategoryPlain, isNotEmpty);
    });
  });

  // ── 纯逻辑：ID 自增 ─────────────────────────────────────────────────────────

  group('nextAutoId', () {
    test('无现有通知时保持当前值', () {
      expect(LocalNotificationsService.nextAutoId(const [], 0), 0);
      expect(LocalNotificationsService.nextAutoId(const [], 7), 7);
    });

    test('有现有通知时取最大 ID + 1', () {
      expect(LocalNotificationsService.nextAutoId(const [3, 1, 5], 0), 6);
    });

    test('以现有通知为准（最大 ID 小于当前值也重置，避免与残留通知冲突）', () {
      expect(LocalNotificationsService.nextAutoId(const [2], 10), 3);
    });
  });

  // ── 纯逻辑：每日顺延 ────────────────────────────────────────────────────────

  group('nextDailyTime', () {
    setUpAll(() {
      tzdata.initializeTimeZones();
      tz.setLocalLocation(tz.getLocation('UTC'));
    });

    test('目标时间晚于现在 → 当天触发', () {
      final now = tz.TZDateTime(tz.local, 2026, 6, 27, 8);
      final next = LocalNotificationsService.nextDailyTime(now, 9, 0, 0);
      expect(next.day, 27);
      expect(next.hour, 9);
    });

    test('目标时间早于现在 → 顺延次日', () {
      final now = tz.TZDateTime(tz.local, 2026, 6, 27, 10);
      final next = LocalNotificationsService.nextDailyTime(now, 9, 0, 0);
      expect(next.day, 28);
      expect(next.hour, 9);
    });

    test('目标时间正好等于现在 → 不顺延（立即触发）', () {
      final now = tz.TZDateTime(tz.local, 2026, 6, 27, 9);
      final next = LocalNotificationsService.nextDailyTime(now, 9, 0, 0);
      expect(next.day, 27);
    });
  });
}
