import 'package:flutter_test/flutter_test.dart';
import 'package:groupmate_plus/features/auth/domain/auth_validators.dart';

void main() {
  group('AuthValidators.email', () {
    test('accepts valid addresses', () {
      for (final email in [
        'asha@example.com',
        'ravi.kumar+trip@mail.co.in',
        '  padded@example.org  ',
      ]) {
        expect(AuthValidators.email(email), isNull, reason: email);
      }
    });

    test('rejects empty and malformed addresses', () {
      expect(AuthValidators.email(null), 'Enter your email address');
      expect(AuthValidators.email('   '), 'Enter your email address');
      for (final email in ['plain', 'a@b', '@example.com', 'a b@example.com']) {
        expect(AuthValidators.email(email), isNotNull, reason: email);
      }
    });

    test('rejects addresses longer than 254 characters', () {
      final long = '${'a' * 250}@example.com';
      expect(AuthValidators.email(long), isNotNull);
    });
  });

  group('AuthValidators.displayName', () {
    test('accepts a trimmed name within the limit', () {
      expect(AuthValidators.displayName(' Priya '), isNull);
      expect(AuthValidators.displayName('a' * 50), isNull);
    });

    test('rejects empty and over-long names', () {
      expect(AuthValidators.displayName(''), 'Enter your name');
      expect(AuthValidators.displayName('a' * 51), isNotNull);
    });
  });

  group('AuthValidators.indianMobile', () {
    test('accepts 10-digit numbers starting with 6-9', () {
      for (final n in [
        '9876543210',
        '6000000000',
        '98765 43210',
        '98765-43210',
      ]) {
        expect(AuthValidators.indianMobile(n), isNull, reason: n);
      }
    });

    test('rejects wrong length, leading digit or characters', () {
      expect(AuthValidators.indianMobile(''), 'Enter your mobile number');
      for (final n in [
        '987654321',
        '98765432101',
        '5876543210',
        '98765abcde',
      ]) {
        expect(AuthValidators.indianMobile(n), isNotNull, reason: n);
      }
    });
  });
}
