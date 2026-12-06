import 'package:bqopd_core/bqopd_core.dart';
import 'package:bqopd_web/repositories/web_user_repository.dart';
import 'package:test/test.dart';

void main() {
  group('WebUserRepository.mergeAccountWithRoles', () {
    test('grants terminalGM from roles/{uid} mirror even when Users/{uid} lacks it', () {
      final userData = <String, dynamic>{
        'email': 'bqopd@example.com',
        'role': 'admin',
        'roles': ['admin'],
        'isAdmin': true,
      };
      final rolesData = <String, dynamic>{
        'admin': true,
        'moderator': true,
        'curator': true,
        'terminalGM': true,
      };

      final merged = WebUserRepository.mergeAccountWithRoles(userData, rolesData);
      final account = UserAccount.fromMap('WyPQ4yYfj4PS2OJ0JTyaVHYXRI53', merged);

      expect(account.isAdmin, isTrue);
      expect(account.isModerator, isTrue);
      expect(account.isCuratorRole, isTrue);
      expect(account.isTerminalGM, isTrue);
      expect(account.roles, containsAll(['admin', 'moderator', 'curator', 'terminalGM']));
    });

    test('revokes capability roles when roles/{uid} explicitly sets them false', () {
      final userData = <String, dynamic>{
        'email': 'staff@example.com',
        'role': 'admin',
        'roles': ['admin', 'terminalGM'],
        'isAdmin': true,
        'isTerminalGM': true,
      };
      final rolesData = <String, dynamic>{
        'admin': false,
        'moderator': false,
        'curator': false,
        'terminalGM': false,
      };

      final merged = WebUserRepository.mergeAccountWithRoles(userData, rolesData);
      final account = UserAccount.fromMap('uid_123', merged);

      expect(account.isAdmin, isFalse);
      expect(account.isModerator, isFalse);
      expect(account.isCuratorRole, isFalse);
      expect(account.isTerminalGM, isFalse);
      expect(account.roles, isEmpty);
    });

    test('falls back to tokenClaims when roles/{uid} is absent', () {
      final userData = <String, dynamic>{
        'email': 'gm@example.com',
      };
      final tokenClaims = <String, dynamic>{
        'terminalGM': true,
      };

      final merged = WebUserRepository.mergeAccountWithRoles(
        userData,
        null,
        tokenClaims,
      );
      final account = UserAccount.fromMap('uid_gm', merged);

      expect(account.isTerminalGM, isTrue);
      expect(account.isAdmin, isFalse);
    });

    test('ignores self-asserted Users/{uid} roles when neither roles/{uid} nor tokenClaims grant them', () {
      final userData = <String, dynamic>{
        'email': 'spoof@example.com',
        'role': 'admin',
        'roles': ['admin', 'moderator', 'curator', 'terminalGM'],
        'isAdmin': true,
        'isModerator': true,
        'isCurator': true,
        'isTerminalGM': true,
        'firstName': 'Kevin',
      };

      final merged = WebUserRepository.mergeAccountWithRoles(userData, null, null);
      final account = UserAccount.fromMap('uid_spoof', merged);

      expect(account.isAdmin, isFalse);
      expect(account.isModerator, isFalse);
      expect(account.isCuratorRole, isFalse);
      expect(account.isCurator, isFalse);
      expect(account.isTerminalGM, isFalse);
      expect(account.roles, isEmpty);
      expect(account.role, equals('user'));
      expect(account.firstName, equals('Kevin'));
    });

    test('ignores self-asserted Users/{uid} roles when tokenClaims lacks them', () {
      final userData = <String, dynamic>{
        'email': 'spoof2@example.com',
        'role': 'admin',
        'isAdmin': true,
      };
      final tokenClaims = <String, dynamic>{'email_verified': true};

      final merged = WebUserRepository.mergeAccountWithRoles(
        userData,
        null,
        tokenClaims,
      );
      final account = UserAccount.fromMap('uid_spoof2', merged);

      expect(account.isAdmin, isFalse);
      expect(account.roles, isEmpty);
    });
  });
}
