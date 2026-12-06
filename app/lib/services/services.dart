import 'package:flutter/foundation.dart';

import 'clock.dart';
import 'cloud_and_store.dart';
import 'notifications.dart';
import 'save_store.dart';
import 'settings_store.dart';

export 'clock.dart';
export 'cloud_and_store.dart';
export 'notifications.dart';
export 'save_store.dart';
export 'settings_store.dart';

/// Developer tools (time warp, resources, frame rate) are on in debug builds and
/// in builds made with --dart-define=DEV_TOOLS=true, such as TestFlight builds (OFF-09).
const bool devToolsEnabled = kDebugMode || bool.fromEnvironment('DEV_TOOLS');

/// Everything the app needs from the device, behind interfaces so another
/// platform can plug in its own versions (TEC-06).
class Services {
  Services({
    required this.saves,
    required this.settingsStore,
    required this.notifications,
    GameClock? clock,
    this.cloud = const NoCloudSave(),
    this.purchases = const NoPurchases(),
    this.trustedTime = const NoTrustedTime(),
    this.devTools = devToolsEnabled,
  }) : clock = clock ?? GameClock();

  /// Services for tests: everything in memory, nothing scheduled.
  factory Services.inMemory({GameClock? clock, bool devTools = true}) => Services(
        saves: MemorySaveStore(),
        settingsStore: MemorySettingsStore(),
        notifications: const NoNotifications(),
        clock: clock,
        devTools: devTools,
      );

  final SaveStore saves;
  final SettingsStore settingsStore;
  final NotificationService notifications;
  final GameClock clock;
  final CloudSave cloud;
  final Purchases purchases;
  final TrustedTime trustedTime;
  final bool devTools;
}
