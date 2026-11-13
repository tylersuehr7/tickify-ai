/// Finishes: hidden whole looks for the app (a tint, an accent, and a touch of pattern on the window frame), found
/// by clicking the version in Settings › About five times. The app only knows a [Finish]; what each one is lives
/// beside this file.
library;

import 'package:flutter/widgets.dart';

import 'guitar_stripes.dart';

/// A whole look: the frame's tint, the accent, what is painted on the frame, and its swatch in Settings.
abstract class Finish {
  /// Creates a finish.
  const Finish();

  /// Stored in the settings file.
  String get id;

  /// Shown in Settings.
  String get name;

  /// The hue the frame, canvas and panels are tinted from (as a background preset's).
  Color get tint;

  /// The accent on [brightness] (light enough on dark, deep enough on light).
  Color accentOn(Brightness brightness);

  /// What is painted on the window frame, under everything (the canvas covers the middle).
  CustomPainter frame({required bool dark});

  /// What fills its swatch in Settings.
  CustomPainter swatch();
}

/// Every finish, in the order Settings shows them.
const List<Finish> finishes = guitarFinishes;
