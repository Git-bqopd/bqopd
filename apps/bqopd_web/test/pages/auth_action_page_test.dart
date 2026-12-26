import 'package:bqopd_web/pages/auth_action_page.dart';
import 'package:test/test.dart';

void main() {
  group('AuthActionPage.formatActionError', () {
    test('maps expired and invalid action codes to friendly copy', () {
      expect(
        AuthActionPage.formatActionError(Exception('auth/expired-action-code')),
        contains('expired'),
      );
      expect(
        AuthActionPage.formatActionError(Exception('auth/invalid-action-code')),
        contains('invalid or has already been used'),
      );
      expect(
        AuthActionPage.formatActionError(Exception('auth/weak-password')),
        contains('6 characters'),
      );
    });

    test('strips Exception and Firebase prefixes for unknown errors', () {
      expect(
        AuthActionPage.formatActionError(Exception('Firebase: Something went wrong')),
        'Something went wrong',
      );
    });
  });

  group('AuthActionPage.safeContinueHref', () {
    test('allows relative same-origin paths and https://bqopd.com URLs', () {
      expect(AuthActionPage.safeContinueHref('/edit-info'), '/edit-info');
      expect(
        AuthActionPage.safeContinueHref('https://bqopd.com/QrNsbYA'),
        'https://bqopd.com/QrNsbYA',
      );
      expect(
        AuthActionPage.safeContinueHref('https://www.bqopd.com/'),
        'https://www.bqopd.com/',
      );
    });

    test('blocks protocol-relative, javascript:, http:, and external URLs', () {
      expect(AuthActionPage.safeContinueHref('//evil.example'), isNull);
      expect(AuthActionPage.safeContinueHref('https://evil.example/phish'), isNull);
      expect(AuthActionPage.safeContinueHref('http://bqopd.com/'), isNull);
      expect(AuthActionPage.safeContinueHref('javascript:alert(1)'), isNull);
      expect(AuthActionPage.safeContinueHref(''), isNull);
    });
  });
}
