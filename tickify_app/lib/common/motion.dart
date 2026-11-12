import 'dart:io';

import 'package:flutter/widgets.dart';

/// Whether endless ambient motion (drifting light, floating marks) runs: not under `flutter test`, where an animation
/// that never ends never settles, and not when the system asks for reduced motion. Entrances, which end, always run.
bool ambientMotion(BuildContext context) =>
    !Platform.environment.containsKey('FLUTTER_TEST') && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

/// [c] turned [degrees] round the colour wheel: the accent's neighbours, for illustrations that follow it.
Color hueShift(Color c, double degrees) {
  final h = HSLColor.fromColor(c);
  return h.withHue((h.hue + degrees) % 360).toColor();
}
