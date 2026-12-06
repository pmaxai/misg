import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';
import 'package:misg/game/art.dart';
import 'package:misg/game/format.dart';
import 'package:misg/services/services.dart';

void main() {
  group('formatting', () {
    test('durations', () {
      expect(formatDuration(0), '0s');
      expect(formatDuration(9000), '9s');
      expect(formatDuration(252000), '4m 12s');
      expect(formatDuration(3900000), '1h 05m');
      expect(formatDuration(2 * 86400000 + 4 * 3600000), '2d 4h');
    });

    test('amounts and rates', () {
      expect(formatAmount(12340.7, 'en'), '12,340');
      expect(formatRate(32, 'en'), '+32');
      expect(formatRate(-4.54, 'en'), '-4.5');
      expect(formatRate(0, 'en'), '0');
    });
  });

  test('the art catalogue has an entry for every building and terrain', () {
    final art = ArtCatalog.fromJson(File('assets/art/manifest.json').readAsStringSync());
    final content = GameContent.parse(contentFiles, version: contentVersion);
    for (final id in content.buildings.keys) {
      expect(art.entry('building.$id'), isNotNull, reason: id);
    }
    for (final t in Terrain.values) {
      expect(art.entry('terrain.${t.name}'), isNotNull, reason: t.name);
    }
    expect(art.color('missing'), isNotNull);
    expect(ArtCatalog.fromJson('{"a": {"color": "#80FF0000"}}').color('a').a, closeTo(0x80 / 255, 0.01));
  });

  test('settings round trip', () {
    final settings = Settings(disabled: {NotifyCategory.storage}, lastWorldId: 'w1', showFps: true);
    final back = Settings.fromJson(settings.toJson());
    expect(back.enabled(NotifyCategory.storage), isFalse);
    expect(back.enabled(NotifyCategory.attacks), isTrue);
    expect(back.lastWorldId, 'w1');
    expect(back.showFps, isTrue);
    expect(Settings.fromJson({'disabledNotifications': ['nonsense']}).disabled, isEmpty);
  });

  group('file saves', () {
    late Directory dir;
    late FileSaveStore store;
    final content = GameContent.parse(contentFiles, version: contentVersion);

    setUp(() {
      dir = Directory.systemTemp.createTempSync('misg_saves');
      store = FileSaveStore(dir);
    });

    tearDown(() => dir.deleteSync(recursive: true));

    String saveText(int seed) => SaveFile.encode(
          Game.create(content: content, name: 'S$seed', seed: seed, speed: 1, now: 1700000000000, sizeId: 'small'),
        );

    test('writes atomically and keeps five backups', () async {
      for (var i = 0; i < 7; i++) {
        await store.write('w1', saveText(i));
      }
      expect(File('${dir.path}/w1.json').existsSync(), isTrue);
      expect(File('${dir.path}/w1.bak5').existsSync(), isTrue);
      expect(File('${dir.path}/w1.bak6').existsSync(), isFalse);
      expect(SaveSummary.fromSave('w1', (await store.read('w1'))!)!.name, 'S6');
      final list = await store.list();
      expect(list.single.id, 'w1');
    });

    test('falls back to a backup when the save is damaged', () async {
      await store.write('w2', saveText(1));
      await store.write('w2', saveText(2));
      File('${dir.path}/w2.json').writeAsStringSync('{broken');
      expect(SaveSummary.fromSave('w2', (await store.read('w2'))!)!.name, 'S1');
      await store.delete('w2');
      expect(await store.read('w2'), isNull);
      expect(SaveSummary.fromSave('x', 'nope'), isNull);
    });

    test('settings are kept in a file', () async {
      final settingsStore = FileSettingsStore(File('${dir.path}/settings.json'));
      expect((await settingsStore.load()).lastWorldId, isNull);
      await settingsStore.save(Settings(lastWorldId: 'w9'));
      expect((await settingsStore.load()).lastWorldId, 'w9');
    });
  });

  test('the developer clock adds its offset', () {
    final clock = GameClock(source: () => 100)..offsetMs = 50;
    expect(clock.now(), 150);
    expect(GameClock().now(), greaterThan(0));
  });
}
