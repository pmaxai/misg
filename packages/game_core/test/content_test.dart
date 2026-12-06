import 'dart:convert';

import 'package:game_content/game_content.dart';
import 'package:game_core/game_core.dart';
import 'package:test/test.dart';

import 'helpers.dart';

Matcher throwsFormat(String part) =>
    throwsA(isA<FormatError>().having((e) => e.toString(), 'message', contains(part)));

void main() {
  group('real content', () {
    final content = loadContent();

    test('loads every file and records its version', () {
      expect(content.version, contentVersion);
      expect(content.buildings.keys, containsAll(['town_hall', 'warehouse', 'academy', 'barracks', 'wall', 'chapel']));
      expect(content.units.keys, containsAll(['spearman', 'swordsman', 'axeman', 'scout']));
      expect(content.sites.keys, containsAll(['forest', 'quarry', 'mine', 'vineyard', 'marble_quarry', 'silver_mine']));
      expect(content.townResources, containsAll(['wood', 'stone', 'iron', 'wine', 'marble', 'silver']));
      expect(content.townResources, isNot(contains('gold')));
      expect(content.branches.keys, contains('seafaring'));
      expect(content.worldSizes.keys, containsAll(['small', 'medium', 'large']));
      expect(content.balance.speeds, [1, 2, 4, 8]);
    });

    test('buildings are sorted by slot', () {
      final slots = [for (final b in content.buildingsBySlot) b.slot];
      expect(slots, [...slots]..sort());
    });

    test('building costs and times grow by level', () {
      final hall = content.building('town_hall');
      expect(hall.costFor(1), {'wood': 160, 'stone': 60});
      expect(hall.costFor(2), {'wood': 208, 'stone': 78});
      expect(hall.secondsFor(1), 300);
      expect(hall.secondsFor(2), closeTo(375, 1e-9));
      expect(hall.effect(BuildingEffects.citizenCap, 1), 70);
      expect(hall.effect('missing', 3, fallback: 7), 7);
    });

    test('formulas are linear or geometric', () {
      const linear = LevelFormula(base: 10, perLevel: 6);
      expect(linear.at(0), 10);
      expect(linear.at(3), 28);
      const geometric = LevelFormula(base: 1000, factor: 1.25);
      expect(geometric.at(0), 1000);
      expect(geometric.at(2), closeTo(1562.5, 1e-9));
    });

    test('sites need more wood per level', () {
      final forest = content.site('forest');
      expect(forest.maxWorkers(1), 16);
      expect(forest.woodFor(2), 250);
      expect(forest.woodFor(3), 375);
      expect(forest.secondsFor(2), 1800);
    });

    test('scouts are recognised', () {
      expect(content.unit('scout').isScout, isTrue);
      expect(content.unit('spearman').isScout, isFalse);
    });

    test('unknown ids throw', () {
      expect(() => content.building('nope'), throwsArgumentError);
      expect(() => content.unit('nope'), throwsArgumentError);
      expect(() => content.site('nope'), throwsArgumentError);
      expect(() => content.tech('nope'), throwsArgumentError);
      expect(content.tech('tools').effects[TechEffects.productionBonus], 0.1);
    });

    test('localized text falls back to English', () {
      const text = LocalizedText({'en': 'Wood', 'de': 'Holz'});
      expect(text.of('de'), 'Holz');
      expect(text.of('fr'), 'Wood');
      expect(text.en, 'Wood');
      expect(const LocalizedText({}).of('en'), '');
    });

    test('requirements can be empty', () {
      expect(const Requirements().isEmpty, isTrue);
      expect(content.building('academy').requires.isEmpty, isFalse);
    });
  });

  group('content errors', () {
    test('a missing file is reported', () {
      final files = Map.of(contentFiles)..remove('units');
      expect(() => GameContent.parse(files), throwsFormat('units.json" is missing'));
    });

    test('invalid JSON is reported', () {
      final files = Map.of(contentFiles)..['units'] = '{ nope';
      expect(() => GameContent.parse(files), throwsFormat('units.json is not valid JSON'));
    });

    test('wrong value types are reported with their path', () {
      final files = contentJson();
      ((files['units']!['units']! as List<Object?>).first as Map<String, Object?>)['attack'] = 'strong';
      expect(() => parseEdited(files), throwsFormat('units.units[0].attack: expected a number'));
    });

    test('unknown references are collected', () {
      final files = contentJson();
      final buildings = files['buildings']!['buildings']! as List<Object?>;
      ((buildings[2] as Map<String, Object?>)['requires'] as Map<String, Object?>)['buildings'] = {'castle': 1};
      (buildings[1] as Map<String, Object?>)['placement'] = 'moon';
      ((files['balance']!['foundTown']! as Map<String, Object?>)['resources'] as Map<String, Object?>)['gold'] = 1;
      ((files['balance']!['foundTown']! as Map<String, Object?>)['buildings'] as Map<String, Object?>)['keep'] = 1;
      ((buildings[3] as Map<String, Object?>)['cost'] as Map<String, Object?>)['base'] = {'gold': 10};
      (buildings[4] as Map<String, Object?>)['slot'] = 0;
      (buildings[5] as Map<String, Object?>)['startLevel'] = 99;
      final units = files['units']!['units']! as List<Object?>;
      (units[0] as Map<String, Object?>)['class'] = 'dragon';
      ((units[0] as Map<String, Object?>)['defense'] as Map<String, Object?>)['magic'] = 3;
      (units[1] as Map<String, Object?>)['requires'] = {
        'research': ['alchemy'],
      };
      final techs = files['research']!['technologies']! as List<Object?>;
      (techs[0] as Map<String, Object?>)['branch'] = 'magic';
      (techs[1] as Map<String, Object?>)['requires'] = ['nothing'];
      ((techs[2] as Map<String, Object?>)['effects'] as Map<String, Object?>)['flying'] = 1;
      final sites = files['sites']!['sites']! as List<Object?>;
      (sites[0] as Map<String, Object?>)['resource'] = 'gold';
      (files['resources']!['resources']! as List<Object?>).add({
        'id': 'mana',
        'name': {'en': 'Mana'},
        'scope': 'world',
      });
      ((files['balance']!['startingTown']! as Map<String, Object?>)['resources'] as Map<String, Object?>)['mana'] = 3;
      (files['balance']!['baseProductionPerHour']! as Map<String, Object?>)['research'] = 1;
      files['balance']!['speeds'] = [2, 4];
      final camp = files['barbarians']!['camp']! as Map<String, Object?>;
      (camp['troopsPerLevel'] as Map<String, Object?>)['dragon'] = 1;
      (camp['stockPerLevel'] as Map<String, Object?>)['gold'] = 1;
      files['world']!['sizes'] = [
        {'id': 'tiny', 'width': 64, 'height': 64, 'islands': 1},
      ];

      expect(
        () => parseEdited(files),
        throwsA(isA<FormatError>().having(
          (e) => e.message,
          'message',
          allOf([
            contains('requires unknown building "castle"'),
            contains('"gold" is not a town resource'),
            contains('slot 0 is used twice'),
            contains('startLevel above maxLevel'),
            contains('unknown class "dragon"'),
            contains('defence against unknown class "magic"'),
            contains('requires unknown technology "alchemy"'),
            contains('unknown branch "magic"'),
            contains('requires unknown technology "nothing"'),
            contains('unknown effect "flying"'),
            contains('scope must be town or empire'),
            contains('starting town: "mana"'),
            contains('base production: "research"'),
            contains('speeds must include 1'),
            contains('unknown unit "dragon"'),
            contains('barbarian stock: "gold"'),
            contains('world size "medium" is required'),
            contains('unknown placement "moon"'),
            contains('new town: "gold"'),
            contains('new town: unknown building "keep"'),
          ]),
        )),
      );
    });

    test('the town hall and warehouse are required', () {
      final files = contentJson();
      final buildings = files['buildings']!['buildings']! as List<Object?>;
      buildings.removeWhere((b) => (b as Map<String, Object?>)['id'] == 'warehouse');
      expect(() => parseEdited(files), throwsFormat('"warehouse" is required by the rules'));
    });
  });

  group('JsonReader', () {
    final reader = JsonReader.of(
      jsonDecode('{"s":"x","i":3,"f":2.0,"d":1.5,"b":true,"o":{"k":1},"l":[1,"a"],"n":null,"ls":["a","b"]}'),
      'root',
    );

    test('reads typed values', () {
      expect(reader.string('s'), 'x');
      expect(reader.optString('missing'), isNull);
      expect(reader.integer('i'), 3);
      expect(reader.integer('f'), 2);
      expect(reader.optInt('missing', 9), 9);
      expect(reader.optNullableInt('i'), 3);
      expect(reader.optNullableInt('n'), isNull);
      expect(reader.number('d'), 1.5);
      expect(reader.optNumber('missing', 4), 4);
      expect(reader.optNullableNumber('missing'), isNull);
      expect(reader.boolean('b'), isTrue);
      expect(reader.optBool('missing', false), isFalse);
      expect(reader.object('o').integer('k'), 1);
      expect(reader.optObject('missing'), isNull);
      expect(reader.list('l'), hasLength(2));
      expect(reader.optList('missing'), isEmpty);
      expect(reader.strings('ls'), ['a', 'b']);
      expect(reader.intMap('o'), {'k': 1});
      expect(reader.numberMap('o'), {'k': 1.0});
      expect(reader.intMap('missing'), isEmpty);
      expect(reader.numberMap('missing'), isEmpty);
      expect(reader.raw('s'), 'x');
      expect(reader.has('n'), isFalse);
    });

    test('reports wrong types with the path', () {
      expect(() => reader.string('i'), throwsFormat(r'root.i: expected a string'));
      expect(() => reader.integer('d'), throwsFormat('expected an integer'));
      expect(() => reader.number('s'), throwsFormat('expected a number'));
      expect(() => reader.boolean('s'), throwsFormat('expected true or false'));
      expect(() => reader.list('s'), throwsFormat('expected a list'));
      expect(() => reader.object('s'), throwsFormat('expected an object'));
      expect(() => reader.strings('l'), throwsFormat('root.l[0]: expected a string'));
      expect(() => JsonReader.of(<Object?, Object?>{'a': 1}, 'x').integer('a'), returnsNormally);
      expect(FormatError('boom').toString(), 'FormatError: boom');
    });
  });
}
