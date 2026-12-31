## 0.2.0 - 2026-12-31

* Custom Darwin notification categories/actions via `init(darwinCategories:)`.
* Schedule APIs accept `categoryIdentifier`.
* `NotificationChangeType.action` with `actionId`; custom background response callback.
* Re-export Darwin notification action/category types.

## 0.1.0 - 2026-12-18

First public release.

## 0.0.1

* Initial wrapper around `flutter_local_notifications`.
* `LocalNotificationsService` singleton with injectable test support.
* Timezone-aware daily and one-time scheduling.
* iOS / macOS / Android permission query and request.
* Custom notification sounds with Android channel cleanup and iOS/macOS `Library/Sounds`.
* Unified `notificationChanges` event stream.
* Persistent auto-increment IDs across restarts.
