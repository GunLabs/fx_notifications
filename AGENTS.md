# fx_notifications

Local notification wrapper over `flutter_local_notifications`, with timezone-aware scheduling, permissions, custom sounds, and a `notificationChanges` stream.

## Commands

```bash
flutter pub get
flutter analyze --no-pub
flutter test
```

## Boundary

- Scheduling and permission mechanics only. Notification copy and when to fire stay in the app.
- Depend on the git tag. Do not point docs or imports at a monorepo path.
- Public entry is `package:fx_notifications/main.dart`.
