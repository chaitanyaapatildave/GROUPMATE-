/// Client-side input checks for the sign-in forms. Pure Dart (no Flutter
/// imports). They only improve the user experience; the server and Firebase
/// Auth stay authoritative.
///
/// Each validator returns `null` when the input is valid, otherwise a
/// user-facing message.
abstract final class AuthValidators {
  static final RegExp _email = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$",
  );

  /// Indian mobile numbers: 10 digits starting with 6–9 (national format).
  ///
  /// Phone OTP is allowlisted to India (+91) only at launch (decision D-02).
  /// When another country is added, replace this with the libphonenumber-based
  /// package chosen in the Phase 1 ADR (ARCHITECTURE §4.3).
  static final RegExp _indianMobile = RegExp(r'^[6-9][0-9]{9}$');

  static const int maxEmailLength = 254;
  static const int maxNameLength = 50;

  static String? email(String? value) {
    final input = value?.trim() ?? '';
    if (input.isEmpty) return 'Enter your email address';
    if (input.length > maxEmailLength || !_email.hasMatch(input)) {
      return 'Enter a valid email address';
    }
    return null;
  }

  static String? displayName(String? value) {
    final input = value?.trim() ?? '';
    if (input.isEmpty) return 'Enter your name';
    if (input.length > maxNameLength) {
      return 'Use $maxNameLength characters or fewer';
    }
    return null;
  }

  static String? indianMobile(String? value) {
    final digits = (value ?? '').replaceAll(RegExp(r'[\s-]'), '');
    if (digits.isEmpty) return 'Enter your mobile number';
    if (!_indianMobile.hasMatch(digits)) {
      return 'Enter a valid 10-digit Indian mobile number';
    }
    return null;
  }
}
