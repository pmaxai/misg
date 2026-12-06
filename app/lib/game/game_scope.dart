import 'package:flutter/widgets.dart';

import 'art.dart';
import 'game_controller.dart';

/// Makes the [GameController] and the art catalogue available to every widget.
class GameScope extends InheritedNotifier<GameController> {
  const GameScope({super.key, required GameController controller, required this.art, required super.child})
      : super(notifier: controller);

  final ArtCatalog art;

  static GameScope _of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<GameScope>();
    assert(scope != null, 'No GameScope above this widget');
    return scope!;
  }

  /// The controller; the calling widget rebuilds when the world changes.
  static GameController of(BuildContext context) => _of(context).notifier!;

  static ArtCatalog artOf(BuildContext context) => _of(context).art;

  /// The controller without listening, for callbacks.
  static GameController read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<GameScope>();
    return scope!.notifier!;
  }
}
