/// Small helpers for reading and writing JSON with clear error messages.
library;

/// Thrown when JSON data (content or a save) does not have the expected shape.
class FormatError implements Exception {
  FormatError(this.message);

  final String message;

  @override
  String toString() => 'FormatError: $message';
}

/// Typed access to a JSON object, reporting the path of any bad value.
class JsonReader {
  JsonReader(this.map, [this.path = r'$']);

  /// Reads [value] as a JSON object.
  factory JsonReader.of(Object? value, String path) {
    if (value is Map<String, Object?>) {
      return JsonReader(value, path);
    }
    if (value is Map<Object?, Object?>) {
      return JsonReader(value.cast<String, Object?>(), path);
    }
    throw FormatError('$path: expected an object');
  }

  final Map<String, Object?> map;
  final String path;

  bool has(String key) => map.containsKey(key) && map[key] != null;

  Object? raw(String key) => map[key];

  String string(String key) {
    final value = map[key];
    if (value is String) {
      return value;
    }
    throw FormatError('$path.$key: expected a string');
  }

  String? optString(String key) => has(key) ? string(key) : null;

  int integer(String key) {
    final value = map[key];
    if (value is int) {
      return value;
    }
    if (value is double && value == value.roundToDouble()) {
      return value.toInt();
    }
    throw FormatError('$path.$key: expected an integer');
  }

  int optInt(String key, int fallback) => has(key) ? integer(key) : fallback;

  int? optNullableInt(String key) => has(key) ? integer(key) : null;

  double number(String key) {
    final value = map[key];
    if (value is num) {
      return value.toDouble();
    }
    throw FormatError('$path.$key: expected a number');
  }

  double optNumber(String key, double fallback) => has(key) ? number(key) : fallback;

  double? optNullableNumber(String key) => has(key) ? number(key) : null;

  bool boolean(String key) {
    final value = map[key];
    if (value is bool) {
      return value;
    }
    throw FormatError('$path.$key: expected true or false');
  }

  bool optBool(String key, bool fallback) => has(key) ? boolean(key) : fallback;

  JsonReader object(String key) => JsonReader.of(map[key], '$path.$key');

  JsonReader? optObject(String key) => has(key) ? object(key) : null;

  List<Object?> list(String key) {
    final value = map[key];
    if (value is List) {
      return value.cast<Object?>();
    }
    throw FormatError('$path.$key: expected a list');
  }

  List<Object?> optList(String key) => has(key) ? list(key) : const <Object?>[];

  /// A list of objects.
  List<JsonReader> objects(String key) {
    final items = list(key);
    return [for (var i = 0; i < items.length; i++) JsonReader.of(items[i], '$path.$key[$i]')];
  }

  List<String> strings(String key) {
    final items = optList(key);
    return [
      for (var i = 0; i < items.length; i++)
        items[i] is String ? items[i]! as String : throw FormatError('$path.$key[$i]: expected a string'),
    ];
  }

  /// An object whose values are all integers.
  Map<String, int> intMap(String key) {
    if (!has(key)) {
      return <String, int>{};
    }
    final reader = object(key);
    return {for (final entry in reader.map.keys) entry: reader.integer(entry)};
  }

  /// An object whose values are all numbers.
  Map<String, double> numberMap(String key) {
    if (!has(key)) {
      return <String, double>{};
    }
    final reader = object(key);
    return {for (final entry in reader.map.keys) entry: reader.number(entry)};
  }
}

/// Copies a map of numbers into a JSON-ready map, dropping zero values.
Map<String, Object?> numbersToJson(Map<String, num> values) => {
      for (final entry in values.entries)
        if (entry.value != 0) entry.key: entry.value,
    };
