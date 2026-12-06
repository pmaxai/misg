import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Notification categories the player can switch off (PRG-07).
enum NotifyCategory { buildings, units, troops, attacks, storage }

/// Player settings that live outside any world.
class Settings {
  Settings({Set<NotifyCategory>? disabled, this.lastWorldId, this.showFps = false})
      : disabled = disabled ?? {};

  factory Settings.fromJson(Map<String, Object?> json) => Settings(
        disabled: {
          for (final name in (json['disabledNotifications'] as List<Object?>? ?? const []))
            if (NotifyCategory.values.asNameMap()[name] case final category?) category,
        },
        lastWorldId: json['lastWorldId'] as String?,
        showFps: json['showFps'] as bool? ?? false,
      );

  final Set<NotifyCategory> disabled;
  String? lastWorldId;
  bool showFps;

  bool enabled(NotifyCategory category) => !disabled.contains(category);

  Map<String, Object?> toJson() => {
        'disabledNotifications': [for (final c in disabled) c.name],
        if (lastWorldId != null) 'lastWorldId': lastWorldId,
        'showFps': showFps,
      };
}

abstract interface class SettingsStore {
  Future<Settings> load();

  Future<void> save(Settings settings);
}

class FileSettingsStore implements SettingsStore {
  FileSettingsStore(this.file);

  static Future<FileSettingsStore> open() async {
    final base = await getApplicationSupportDirectory();
    return FileSettingsStore(File('${base.path}/settings.json'));
  }

  final File file;

  @override
  Future<Settings> load() async {
    try {
      if (file.existsSync()) {
        return Settings.fromJson(jsonDecode(await file.readAsString()) as Map<String, Object?>);
      }
    } on Object {
      // A broken settings file falls back to the defaults.
    }
    return Settings();
  }

  @override
  Future<void> save(Settings settings) async {
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(settings.toJson()), flush: true);
    await temp.rename(file.path);
  }
}

class MemorySettingsStore implements SettingsStore {
  Settings settings = Settings();

  @override
  Future<Settings> load() async => settings;

  @override
  Future<void> save(Settings settings) async => this.settings = settings;
}
