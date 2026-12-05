import 'package:flutter/widgets.dart';

/// Shared spacing for ordinary screens; photo-first layouts can be tighter.
abstract final class UiSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double control = 48;
  static const double radius = 12;
  static const page = EdgeInsets.fromLTRB(lg, sm, lg, xl);
  static const panel = EdgeInsets.all(lg);
  static const sectionHeader = EdgeInsets.fromLTRB(lg, sm, lg, md);
  static const sectionBody = EdgeInsets.fromLTRB(lg, 0, lg, xl);
}
