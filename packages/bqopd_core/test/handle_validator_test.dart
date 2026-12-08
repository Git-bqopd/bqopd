import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('HandleValidator.validate', () {
    test('accepts standard handles within 3..30 chars', () {
      for (final h in ['abc', 'jane_doe', 'zine-99', '@ZineMaker2026', 'a_1']) {
        expect(
          HandleValidator.validate(h),
          isNull,
          reason: 'Expected "$h" to be valid',
        );
      }
    });

    test('rejects handles shorter than 3 or longer than 30 chars', () {
      expect(HandleValidator.validate(''), isNotNull);
      expect(HandleValidator.validate('a'), isNotNull);
      expect(HandleValidator.validate('ab'), isNotNull);
      expect(HandleValidator.validate('a' * 31), isNotNull);
      expect(HandleValidator.validate('a' * 30), isNull);
    });

    test('rejects leading or trailing hyphens and underscores', () {
      expect(HandleValidator.validate('_alice'), isNotNull);
      expect(HandleValidator.validate('alice_'), isNotNull);
      expect(HandleValidator.validate('-alice'), isNotNull);
      expect(HandleValidator.validate('alice-'), isNotNull);
    });

    test('rejects reserved route, brand, and system handles', () {
      for (final reserved in [
        'login',
        '@Login',
        'register',
        'profile',
        'edit-info',
        'publisher',
        'terminal',
        'reader',
        'editor',
        'curator',
        'admin',
        'bqopd',
        'support',
        'privacy',
        'terms',
        'api',
        'assets',
        'static',
      ]) {
        expect(
          HandleValidator.validate(reserved),
          isNotNull,
          reason: 'Expected reserved handle "$reserved" to be rejected',
        );
      }
    });
  });

  group('HandleValidator.suggest', () {
    test('filters out reserved or too-short displayName suggestions', () {
      expect(
        HandleValidator.suggest(displayName: 'Admin', email: 'jane.doe@example.com'),
        equals('janedoe'),
      );
      expect(
        HandleValidator.suggest(displayName: 'bqopd', email: 'support@bqopd.com'),
        equals(''),
      );
      expect(
        HandleValidator.suggest(displayName: 'Jane Doe'),
        equals('jane_doe'),
      );
    });
  });
}
