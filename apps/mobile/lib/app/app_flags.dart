import 'package:flutter/foundation.dart';

/// Build-time feature flags (CLAUDE.md rule 12: unfinished work stays
/// behind a flag).
abstract final class AppFlags {
  /// Shows a way to open the dashboard UI without signing in. Debug builds
  /// only: sign-in is not connected yet (Phase 1.2), and release builds must
  /// never skip it.
  static const bool dashboardPreview = kDebugMode;
}
