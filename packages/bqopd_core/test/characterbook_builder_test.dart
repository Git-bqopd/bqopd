import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('CharacterbookBuilder', () {
    test('flatplan enforces exact 24-page saddle-stitch budget and zero interior double-ad spreads', () {
      const plan = CharacterbookBuilder.flatplan;
      expect(plan.length, 24);

      for (int i = 0; i < 24; i++) {
        expect(plan[i].pageNumber, i + 1);
      }

      final covers = plan.where((s) => s.kind == CharacterbookSlotKind.cover).length;
      final indicias = plan.where((s) => s.kind == CharacterbookSlotKind.indiciaToc).length;
      final ads = plan.where((s) => s.kind == CharacterbookSlotKind.ad).length;
      final content = plan
          .where(
            (s) =>
                s.kind == CharacterbookSlotKind.content ||
                s.kind == CharacterbookSlotKind.centerfoldSheet,
          )
          .length;

      expect(covers, 1);
      expect(indicias, 1);
      expect(ads, 8);
      expect(content, 14);

      // Centerfold pp. 12–13 must be the 2-page writable Character Sheet
      expect(plan[11].kind, CharacterbookSlotKind.centerfoldSheet);
      expect(plan[12].kind, CharacterbookSlotKind.centerfoldSheet);

      // Check every interior spread (2-3, 4-5, ..., 22-23): never two ads facing each other
      for (int leftPage = 2; leftPage <= 22; leftPage += 2) {
        final left = plan[leftPage - 1];
        final right = plan[leftPage];
        final bothAds =
            left.kind == CharacterbookSlotKind.ad &&
            right.kind == CharacterbookSlotKind.ad;
        expect(
          bothAds,
          isFalse,
          reason: 'Spread pp. $leftPage–${leftPage + 1} should not be a double-ad spread',
        );
      }
    });

    test('builds 24 valid 5:8 SVG + Markdown pages from a seeded WorldEntity', () {
      final world = TerminalWorldEngine.seedSector7G();
      final player = world.entities.values.firstWhere(
        (e) => e.role == EntityRole.player,
      );

      final draft = CharacterbookDraft.fromWorldEntity(player, world);
      final pages = CharacterbookBuilder.build24Pages(draft);

      expect(pages.length, 24);
      expect(draft.bookTitle, 'The ${player.handle} Characterbook');

      for (int i = 0; i < 24; i++) {
        final page = pages[i];
        expect(page.pageNumber, i + 1);
        expect(page.is5x8, isTrue);
        expect(page.imageUrl, startsWith('data:image/svg+xml;utf8,'));
        expect(page.text, isNotEmpty);
        expect(page.textHtml, isNotEmpty);
        if (page.pageNumber == 1) {
          expect(page.spreadPosition, 'cover');
        } else if (page.pageNumber == 24) {
          expect(page.spreadPosition, 'back');
        } else {
          expect(
            page.spreadPosition,
            page.pageNumber.isEven ? 'left' : 'right',
          );
        }
      }

      // Verify Centerfold Left & Right pages contain the character name and Edition info
      final p12Svg = Uri.decodeComponent(pages[11].imageUrl ?? '');
      final p13Svg = Uri.decodeComponent(pages[12].imageUrl ?? '');
      expect(p12Svg, contains(player.handle.toUpperCase()));
      expect(p12Svg, contains('CENTERFOLD CHARACTER SHEET (L)'));
      expect(p13Svg, contains('PRINT THIS 2P SPREAD ANYTIME'));
    });

    test('copyWith updates edition, name, and custom fuzzy rules in compiled output', () {
      const base = CharacterbookDraft(
        entityId: 'p_nova',
        characterName: 'Nova',
        archetype: 'Courier',
        editionNumber: 1,
      );
      final updated = base.copyWith(
        characterName: 'Nova-9',
        editionNumber: 3,
        howToPlayRules: const ['Roll 2d6 + Stat. 10+ is a clean hit.'],
      );
      final pages = CharacterbookBuilder.build24Pages(updated);

      final coverSvg = Uri.decodeComponent(pages[0].imageUrl ?? '');
      final rulesSvg = Uri.decodeComponent(pages[5].imageUrl ?? '');
      expect(coverSvg, contains('NOVA-9'));
      expect(coverSvg, contains('EDITION 03'));
      expect(rulesSvg, contains('Roll 2d6 + Stat.'));
    });
  });
}
