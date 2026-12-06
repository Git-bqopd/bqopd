import 'package:bqopd_core/bqopd_core.dart';
import 'package:bqopd_web/components/social_toolbar.dart';
import 'package:test/test.dart';

void main() {
  group('SocialToolbar.isGuestReadableBonusRow', () {
    test('allows guests to open read-only reader panels', () {
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.youtube), isTrue);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.entities), isTrue);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.indicia), isTrue);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.tags), isTrue);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.terminal), isTrue);
    });

    test('keeps auth gate on state-mutating / settings panels', () {
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.settings), isFalse);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.editText), isFalse);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.linkedText), isFalse);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.credits), isFalse);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.newPage), isFalse);
      expect(SocialToolbar.isGuestReadableBonusRow(BonusRowType.rawText), isFalse);
    });
  });
}
