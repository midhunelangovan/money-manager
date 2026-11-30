import 'package:flutter/widgets.dart';

/// Shared focus-management helpers for consistent keyboard and focus behavior.
class FocusUtils {
  const FocusUtils._();

  /// Safely unfocuses the current primary focus node if one is focused.
  ///
  /// Use this before opening modal sheets, dialogs, pickers, or pushing routes
  /// so Flutter's focus restoration does not unexpectedly re-open the keyboard
  /// when returning, and for global tap-outside dismissal.
  static void unfocus() {
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus != null && primaryFocus.hasFocus) {
      primaryFocus.unfocus();
    }
  }
}
