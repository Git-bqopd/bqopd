import 'package:bqopd_web/components/auth/auth_card.dart';
import 'package:test/test.dart';

void main() {
  group('AuthCard.normalizeHandle', () {
    test('trims, lowercases, strips leading @ and invalid characters', () {
      expect(AuthCard.normalizeHandle('  @Zine_Maker-99!  '), equals('zine_maker-99'));
      expect(AuthCard.normalizeHandle('@@@Alice'), equals('alice'));
      expect(AuthCard.normalizeHandle('   '), isEmpty);
      expect(AuthCard.normalizeHandle('!!!'), isEmpty);
    });
  });

  group('AuthCard.suggestHandle', () {
    test('prefers sanitized displayName when present', () {
      expect(
        AuthCard.suggestHandle(
          displayName: 'Jane Doe',
          email: 'jdoe@example.com',
        ),
        equals('jane_doe'),
      );
    });

    test('falls back to email local part when displayName is blank', () {
      expect(
        AuthCard.suggestHandle(
          displayName: '   ',
          email: 'Archival.Reader+1@example.com',
        ),
        equals('archivalreader1'),
      );
    });

    test('returns empty string when neither displayName nor email is usable', () {
      expect(AuthCard.suggestHandle(displayName: '', email: ''), isEmpty);
    });
  });

  group('AuthCard.formatAuthError', () {
    test('maps Firebase credential errors to friendly copy', () {
      expect(
        AuthCard.formatAuthError('FirebaseError: Firebase: Error (auth/invalid-credential).'),
        equals('Invalid email or password.'),
      );
      expect(
        AuthCard.formatAuthError('FirebaseError: The email address is already in use (auth/email-already-in-use).'),
        equals('An account with this email already exists.'),
      );
      expect(
        AuthCard.formatAuthError('Firebase: Popup closed (auth/popup-closed-by-user).'),
        equals('Google sign-in was cancelled.'),
      );
      expect(
        AuthCard.formatAuthError('Firebase: Redirect cancelled (auth/redirect-cancelled-by-user).'),
        equals('Google sign-in was cancelled.'),
      );
      expect(
        AuthCard.formatAuthError('FirebaseError: Account exists (auth/account-exists-with-different-credential).'),
        equals('An account already exists with this email using a different sign-in method. Please sign in with your email and password instead.'),
      );
      expect(
        AuthCard.formatAuthError('Exception: An account already exists for alice@example.com using a different sign-in method (such as email & password). Please sign in with your email and password instead. (auth/account-exists-with-different-credential)'),
        equals('An account already exists for alice@example.com using a different sign-in method (such as email & password). Please sign in with your email and password instead.'),
      );
      expect(
        AuthCard.formatAuthError('FirebaseError: (auth/unauthorized-domain).'),
        equals('This domain is not authorized for Google sign-in yet.'),
      );
      expect(
        AuthCard.formatAuthError('FirebaseError: (auth/network-request-failed).'),
        equals('Network error. Please check your connection and try again.'),
      );
      expect(
        AuthCard.formatAuthError('FirebaseError: (auth/user-disabled).'),
        equals('This account has been disabled.'),
      );
    });

    test('strips Exception and Firebase prefixes for custom errors', () {
      expect(
        AuthCard.formatAuthError('Exception: Username @alice is already taken.'),
        equals('Username @alice is already taken.'),
      );
      expect(
        AuthCard.formatAuthError(null, fallback: 'Login failed.'),
        equals('Login failed.'),
      );
    });
  });
}
