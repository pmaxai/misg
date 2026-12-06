# ADR 0002: Toolchain, state management and dependencies

Status: accepted, December 2026

## Toolchain

- Flutter stable 3.50.2 with Dart 3.14.2 (what CI resolved on 6 Dec 2026). Flutter
  3.47+ moved Material into the `material_ui` package; the app imports
  `package:material_ui/material_ui.dart` instead of `package:flutter/material.dart`.
- Minimum iOS 15 (PLT-04), the lowest that current Flutter supports. The oldest test
  device is the iPhone SE (3rd generation); every screen is laid out for 375 x 667 points.
- iOS uses Swift Package Manager through Flutter's defaults (no CocoaPods Podfile).

## State management

No state-management package. One `GameController` (a `ChangeNotifier`) owns the live
world and is provided to the widget tree by `GameScope`, an `InheritedNotifier`.
Widgets read `controller.view` and call `controller.run(...)` with a command. This keeps
the dependency list short and the data flow obvious (TEC-11).

## Dependencies

| Package | Why |
| --- | --- |
| `flame` | Town view and world map rendering |
| `path_provider` | Folder for saves and settings |
| `flutter_local_notifications`, `timezone` | Local notifications for finished timers |
| `intl`, `flutter_localizations` | Number formatting and generated localizations |
| `material_ui` | Material widgets (split out of Flutter 3.47+) |

Versions are locked by `app/pubspec.lock`; upgrade them deliberately (TEC-13).
