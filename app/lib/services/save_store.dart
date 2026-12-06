import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// What the world list shows for a save.
class SaveSummary {
  const SaveSummary({
    required this.id,
    required this.name,
    required this.speed,
    required this.sizeId,
    required this.createdAt,
    required this.lastTime,
  });

  final String id;
  final String name;
  final int speed;
  final String sizeId;
  final int createdAt;
  final int lastTime;

  /// Reads the summary from save text, or returns null if it is not a save.
  static SaveSummary? fromSave(String id, String text) {
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      final state = json['state']! as Map<String, Object?>;
      return SaveSummary(
        id: id,
        name: state['name']! as String,
        speed: (state['speed']! as num).toInt(),
        sizeId: state['size']! as String,
        createdAt: (state['createdAt']! as num).toInt(),
        lastTime: (state['lastTime']! as num).toInt(),
      );
    } on Object {
      return null;
    }
  }
}

/// Where saves are kept (TEC-06).
abstract interface class SaveStore {
  Future<List<SaveSummary>> list();

  /// The newest readable copy of a save, falling back to backups.
  Future<String?> read(String id);

  Future<void> write(String id, String text);

  Future<void> delete(String id);
}

/// Saves as files in the app's support folder. Writes are atomic and the last
/// five versions are kept as backups (OFF-04).
class FileSaveStore implements SaveStore {
  FileSaveStore(this.directory);

  static const int backups = 5;

  static Future<FileSaveStore> open() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/worlds');
    await dir.create(recursive: true);
    return FileSaveStore(dir);
  }

  final Directory directory;

  File _main(String id) => File('${directory.path}/$id.json');

  File _backup(String id, int n) => File('${directory.path}/$id.bak$n');

  @override
  Future<List<SaveSummary>> list() async {
    final result = <SaveSummary>[];
    if (!directory.existsSync()) {
      return result;
    }
    for (final entity in directory.listSync()) {
      if (entity is! File || !entity.path.endsWith('.json')) {
        continue;
      }
      final name = entity.uri.pathSegments.last;
      final id = name.substring(0, name.length - '.json'.length);
      final text = await read(id);
      final summary = text == null ? null : SaveSummary.fromSave(id, text);
      if (summary != null) {
        result.add(summary);
      }
    }
    result.sort((a, b) => b.lastTime.compareTo(a.lastTime));
    return result;
  }

  @override
  Future<String?> read(String id) async {
    for (final file in [_main(id), for (var n = 1; n <= backups; n++) _backup(id, n)]) {
      if (!file.existsSync()) {
        continue;
      }
      final text = await file.readAsString();
      if (SaveSummary.fromSave(id, text) != null) {
        return text;
      }
    }
    return null;
  }

  @override
  Future<void> write(String id, String text) async {
    final temp = File('${directory.path}/$id.tmp');
    await temp.writeAsString(text, flush: true);
    for (var n = backups - 1; n >= 1; n--) {
      final from = _backup(id, n);
      if (from.existsSync()) {
        await from.rename(_backup(id, n + 1).path);
      }
    }
    final main = _main(id);
    if (main.existsSync()) {
      await main.rename(_backup(id, 1).path);
    }
    await temp.rename(main.path);
  }

  @override
  Future<void> delete(String id) async {
    for (final file in [_main(id), for (var n = 1; n <= backups; n++) _backup(id, n)]) {
      if (file.existsSync()) {
        await file.delete();
      }
    }
  }
}

/// Keeps saves in memory, for tests.
class MemorySaveStore implements SaveStore {
  final Map<String, String> files = {};

  @override
  Future<List<SaveSummary>> list() async => [
        for (final e in files.entries)
          if (SaveSummary.fromSave(e.key, e.value) case final summary?) summary,
      ];

  @override
  Future<String?> read(String id) async => files[id];

  @override
  Future<void> write(String id, String text) async => files[id] = text;

  @override
  Future<void> delete(String id) async => files.remove(id);
}
