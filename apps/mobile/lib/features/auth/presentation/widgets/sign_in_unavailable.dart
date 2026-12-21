import 'package:flutter/material.dart';

/// Tells the user that sign-in is not connected in this build.
///
/// Authentication arrives in Phase 1.2 (DEVELOPMENT_ROADMAP). Until then the
/// forms validate input but send nothing anywhere and store nothing.
void showSignInUnavailable(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text("Sign-in isn't available in this preview build yet."),
      ),
    );
}
