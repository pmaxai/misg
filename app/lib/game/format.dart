import 'package:game_core/game_core.dart';
import 'package:intl/intl.dart';

String _two(int v) => v.toString().padLeft(2, '0');

/// A duration such as `2d 4h`, `1h 05m`, `4m 12s` or `9s`.
String formatDuration(int ms) {
  if (ms <= 0) {
    return '0s';
  }
  final total = (ms / 1000).ceil();
  final days = total ~/ 86400;
  final hours = (total % 86400) ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  if (days > 0) {
    return '${days}d ${hours}h';
  }
  if (hours > 0) {
    return '${hours}h ${_two(minutes)}m';
  }
  if (minutes > 0) {
    return '${minutes}m ${_two(seconds)}s';
  }
  return '${seconds}s';
}

/// A whole amount with grouping, such as `12,340`.
String formatAmount(num value, [String? locale]) => NumberFormat.decimalPattern(locale).format(value.floor());

/// A signed rate such as `+32` or `-4.5`.
String formatRate(double value, [String? locale]) {
  final rounded = value.abs() >= 10 ? value.roundToDouble() : (value * 10).round() / 10;
  final text = NumberFormat.decimalPattern(locale).format(rounded);
  return rounded > 0 ? '+$text' : text;
}

/// Text in the player's language.
String tr(LocalizedText text, String languageCode) => text.of(languageCode);
