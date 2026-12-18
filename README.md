# fx_notifications

Local notification wrapper built on `flutter_local_notifications` with timezone-aware scheduling.

## Features

- `LocalNotificationsService` singleton with injectable test support.
- Timezone-aware daily and one-time scheduled notifications (`flutter_timezone` + `timezone`).
- Permission query and request on iOS / macOS / Android.
- Custom notification sounds: Android channels per sound with cleanup; iOS/macOS writes to `Library/Sounds`.
- Unified `notificationChanges` stream: shown / scheduled / cancelled / tapped / launched.
- Persistent auto-increment notification IDs derived from existing notifications on restart.

## Installation

```yaml
dependencies:
  fx_notifications:
    git:
      url: https://github.com/GunLabs/fx_notifications.git
      ref: v0.1.0
```

## Usage

The entry point is `lib/main.dart`, imported as `package:fx_notifications/main.dart`.

```dart
import 'package:fx_notifications/main.dart';

final service = LocalNotificationsService.instance;

await service.init(
  onNotificationLaunchApp: (payload) {
    // Handle cold-start navigation.
  },
);

await service.requestPermissions();

await service.showNotificationImmediately(
  title: 'Title', body: 'Body', payload: 'task:123',
);

await service.scheduleDailyNotification(
  id: 1, time: DateTime(0, 0, 0, 9, 0), title: 'Daily reminder',
);

await service.scheduleOneTimeNotification(
  id: 2,
  dateTime: DateTime.now().add(const Duration(hours: 1)),
  title: 'One-time reminder',
);

await service.cancelNotification(1);
await service.cancelAllNotifications();

service.notificationChanges.listen((change) {
  // change.type / change.id / change.payload
});
```

`showNotificationImmediately` uses internal auto-increment IDs, while `scheduleDailyNotification` and `scheduleOneTimeNotification` use caller-provided IDs. Allocate fixed IDs that do not overlap with immediate notifications.

## Dependencies

- `flutter_local_notifications` — local notification core.
- `flutter_timezone` — device timezone detection.
- `timezone` — timezone database.
- `path_provider` — custom sound file storage path.

## Platform Support

| Platform | Notes |
|---|---|
| iOS | UserNotifications; permissions and custom sounds (aif/aiff/wav/caf) |
| macOS | UserNotifications; permissions and custom sounds (same as iOS) |
| Android | NotificationManager; sound-specific channels and runtime permissions |
| Linux | Basic initialization (default actions + icon); limited permission/sound support |

## Reference

- <https://pub.dev/packages/flutter_local_notifications>

## License

MIT
