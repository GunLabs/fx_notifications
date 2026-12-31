import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fx_notifications/main.dart';

@pragma('vm:entry-point')
void testNotificationActionBackground(NotificationResponse response) {}

Future<
  ({LocalNotificationsService service, List<MethodCall> calls})
> _initService() async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  IOSFlutterLocalNotificationsPlugin.registerWith();
  final calls = <MethodCall>[];
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    calls.add(call);
    switch (call.method) {
      case 'initialize':
        return true;
      case 'getNotificationAppLaunchDetails':
        return null;
      case 'pendingNotificationRequests':
      case 'getActiveNotifications':
        return <dynamic>[];
      default:
        return null;
    }
  });
  const tzChannel = MethodChannel('flutter_timezone');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(tzChannel, (call) async => 'UTC');
  final service = LocalNotificationsService.withPlugin(
    FlutterLocalNotificationsPlugin(),
  );
  return (service: service, calls: calls);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('init forwards custom categories and background callback handles', () async {
    final (:service, :calls) = await _initService();
    await service.init(
      darwinCategories: [
        DarwinNotificationCategory(
          'gfocus_todo_reminder',
          actions: [
            DarwinNotificationAction.plain('gfocus_done', 'Done'),
            DarwinNotificationAction.plain('gfocus_snooze', 'Snooze'),
          ],
        ),
      ],
      onDidReceiveBackgroundNotificationResponse:
          testNotificationActionBackground,
    );
    final initArgs = calls
        .firstWhere((call) => call.method == 'initialize')
        .arguments as Map<Object?, Object?>;
    final categories = initArgs['notificationCategories'] as List<dynamic>;
    final category = categories.single as Map<Object?, Object?>;
    expect(category['identifier'], 'gfocus_todo_reminder');
    expect(
      (category['actions'] as List<dynamic>)
          .map((a) => (a as Map<Object?, Object?>)['identifier']),
      ['gfocus_done', 'gfocus_snooze'],
    );
    expect(initArgs['dispatcher_handle'], isNotNull);
    expect(initArgs['callback_handle'], isNotNull);
  });

  test('schedule carries categoryIdentifier into Darwin details', () async {
    final (:service, :calls) = await _initService();
    await service.init(
      darwinCategories: [
        DarwinNotificationCategory(
          'gfocus_todo_reminder',
          actions: [DarwinNotificationAction.plain('gfocus_done', 'Done')],
        ),
      ],
    );
    await service.scheduleOneTimeNotification(
      id: 42,
      dateTime: DateTime.now().add(const Duration(minutes: 10)),
      title: 'Task',
      body: 'Soon',
      payload: '{"v":1,"taskId":7}',
      categoryIdentifier: 'gfocus_todo_reminder',
    );
    final args = calls
        .firstWhere((call) => call.method == 'zonedSchedule')
        .arguments as Map<Object?, Object?>;
    final specifics = args['platformSpecifics'] as Map<Object?, Object?>;
    expect(specifics['categoryIdentifier'], 'gfocus_todo_reminder');
  });

  test('non-navigation action emits NotificationChange.action with actionId', () async {
    final (:service, :calls) = await _initService();
    await service.init(
      darwinCategories: [
        DarwinNotificationCategory(
          'gfocus_todo_reminder',
          actions: [DarwinNotificationAction.plain('gfocus_done', 'Done')],
        ),
      ],
    );
    final changes = <NotificationChange>[];
    final sub = service.notificationChanges.listen(changes.add);
    addTearDown(sub.cancel);
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      'dexterous.com/flutter/local_notifications',
      codec.encodeMethodCall(
        const MethodCall('didReceiveNotificationResponse', <String, Object?>{
          'notificationId': 700,
          'actionId': 'gfocus_done',
          'notificationResponseType': 1,
          'payload': '{"v":1,"taskId":7}',
        }),
      ),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
    expect(changes, hasLength(1));
    expect(changes.single.type, NotificationChangeType.action);
    expect(changes.single.actionId, 'gfocus_done');
    expect(changes.single.id, 700);
  });

  test('default tap still emits cleared, never action', () async {
    final (:service, :calls) = await _initService();
    await service.init();
    final changes = <NotificationChange>[];
    final sub = service.notificationChanges.listen(changes.add);
    addTearDown(sub.cancel);
    const codec = StandardMethodCodec();
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      'dexterous.com/flutter/local_notifications',
      codec.encodeMethodCall(
        const MethodCall('didReceiveNotificationResponse', <String, Object?>{
          'notificationId': 42,
          'notificationResponseType': 0,
          'payload': '7',
        }),
      ),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
    expect(changes.single.type, NotificationChangeType.cleared);
    expect(changes.where((c) => c.type == NotificationChangeType.action), isEmpty);
  });
}
