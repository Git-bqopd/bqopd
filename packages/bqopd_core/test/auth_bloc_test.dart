import 'dart:async';

import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

class _FakeAuthRepository implements IAuthRepository {
  final StreamController<AuthUser?> _controller =
      StreamController<AuthUser?>.broadcast();
  String? lastResetEmail;
  Object? resetError;

  @override
  Stream<AuthUser?> get authStateChanges => _controller.stream;

  @override
  AuthUser? get currentUser => null;

  @override
  Future<void> login(String email, String password) async {}

  @override
  Future<void> logout() async {}

  @override
  Future<void> register({
    required String email,
    required String password,
    required String username,
  }) async {}

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    lastResetEmail = email;
    if (resetError != null) {
      throw resetError!;
    }
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  group('AuthBloc PasswordResetRequested', () {
    late _FakeAuthRepository repository;
    late AuthBloc bloc;

    setUp(() {
      repository = _FakeAuthRepository();
      bloc = AuthBloc(repository: repository);
    });

    tearDown(() async {
      await bloc.close();
      await repository.dispose();
    });

    test('emits loading then passwordResetSent with trimmed email on success',
        () async {
      final emitted = <AuthState>[];
      final sub = bloc.stream.listen(emitted.add);

      bloc.add(PasswordResetRequested('  reader@example.com  '));
      await Future<void>.delayed(Duration.zero);

      expect(repository.lastResetEmail, equals('reader@example.com'));
      expect(emitted, [
        const AuthState(status: AuthStatus.loading),
        const AuthState(
          status: AuthStatus.passwordResetSent,
          infoMessage: AuthBloc.passwordResetConfirmationMessage,
        ),
      ]);

      await sub.cancel();
    });

    test('emits passwordResetSent without leaking user existence on user-not-found',
        () async {
      repository.resetError =
          Exception('FirebaseError: (auth/user-not-found).');
      final emitted = <AuthState>[];
      final sub = bloc.stream.listen(emitted.add);

      bloc.add(PasswordResetRequested('missing@example.com'));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, [
        const AuthState(status: AuthStatus.loading),
        const AuthState(
          status: AuthStatus.passwordResetSent,
          infoMessage: AuthBloc.passwordResetConfirmationMessage,
        ),
      ]);

      await sub.cancel();
    });

    test('emits failure when email is blank', () async {
      final emitted = <AuthState>[];
      final sub = bloc.stream.listen(emitted.add);

      bloc.add(PasswordResetRequested('   '));
      await Future<void>.delayed(Duration.zero);

      expect(repository.lastResetEmail, isNull);
      expect(emitted, [
        const AuthState(
          status: AuthStatus.failure,
          errorMessage: 'Please enter your email address.',
        ),
      ]);

      await sub.cancel();
    });

    test('emits failure on other repository errors', () async {
      repository.resetError = Exception('FirebaseError: (auth/invalid-email).');
      final emitted = <AuthState>[];
      final sub = bloc.stream.listen(emitted.add);

      bloc.add(PasswordResetRequested('bad-email'));
      await Future<void>.delayed(Duration.zero);

      expect(emitted.length, equals(2));
      expect(emitted.first, const AuthState(status: AuthStatus.loading));
      expect(emitted.last.status, equals(AuthStatus.failure));
      expect(emitted.last.errorMessage, contains('auth/invalid-email'));

      await sub.cancel();
    });
  });

  group('AuthBloc AuthUserChanged', () {
    late _FakeAuthRepository repository;
    late AuthBloc bloc;

    setUp(() {
      repository = _FakeAuthRepository();
      bloc = AuthBloc(repository: repository);
    });

    tearDown(() async {
      await bloc.close();
      await repository.dispose();
    });

    test('emits unauthenticated for anonymous users', () async {
      final emitted = <AuthState>[];
      final sub = bloc.stream.listen(emitted.add);

      bloc.add(AuthUserChanged(const AuthUser(uid: 'anon_clone_1', isAnonymous: true)));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, [const AuthState(status: AuthStatus.unauthenticated)]);

      await sub.cancel();
    });

    test('emits authenticated for registered users', () async {
      const user = AuthUser(uid: 'user_1', email: 'reader@example.com');
      final emitted = <AuthState>[];
      final sub = bloc.stream.listen(emitted.add);

      bloc.add(AuthUserChanged(user));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, [const AuthState(status: AuthStatus.authenticated, user: user)]);

      await sub.cancel();
    });
  });
}
