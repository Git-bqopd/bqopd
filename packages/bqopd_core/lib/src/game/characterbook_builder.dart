import '../config/kenney_2d_tile_data_uris.dart';
import '../config/kenney_asset_catalog.dart';
import '../models/characterbook_models.dart';
import '../models/fanzine_page.dart';
import '../utils/text_html_renderer.dart';

/// Pure-Dart compiler that builds a complete **24-page saddle-stitched Characterbook**
/// (`1` Cover + `1` Indicia/Credits/TOC + `8` Ads + `14` Playable Pages, with a flat-lying
/// **2-page writable Character Sheet on Centerfold pp. 12–13**).
///
/// Every page outputs a crisp 5:8 (`500×800`) print-first SVG plate designed for
/// pencil write-in at a 4–6 player tabletop session, plus matching Markdown/HTML text.
class CharacterbookBuilder {
  const CharacterbookBuilder._();

  /// Canonical 24-page flatplan mapping (`p. 1` through `p. 24`), enforcing zero
  /// interior double-ad spreads and centering the 2-page Character Sheet on `pp. 12–13`.
  static const List<CharacterbookSlotSpec> flatplan = [
    CharacterbookSlotSpec(
      pageNumber: 1,
      kind: CharacterbookSlotKind.cover,
      label: 'Front Cover',
      shortLabel: 'Cover',
      zone: 'Cover',
    ),
    CharacterbookSlotSpec(
      pageNumber: 2,
      kind: CharacterbookSlotKind.indiciaToc,
      label: 'Indicia, Credits & Table of Contents',
      shortLabel: 'Indicia / TOC',
      zone: 'Frontmatter',
    ),
    CharacterbookSlotSpec(
      pageNumber: 3,
      kind: CharacterbookSlotKind.ad,
      label: 'Ad Slot #1',
      shortLabel: 'Ad #1',
      zone: 'Ad',
    ),
    CharacterbookSlotSpec(
      pageNumber: 4,
      kind: CharacterbookSlotKind.content,
      label: 'Who You Are (Dossier & Table QR)',
      shortLabel: '1. Who You Are',
      zone: 'Setup',
      contentIndexLabel: '1/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 5,
      kind: CharacterbookSlotKind.ad,
      label: 'Ad Slot #2',
      shortLabel: 'Ad #2',
      zone: 'Ad',
    ),
    CharacterbookSlotSpec(
      pageNumber: 6,
      kind: CharacterbookSlotKind.content,
      label: 'How to Play (Core Rules Loop)',
      shortLabel: '2. How to Play',
      zone: 'Mini-PHB',
      contentIndexLabel: '2/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 7,
      kind: CharacterbookSlotKind.content,
      label: 'Conflict & Action Cheat Sheet',
      shortLabel: '3. Conflict Rules',
      zone: 'Mini-PHB',
      contentIndexLabel: '3/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 8,
      kind: CharacterbookSlotKind.content,
      label: 'Your Unique Abilities & Moves',
      shortLabel: '4. Abilities',
      zone: 'Kit',
      contentIndexLabel: '4/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 9,
      kind: CharacterbookSlotKind.ad,
      label: 'Ad Slot #3',
      shortLabel: 'Ad #3',
      zone: 'Ad',
    ),
    CharacterbookSlotSpec(
      pageNumber: 10,
      kind: CharacterbookSlotKind.content,
      label: 'Gear, Loadout & Carrying',
      shortLabel: '5. Gear & Loadout',
      zone: 'Gear',
      contentIndexLabel: '5/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 11,
      kind: CharacterbookSlotKind.ad,
      label: 'Ad Slot #4',
      shortLabel: 'Ad #4',
      zone: 'Ad',
    ),
    CharacterbookSlotSpec(
      pageNumber: 12,
      kind: CharacterbookSlotKind.centerfoldSheet,
      label: 'Character Sheet (Left: Stats & Vitals)',
      shortLabel: '6. Sheet (L)',
      zone: 'Centerfold',
      contentIndexLabel: '6/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 13,
      kind: CharacterbookSlotKind.centerfoldSheet,
      label: 'Character Sheet (Right: Kit & Status)',
      shortLabel: '7. Sheet (R)',
      zone: 'Centerfold',
      contentIndexLabel: '7/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 14,
      kind: CharacterbookSlotKind.content,
      label: 'Your Contacts (Personal Rolodex)',
      shortLabel: '8. Contacts',
      zone: 'World',
      contentIndexLabel: '8/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 15,
      kind: CharacterbookSlotKind.content,
      label: 'Your Slice of the World (Map & Rumors)',
      shortLabel: '9. Local World',
      zone: 'World',
      contentIndexLabel: '9/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 16,
      kind: CharacterbookSlotKind.content,
      label: 'The Crew / Your Table (Future: Live Index)',
      shortLabel: '10. Your Table',
      zone: 'Table',
      contentIndexLabel: '10/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 17,
      kind: CharacterbookSlotKind.ad,
      label: 'Ad Slot #5',
      shortLabel: 'Ad #5',
      zone: 'Ad',
    ),
    CharacterbookSlotSpec(
      pageNumber: 18,
      kind: CharacterbookSlotKind.content,
      label: 'Advancement & Next Upgrades',
      shortLabel: '11. Advancement',
      zone: 'Growth',
      contentIndexLabel: '11/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 19,
      kind: CharacterbookSlotKind.content,
      label: 'Downtime & Roll-Up Checklist',
      shortLabel: '12. Downtime',
      zone: 'Growth',
      contentIndexLabel: '12/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 20,
      kind: CharacterbookSlotKind.content,
      label: 'Session Log (Pencil Journal)',
      shortLabel: '13. Session Log',
      zone: 'Journal',
      contentIndexLabel: '13/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 21,
      kind: CharacterbookSlotKind.ad,
      label: 'Ad Slot #6',
      shortLabel: 'Ad #6',
      zone: 'Ad',
    ),
    CharacterbookSlotSpec(
      pageNumber: 22,
      kind: CharacterbookSlotKind.content,
      label: 'Field Notes, Sketches & Loot Overflow',
      shortLabel: '14. Field Notes',
      zone: 'Notes',
      contentIndexLabel: '14/14',
    ),
    CharacterbookSlotSpec(
      pageNumber: 23,
      kind: CharacterbookSlotKind.ad,
      label: 'Ad Slot #7 (Inside Back Cover)',
      shortLabel: 'Ad #7 (IBC)',
      zone: 'Ad',
    ),
    CharacterbookSlotSpec(
      pageNumber: 24,
      kind: CharacterbookSlotKind.ad,
      label: 'Ad Slot #8 (Back Cover)',
      shortLabel: 'Ad #8 (Back)',
      zone: 'Back Cover',
    ),
  ];

  /// Compiles a [CharacterbookDraft] into exactly 24 render-ready [FanzinePage] plates.
  static List<FanzinePage> build24Pages(CharacterbookDraft draft) {
    final pages = <FanzinePage>[];
    for (final slot in flatplan) {
      final rendered = _renderPage(slot, draft);
      final pNum = slot.pageNumber;
      final pad = pNum.toString().padLeft(2, '0');
      pages.add(
        FanzinePage(
          id: 'cb_${draft.entityId}_p$pad',
          pageNumber: pNum,
          imageId: 'cb_${draft.shortCode.toLowerCase()}_p$pad',
          imageUrl: rendered.svgDataUri,
          gridUrl: rendered.svgDataUri,
          listUrl: rendered.svgDataUri,
          status: 'ready',
          templateId: _templateIdFor(slot),
          spreadPosition: pNum == 1
              ? 'cover'
              : (pNum == 24
                  ? 'back'
                  : (pNum.isEven ? 'left' : 'right')),
          sidePreference: pNum.isEven ? 'left' : 'right',
          width: 500,
          height: 800,
          is5x8: true,
          text: rendered.markdown,
          textHtml: TextHtmlRenderer.renderToHtml(rendered.markdown),
        ),
      );
    }
    return pages;
  }

  static String _templateIdFor(CharacterbookSlotSpec slot) {
    return switch (slot.kind) {
      CharacterbookSlotKind.cover => 'characterbook_cover',
      CharacterbookSlotKind.indiciaToc => 'characterbook_indicia',
      CharacterbookSlotKind.centerfoldSheet => 'characterbook_sheet_centerfold',
      CharacterbookSlotKind.ad => 'characterbook_ad_slot',
      CharacterbookSlotKind.content => 'characterbook_content',
    };
  }

  static _RenderedPlate _renderPage(
    CharacterbookSlotSpec slot,
    CharacterbookDraft d,
  ) {
    return switch (slot.pageNumber) {
      1 => _buildCoverPage(d),
      2 => _buildIndiciaTocPage(d),
      3 => _buildAdPage(d, adIndex: 0, pageNumber: 3),
      4 => _buildWhoYouArePage(d),
      5 => _buildAdPage(d, adIndex: 1, pageNumber: 5),
      6 => _buildRulesPage(
          d,
          pageNumber: 6,
          kicker: 'MINI PLAYER\'S HANDBOOK · PART 1 OF 2',
          title: 'HOW TO PLAY',
          subtitle: 'FUZZY CORE LOOP · WEEKLY 3-HOUR TABLETOP + PHONE',
          rules: d.howToPlayRules,
          footerNote:
              'RULES ARE INTENTIONALLY FUZZY RIGHT NOW — EDIT IN COLUMN 3 AS MECHANICS LOCK.',
        ),
      7 => _buildRulesPage(
          d,
          pageNumber: 7,
          kicker: 'MINI PLAYER\'S HANDBOOK · PART 2 OF 2',
          title: 'CONFLICT & ACTIONS',
          subtitle: 'QUICK TABLE REFERENCE WHEN THINGS GO SIDEWAYS',
          rules: d.conflictRules,
          footerNote:
              'KEEP THIS SPREAD HANDY FOR NEW PLAYERS — EVERYTHING ELSE LIVES ON YOUR SHEET.',
        ),
      8 => _buildAbilitiesPage(d),
      9 => _buildAdPage(d, adIndex: 2, pageNumber: 9),
      10 => _buildGearPage(d),
      11 => _buildAdPage(d, adIndex: 3, pageNumber: 11),
      12 => _buildCenterfoldLeftPage(d),
      13 => _buildCenterfoldRightPage(d),
      14 => _buildContactsPage(d),
      15 => _buildLocalWorldPage(d),
      16 => _buildTableCrewPage(d),
      17 => _buildAdPage(d, adIndex: 4, pageNumber: 17),
      18 => _buildAdvancementPage(d),
      19 => _buildDowntimeRollupPage(d),
      20 => _buildSessionLogPage(d),
      21 => _buildAdPage(d, adIndex: 5, pageNumber: 21),
      22 => _buildFieldNotesPage(d),
      23 => _buildAdPage(d, adIndex: 6, pageNumber: 23),
      24 => _buildAdPage(d, adIndex: 7, pageNumber: 24, isBackCover: true),
      _ => _buildFieldNotesPage(d),
    };
  }

  // ===========================================================================
  // PAGE 1: FRONT COVER
  // ===========================================================================
  static _RenderedPlate _buildCoverPage(CharacterbookDraft d) {
    final ed = d.editionNumber.toString().padLeft(2, '0');
    final heroUri = Kenney2dTileDataUris.forAsset(d.kenneyCharacterId);
    final nameUpper = _clip(d.characterName.toUpperCase(), 20);
    final archUpper = _clip(d.archetype.toUpperCase(), 32);

    final svg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 500 800" width="500" height="800">
  <rect width="500" height="800" fill="#faf8f2"/>
  <rect x="14" y="14" width="472" height="772" fill="none" stroke="#111827" stroke-width="6"/>
  <rect x="24" y="24" width="452" height="752" fill="none" stroke="#111827" stroke-width="1.5"/>

  <!-- Masthead strip -->
  <rect x="24" y="24" width="452" height="58" fill="#111827"/>
  <text x="40" y="50" font-family="monospace" font-size="12" font-weight="bold" fill="#faf8f2">BQOPD TABLETOP FANZINE SERIES</text>
  <text x="40" y="70" font-family="monospace" font-size="11" fill="#ec4899">EDITION $ed · ${ _esc(d.campaignWeek) } · 24 PAGES</text>
  <rect x="372" y="34" width="90" height="38" fill="#faf8f2"/>
  <text x="417" y="52" text-anchor="middle" font-family="monospace" font-size="10" font-weight="bold" fill="#111827">LIVE BOOK</text>
  <text x="417" y="66" text-anchor="middle" font-family="monospace" font-size="10" font-weight="bold" fill="#ec4899">${_esc(d.shortCode)}</text>

  <!-- Title Block -->
  <text x="250" y="130" text-anchor="middle" font-family="Georgia, serif" font-size="22" font-style="italic" fill="#374151">The</text>
  <text x="250" y="182" text-anchor="middle" font-family="Arial, sans-serif" font-size="38" font-weight="900" fill="#111827">${_esc(nameUpper)}</text>
  <text x="250" y="220" text-anchor="middle" font-family="Arial, sans-serif" font-size="26" font-weight="900" letter-spacing="3" fill="#111827">CHARACTERBOOK</text>
  <line x1="60" y1="238" x2="440" y2="238" stroke="#111827" stroke-width="3"/>
  <text x="250" y="262" text-anchor="middle" font-family="monospace" font-size="13" font-weight="bold" fill="#4b5563">${_esc(archUpper)} · ${_esc(_clip(d.homeDistrict.toUpperCase(), 24))}</text>

  <!-- Central Portrait Frame -->
  <rect x="85" y="286" width="330" height="290" fill="#ffffff" stroke="#111827" stroke-width="4"/>
  <rect x="95" y="296" width="310" height="240" fill="#f3f4f6" stroke="#9ca3af" stroke-width="1" stroke-dasharray="4 4"/>
  <image x="160" y="326" width="180" height="180" href="$heroUri"/>
  <text x="250" y="560" text-anchor="middle" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">DRAW OVER ME · MAKE THIS BOOKLET YOURS</text>

  <!-- Bottom Cover Callouts + QR Stamp -->
  <rect x="40" y="604" width="286" height="148" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="54" y="630" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">INSIDE THIS 24-PAGE ISSUE:</text>
  <text x="54" y="654" font-family="monospace" font-size="11" fill="#374151">• pp. 6–7   Mini Player&apos;s Handbook</text>
  <text x="54" y="676" font-family="monospace" font-size="11" fill="#374151">• pp. 8–10  Your Moves &amp; Gear</text>
  <text x="54" y="698" font-family="monospace" font-size="11" font-weight="bold" fill="#ec4899">• pp. 12–13 CENTERFOLD CHAR SHEET</text>
  <text x="54" y="720" font-family="monospace" font-size="11" fill="#374151">• pp. 14–16 Contacts, Rumors &amp; Crew</text>
  <text x="54" y="740" font-family="monospace" font-size="11" fill="#374151">• pp. 18–22 Upgrades, Log &amp; Notes</text>

  ${_qrStampSvg(x: 344, y: 604, w: 116, h: 148, code: d.shortCode, caption: 'SCAN COVER')}
</svg>''';

    final md =
        '# ${d.bookTitle}\n'
        '## Edition $ed · ${d.archetype} · ${d.campaignWeek}\n\n'
        'Shortcode: `${d.shortCode}` · District: ${d.homeDistrict}\n\n'
        'Centerfold Writable Character Sheet on **Pages 12–13**.';

    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 2: INDICIA, CREDITS & TABLE OF CONTENTS
  // ===========================================================================
  static _RenderedPlate _buildIndiciaTocPage(CharacterbookDraft d) {
    final ed = d.editionNumber.toString().padLeft(2, '0');
    final tocRows = StringBuffer();
    final entries = <(String, String)>[
      ('01', 'Front Cover — ${d.bookTitle}'),
      ('02', 'Indicia, Credits & Table of Contents'),
      ('04', 'Who You Are (Dossier & Table QR)'),
      ('06–07', 'How to Play & Conflict Cheat Sheet (2p)'),
      ('08', 'Your Unique Abilities & Archetype Moves'),
      ('10', 'Gear, Loadout & Carrying Capacity'),
      ('12–13', 'CENTERFOLD: 2-Page Writable Character Sheet'),
      ('14–15', 'Your Contacts & Your Slice of the World (2p)'),
      ('16', 'The Crew / Your Table (4–6 Players)'),
      ('18–19', 'Advancement, Downtime & Roll-Up Checklist (2p)'),
      ('20', 'Session Log (Weekly Pencil Journal)'),
      ('22', 'Field Notes, Sketches & Loot Overflow'),
      ('Ads', '8 Printed Ad Pages (pp. 3, 5, 9, 11, 17, 21, 23, 24)'),
    ];

    int y = 166;
    for (final (pg, title) in entries) {
      final isCenter = pg == '12–13';
      tocRows.writeln(
        '<text x="42" y="$y" font-family="monospace" font-size="11.5" font-weight="bold" fill="${isCenter ? "#ec4899" : "#111827"}">${_esc(pg)}</text>',
      );
      tocRows.writeln(
        '<text x="98" y="$y" font-family="Arial, sans-serif" font-size="11.5" font-weight="${isCenter ? "bold" : "normal"}" fill="#111827">${_esc(_clip(title, 48))}</text>',
      );
      tocRows.writeln(
        '<line x1="42" y1="${y + 8}" x2="458" y2="${y + 8}" stroke="#e5e7eb" stroke-width="1"/>',
      );
      y += 28;
    }

    final body = '''
  <text x="42" y="102" font-family="Arial, sans-serif" font-size="24" font-weight="900" fill="#111827">TABLE OF CONTENTS</text>
  <text x="42" y="124" font-family="monospace" font-size="11" fill="#4b5563">14 PLAYABLE PAGES · 8 ADS · 1 COVER · 1 INDICIA = 24 PAGES</text>
  <line x1="42" y1="138" x2="458" y2="138" stroke="#111827" stroke-width="2.5"/>

  $tocRows

  <!-- Edition / Roll-Up & Reprint Notice -->
  <rect x="40" y="544" width="420" height="106" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="54" y="568" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">PRINT &amp; ROLL-UP STATUS</text>
  <text x="54" y="590" font-family="monospace" font-size="10.5" fill="#374151">EDITION: $ed  |  WEEK: ${_esc(d.campaignWeek)}  |  CODE: ${_esc(d.shortCode)}</text>
  <text x="54" y="612" font-family="Arial, sans-serif" font-size="11" fill="#374151">Write directly on these pages in pencil! Want a clean copy?</text>
  <text x="54" y="632" font-family="Arial, sans-serif" font-size="11" fill="#374151">Use Share in the app to print the full booklet or any 2p spread.</text>

  <!-- Indicia & Credits Box -->
  <rect x="40" y="664" width="420" height="76" fill="#f3f4f6" stroke="#9ca3af" stroke-width="1.5"/>
  <text x="54" y="686" font-family="monospace" font-size="10" font-weight="bold" fill="#111827">INDICIA &amp; CREDITS</text>
  <text x="54" y="704" font-family="monospace" font-size="9.5" fill="#4b5563">${_esc(_clip(d.bookTitle.toUpperCase(), 54))} — PUBLISHED BY BQOPD.</text>
  <text x="54" y="720" font-family="monospace" font-size="9.5" fill="#4b5563">COMPILED FOR PLAYER USE AT THE TABLE. PAPER + SMARTPHONE HYBRID.</text>
  <text x="54" y="734" font-family="monospace" font-size="9.5" fill="#4b5563">2D/3D SPRITES: KENNEY.NL (CC0). FUTURE ROLL-UPS SUPERSEDE PRIOR ED.</text>
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 2,
      runningHead: 'INDICIA · CREDITS · CONTENTS',
      bodySvg: body,
    );
    final md =
        '# Indicia, Credits & Table of Contents\n\n'
        'Edition $ed (${d.campaignWeek}) · Shortcode `${d.shortCode}`\n\n'
        'Includes 14 playable Characterbook pages, 8 printed ad pages, Cover, and Indicia.';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 4: WHO YOU ARE (DOSSIER + TABLE CHECK-IN QR)
  // ===========================================================================
  static _RenderedPlate _buildWhoYouArePage(CharacterbookDraft d) {
    final heroUri = Kenney2dTileDataUris.forAsset(d.kenneyCharacterId);
    final bioLines = _wrapText(d.bio, 46, maxLines: 5);
    final hookLines = _wrapText(d.personalHook, 44, maxLines: 3);
    final scarLines = _wrapText(d.scarsOrHistory, 44, maxLines: 3);

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 01 OF 14 · PLAYER PERSPECTIVE</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="28" font-weight="900" fill="#111827">WHO YOU ARE</text>
  <line x1="42" y1="142" x2="458" y2="142" stroke="#111827" stroke-width="3"/>

  <!-- Portrait + Quick ID -->
  <rect x="42" y="160" width="122" height="132" fill="#ffffff" stroke="#111827" stroke-width="2.5"/>
  <image x="55" y="170" width="96" height="96" href="$heroUri"/>
  <text x="103" y="282" text-anchor="middle" font-family="monospace" font-size="9.5" font-weight="bold" fill="#111827">${_esc(_clip(d.characterName.toUpperCase(), 14))}</text>

  <rect x="178" y="160" width="280" height="132" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="192" y="186" font-family="monospace" font-size="10" font-weight="bold" fill="#6b7280">ARCHETYPE / ROLE</text>
  <text x="192" y="206" font-family="Arial, sans-serif" font-size="15" font-weight="bold" fill="#111827">${_esc(_clip(d.archetype, 26))}</text>
  <text x="192" y="232" font-family="monospace" font-size="10" font-weight="bold" fill="#6b7280">HOME TURF &amp; FACTION</text>
  <text x="192" y="252" font-family="Arial, sans-serif" font-size="13" fill="#111827">${_esc(_clip(d.homeDistrict, 30))}</text>
  <text x="192" y="274" font-family="monospace" font-size="11" fill="#374151">FACTION: ${_esc(_clip(d.faction.toUpperCase(), 24))}</text>

  <!-- Diegetic Bio -->
  <text x="42" y="324" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">YOUR STORY SO FAR</text>
  <rect x="42" y="334" width="416" height="114" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  ${_renderLines(bioLines, x: 54, startY: 358, lineHeight: 20, fontSize: 12.5)}

  <!-- Personal Hook / Motivation -->
  <text x="42" y="476" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">PERSONAL HOOK / WHAT DRIVES YOU</text>
  <rect x="42" y="486" width="416" height="78" fill="#fffbeb" stroke="#111827" stroke-width="1.5"/>
  ${_renderLines(hookLines, x: 54, startY: 510, lineHeight: 20, fontSize: 12)}

  <!-- Scars + Table Check-In QR -->
  <rect x="42" y="582" width="286" height="156" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="54" y="606" font-family="monospace" font-size="10.5" font-weight="bold" fill="#111827">SCARS, DEBTS &amp; WRITE-IN TRAITS</text>
  ${_renderLines(scarLines, x: 54, startY: 628, lineHeight: 18, fontSize: 11)}
  <line x1="54" y1="696" x2="314" y2="696" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
  <line x1="54" y1="720" x2="314" y2="720" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>

  ${_qrStampSvg(x: 342, y: 582, w: 116, h: 156, code: d.shortCode, caption: 'TABLE CHECK-IN')}
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 4,
      runningHead: 'WHO YOU ARE',
      bodySvg: body,
    );
    final md =
        '# Who You Are — ${d.characterName}\n'
        '## ${d.archetype} · ${d.homeDistrict}\n\n'
        '${d.bio}\n\n'
        '**Personal Hook:** ${d.personalHook}\n\n'
        '**Scars & History:** ${d.scarsOrHistory}';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGES 6–7: 2-PAGE MINI-PHB RULES SPREAD
  // ===========================================================================
  static _RenderedPlate _buildRulesPage(
    CharacterbookDraft d, {
    required int pageNumber,
    required String kicker,
    required String title,
    required String subtitle,
    required List<String> rules,
    required String footerNote,
  }) {
    final blocks = StringBuffer();
    int y = 160;
    for (int i = 0; i < rules.length && i < 5; i++) {
      final wrapped = _wrapText(rules[i], 48, maxLines: 4);
      final boxH = 22 + (wrapped.length * 19);
      blocks.writeln(
        '<rect x="42" y="$y" width="416" height="$boxH" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>',
      );
      blocks.writeln(
        _renderLines(wrapped, x: 54, startY: y + 22, lineHeight: 19, fontSize: 11.5),
      );
      y += boxH + 14;
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">${_esc(kicker)}</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="26" font-weight="900" fill="#111827">${_esc(title)}</text>
  <text x="42" y="146" font-family="monospace" font-size="10" fill="#4b5563">${_esc(subtitle)}</text>
  <line x1="42" y1="152" x2="458" y2="152" stroke="#111827" stroke-width="2.5"/>

  $blocks

  <rect x="42" y="676" width="416" height="62" fill="#111827"/>
  ${_renderLines(_wrapText(footerNote, 52, maxLines: 2), x: 56, startY: 702, lineHeight: 18, fontSize: 10.5, fill: '#faf8f2', mono: true)}
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: pageNumber,
      runningHead: title,
      bodySvg: body,
    );
    final md =
        '# $title\n\n${rules.map((r) => '* $r').join('\n')}\n\n*$footerNote*';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 8: YOUR UNIQUE ABILITIES & ARCHETYPE MOVES
  // ===========================================================================
  static _RenderedPlate _buildAbilitiesPage(CharacterbookDraft d) {
    final cards = StringBuffer();
    int y = 160;
    for (int i = 0; i < d.abilities.length && i < 4; i++) {
      final ab = d.abilities[i];
      final boxes = List.generate(ab.uses.clamp(1, 5), (idx) {
        final bx = 434 - (idx * 20);
        return '<rect x="$bx" y="${y + 10}" width="14" height="14" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>';
      }).join();
      final descLines = _wrapText(ab.summary, 48, maxLines: 3);
      cards.writeln('''
  <rect x="42" y="$y" width="416" height="110" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <rect x="42" y="$y" width="416" height="34" fill="#f3f4f6" stroke="#111827" stroke-width="1.5"/>
  <text x="54" y="${y + 22}" font-family="Arial, sans-serif" font-size="14" font-weight="900" fill="#111827">${_esc(_clip(ab.name, 26))}</text>
  <rect x="278" y="${y + 8}" width="70" height="18" rx="3" fill="#111827"/>
  <text x="313" y="${y + 20}" text-anchor="middle" font-family="monospace" font-size="9" font-weight="bold" fill="#faf8f2">${_esc(_clip(ab.tag, 9))}</text>
  $boxes
  ${_renderLines(descLines, x: 54, startY: y + 54, lineHeight: 18, fontSize: 11.5)}
''');
      y += 124;
    }

    // Blank write-in slot for newly unlocked move before Roll-Up
    cards.writeln('''
  <rect x="42" y="$y" width="416" height="74" fill="#faf8f2" stroke="#6b7280" stroke-width="1.5" stroke-dasharray="5 4"/>
  <text x="54" y="${y + 22}" font-family="monospace" font-size="10.5" font-weight="bold" fill="#4b5563">+ UNLOCKED MOVE / WRITE-IN SLOT (ROLLED UP NEXT EDITION)</text>
  <line x1="54" y1="${y + 44}" x2="444" y2="${y + 44}" stroke="#9ca3af" stroke-width="1"/>
  <line x1="54" y1="${y + 62}" x2="444" y2="${y + 62}" stroke="#9ca3af" stroke-width="1"/>
''');

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 04 OF 14 · PERSONALIZED KIT</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="25" font-weight="900" fill="#111827">YOUR UNIQUE ABILITIES</text>
  <text x="42" y="146" font-family="monospace" font-size="10" fill="#4b5563">ONLY ${_esc(d.characterName.toUpperCase())}&apos;S MOVES — NO 250-PAGE PHB REQUIRED</text>
  $cards
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 8,
      runningHead: 'YOUR UNIQUE ABILITIES',
      bodySvg: body,
    );
    final md =
        '# Your Unique Abilities (${d.characterName})\n\n'
        '${d.abilities.map((a) => '* **${a.name}** `[${a.tag}]`: ${a.summary}').join('\n')}';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 10: GEAR, LOADOUT & CARRYING CAPACITY
  // ===========================================================================
  static _RenderedPlate _buildGearPage(CharacterbookDraft d) {
    final rows = StringBuffer();
    int y = 168;
    for (int i = 0; i < d.gear.length && i < 6; i++) {
      final item = d.gear[i];
      final uri = Kenney2dTileDataUris.forAsset(item.kenneyAssetId);
      final def = KenneyAssetCatalog.getOrFallback(item.kenneyAssetId);
      rows.writeln('''
  <rect x="42" y="$y" width="416" height="62" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <rect x="50" y="${y + 7}" width="48" height="48" fill="#f3f4f6" stroke="#111827" stroke-width="1"/>
  <image x="54" y="${y + 11}" width="40" height="40" href="$uri"/>
  <text x="110" y="${y + 26}" font-family="Arial, sans-serif" font-size="14" font-weight="bold" fill="#111827">${_esc(_clip(item.name, 26))}</text>
  <text x="110" y="${y + 46}" font-family="monospace" font-size="10" fill="#4b5563">QTY: ${item.quantity} · ${_esc(def.category.name.toUpperCase())} · CHARGES / AMMO:</text>
  <rect x="372" y="${y + 34}" width="14" height="14" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <rect x="392" y="${y + 34}" width="14" height="14" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <rect x="412" y="${y + 34}" width="14" height="14" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <rect x="432" y="${y + 34}" width="14" height="14" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
''');
      y += 70;
    }

    // Pencil write-in loot rows for remaining space
    while (y <= 670) {
      rows.writeln('''
  <rect x="42" y="$y" width="416" height="44" fill="#faf8f2" stroke="#9ca3af" stroke-width="1" stroke-dasharray="4 3"/>
  <text x="54" y="${y + 26}" font-family="monospace" font-size="10" fill="#9ca3af">FOUND LOOT / WRITE-IN ITEM:</text>
  <rect x="412" y="${y + 15}" width="14" height="14" fill="#ffffff" stroke="#9ca3af" stroke-width="1"/>
  <rect x="432" y="${y + 15}" width="14" height="14" fill="#ffffff" stroke="#9ca3af" stroke-width="1"/>
''');
      y += 52;
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 05 OF 14 · STARTING LOADOUT + LOOT</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="25" font-weight="900" fill="#111827">GEAR &amp; LOADOUT</text>
  <text x="42" y="148" font-family="monospace" font-size="11" font-weight="bold" fill="#374151">CREDITS ON HAND: ${d.credits}c  |  CHECK BOXES AS AMMO/USES ARE SPENT</text>
  $rows
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 10,
      runningHead: 'GEAR & LOADOUT',
      bodySvg: body,
    );
    final md =
        '# Gear & Loadout (${d.credits}c)\n\n'
        '${d.gear.map((g) => '* **${g.name}** x${g.quantity}').join('\n')}';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 12 (CENTERFOLD LEFT): 2-PAGE WRITABLE CHARACTER SHEET — STATS & VITALS
  // ===========================================================================
  static _RenderedPlate _buildCenterfoldLeftPage(CharacterbookDraft d) {
    final hpBubbles = StringBuffer();
    final totalBubbles = d.maxHp.clamp(12, 36);
    for (int i = 0; i < totalBubbles; i++) {
      final col = i % 12;
      final row = i ~/ 12;
      final cx = 62 + (col * 33);
      final cy = 368 + (row * 28);
      final filled = i < d.currentHp;
      hpBubbles.writeln(
        '<circle cx="$cx" cy="$cy" r="9" fill="${filled ? "#e5e7eb" : "#ffffff"}" stroke="#111827" stroke-width="2"/>',
      );
    }

    final stressBoxes = List.generate(8, (i) {
      final bx = 54 + (i * 48);
      return '<rect x="$bx" y="492" width="32" height="28" fill="#ffffff" stroke="#111827" stroke-width="2"/>';
    }).join();

    final body = '''
  <!-- Centerfold Spread Banner (Left Half — bleeds to right gutter x=492) -->
  <rect x="28" y="64" width="464" height="58" fill="#111827"/>
  <text x="44" y="92" font-family="Arial, sans-serif" font-size="22" font-weight="900" fill="#faf8f2">${_esc(_clip(d.characterName.toUpperCase(), 20))}</text>
  <text x="44" y="112" font-family="monospace" font-size="10.5" fill="#ec4899">CENTERFOLD CHARACTER SHEET (L) · ${_esc(_clip(d.archetype.toUpperCase(), 26))}</text>

  <!-- Core Stat Shields (3 canonical + 1 AC + 2 fuzzy customizable write-in stats) -->
  <text x="36" y="148" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">CORE STATS (PENCIL MODIFIERS BELOW)</text>
  ${_statShield(x: 36, y: 158, label: 'STR', value: '${d.str}')}
  ${_statShield(x: 112, y: 158, label: 'DEX', value: '${d.dex}')}
  ${_statShield(x: 188, y: 158, label: 'CON', value: '${d.con}')}
  ${_statShield(x: 264, y: 158, label: 'DEF / AC', value: '${d.armorClass}')}
  ${_statShield(x: 340, y: 158, label: 'MIND*', value: '—', dashed: true)}
  ${_statShield(x: 416, y: 158, label: 'COOL*', value: '—', dashed: true)}
  <text x="36" y="294" font-family="monospace" font-size="9" fill="#6b7280">*FUZZY SLOTS — FINAL STAT LIST WILL LOCK WITH CORE GAME RULES</text>

  <!-- HP Bubble Track -->
  <rect x="36" y="312" width="436" height="140" fill="#ffffff" stroke="#111827" stroke-width="2.5"/>
  <text x="50" y="336" font-family="monospace" font-size="11.5" font-weight="bold" fill="#111827">HEALTH / VITALS TRACK (${d.currentHp} / ${d.maxHp} MAX) — CROSS OFF IN PENCIL</text>
  $hpBubbles

  <!-- Stress / Luck / Momentum Track -->
  <rect x="36" y="464" width="436" height="72" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="50" y="484" font-family="monospace" font-size="10.5" font-weight="bold" fill="#111827">STRESS / LUCK / EDGE BOXES</text>
  $stressBoxes

  <!-- Currency & Quick Actions Footer -->
  <rect x="36" y="550" width="160" height="184" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="48" y="574" font-family="monospace" font-size="10.5" font-weight="bold" fill="#111827">CREDITS / CASH</text>
  <text x="116" y="612" text-anchor="middle" font-family="Arial, sans-serif" font-size="26" font-weight="900" fill="#111827">${d.credits}c</text>
  <line x1="48" y1="636" x2="184" y2="636" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
  <line x1="48" y1="666" x2="184" y2="666" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
  <line x1="48" y1="696" x2="184" y2="696" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
  <text x="48" y="722" font-family="monospace" font-size="9" fill="#6b7280">WRITE UPDATED TOTAL</text>

  <rect x="208" y="550" width="264" height="184" fill="#f3f4f6" stroke="#111827" stroke-width="2"/>
  <text x="220" y="574" font-family="monospace" font-size="10.5" font-weight="bold" fill="#111827">UNIVERSAL TABLE MOVES</text>
  <text x="220" y="600" font-family="Arial, sans-serif" font-size="11.5" fill="#111827">• Act Under Pressure (DEX / COOL)</text>
  <text x="220" y="624" font-family="Arial, sans-serif" font-size="11.5" fill="#111827">• Fight / Force It (STR / Weapon)</text>
  <text x="220" y="648" font-family="Arial, sans-serif" font-size="11.5" fill="#111827">• Read a Person / Room (MIND)</text>
  <text x="220" y="672" font-family="Arial, sans-serif" font-size="11.5" fill="#111827">• Help an Ally (+Bonus to Roll)</text>
  <text x="220" y="696" font-family="Arial, sans-serif" font-size="11.5" fill="#111827">• Scan a Page / Prop (Phone App)</text>
  <text x="220" y="722" font-family="monospace" font-size="9.5" fill="#ec4899">LIES FLAT AT CENTERFOLD (PP. 12–13)</text>
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 12,
      runningHead: 'CENTERFOLD CHARACTER SHEET · LEFT',
      bodySvg: body,
      centerfoldSpineRight: true,
    );
    final md =
        '# Centerfold Character Sheet (Left — Stats & Vitals)\n\n'
        '* **STR:** ${d.str} | **DEX:** ${d.dex} | **CON:** ${d.con} | **AC:** ${d.armorClass}\n'
        '* **HP:** ${d.currentHp}/${d.maxHp} | **Credits:** ${d.credits}c';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 13 (CENTERFOLD RIGHT): 2-PAGE WRITABLE CHARACTER SHEET — KIT & STATUS
  // ===========================================================================
  static _RenderedPlate _buildCenterfoldRightPage(CharacterbookDraft d) {
    final ed = d.editionNumber.toString().padLeft(2, '0');
    final abRows = StringBuffer();
    int ay = 166;
    for (int i = 0; i < d.abilities.length && i < 4; i++) {
      final ab = d.abilities[i];
      abRows.writeln('''
  <rect x="28" y="$ay" width="436" height="44" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <text x="40" y="${ay + 20}" font-family="Arial, sans-serif" font-size="12.5" font-weight="bold" fill="#111827">${_esc(_clip(ab.name, 26))}</text>
  <text x="40" y="${ay + 36}" font-family="monospace" font-size="9.5" fill="#4b5563">[${_esc(ab.tag)}] · FULL TEXT ON P. 8</text>
  <rect x="406" y="${ay + 14}" width="15" height="15" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <rect x="428" y="${ay + 14}" width="15" height="15" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
''');
      ay += 50;
    }

    final gearRows = StringBuffer();
    int gy = 398;
    for (int i = 0; i < 4; i++) {
      final label = i < d.gear.length
          ? '${d.gear[i].name} (x${d.gear[i].quantity})'
          : '— write equipped item —';
      final isPlaceholder = i >= d.gear.length;
      gearRows.writeln('''
  <rect x="28" y="$gy" width="436" height="36" fill="${isPlaceholder ? "#faf8f2" : "#ffffff"}" stroke="#111827" stroke-width="${isPlaceholder ? "1" : "1.5"}" ${isPlaceholder ? 'stroke-dasharray="4 3"' : ''}/>
  <text x="40" y="${gy + 22}" font-family="Arial, sans-serif" font-size="12" fill="${isPlaceholder ? "#9ca3af" : "#111827"}">${_esc(_clip(label, 38))}</text>
  <rect x="406" y="${gy + 10}" width="14" height="14" fill="#ffffff" stroke="#111827" stroke-width="1.2"/>
  <rect x="428" y="${gy + 10}" width="14" height="14" fill="#ffffff" stroke="#111827" stroke-width="1.2"/>
''');
      gy += 42;
    }

    final body = '''
  <!-- Centerfold Spread Banner (Right Half — connects seamlessly from left gutter x=8) -->
  <rect x="8" y="64" width="464" height="58" fill="#111827"/>
  <text x="456" y="92" text-anchor="end" font-family="monospace" font-size="14" font-weight="bold" fill="#faf8f2">EDITION $ed · ${_esc(d.campaignWeek)}</text>
  <text x="456" y="112" text-anchor="end" font-family="monospace" font-size="10.5" fill="#00FF41">PRINT THIS 2P SPREAD ANYTIME FOR A FRESH SHEET</text>

  <text x="28" y="152" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">ACTIVE ABILITIES &amp; USES (CHECK OFF IN SESSION)</text>
  $abRows

  <text x="28" y="384" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">EQUIPPED LOADOUT QUICK-SLOTS (FULL GEAR ON P. 10)</text>
  $gearRows

  <!-- Conditions / Scars + QR Anchor -->
  <rect x="28" y="578" width="302" height="156" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="40" y="602" font-family="monospace" font-size="10.5" font-weight="bold" fill="#111827">CONDITIONS, BUFFS &amp; SESSION SCRATCH</text>
  <line x1="40" y1="630" x2="318" y2="630" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
  <line x1="40" y1="658" x2="318" y2="658" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
  <line x1="40" y1="686" x2="318" y2="686" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
  <line x1="40" y1="714" x2="318" y2="714" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>

  ${_qrStampSvg(x: 344, y: 578, w: 120, h: 156, code: d.shortCode, caption: 'SHEET ANCHOR')}
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 13,
      runningHead: 'CENTERFOLD CHARACTER SHEET · RIGHT',
      bodySvg: body,
      centerfoldSpineLeft: true,
    );
    final md =
        '# Centerfold Character Sheet (Right — Active Kit & Status)\n\n'
        'Equipped items, ability checkboxes, conditions scratchpad, and printable spread QR `${d.shortCode}`.';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 14: YOUR CONTACTS (PERSONAL ROLODEX)
  // ===========================================================================
  static _RenderedPlate _buildContactsPage(CharacterbookDraft d) {
    final cards = StringBuffer();
    int y = 164;
    for (int i = 0; i < d.contacts.length && i < 4; i++) {
      final c = d.contacts[i];
      final trustDots = List.generate(5, (idx) {
        final cx = 360 + (idx * 18);
        final filled = idx < c.trust;
        return '<circle cx="$cx" cy="${y + 22}" r="6" fill="${filled ? "#111827" : "#ffffff"}" stroke="#111827" stroke-width="1.5"/>';
      }).join();
      final noteLines = _wrapText(c.note, 48, maxLines: 2);
      cards.writeln('''
  <rect x="42" y="$y" width="416" height="106" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="54" y="${y + 26}" font-family="Arial, sans-serif" font-size="15" font-weight="900" fill="#111827">${_esc(_clip(c.name, 22))}</text>
  <text x="54" y="${y + 44}" font-family="monospace" font-size="10" font-weight="bold" fill="#ec4899">${_esc(_clip(c.role.toUpperCase(), 26))}</text>
  <text x="304" y="${y + 26}" font-family="monospace" font-size="9.5" fill="#4b5563">TRUST:</text>
  $trustDots
  ${_renderLines(noteLines, x: 54, startY: y + 68, lineHeight: 17, fontSize: 11)}
''');
      y += 120;
    }

    // Blank contact card for someone met during a session
    if (y <= 640) {
      cards.writeln('''
  <rect x="42" y="$y" width="416" height="92" fill="#faf8f2" stroke="#6b7280" stroke-width="1.5" stroke-dasharray="5 4"/>
  <text x="54" y="${y + 24}" font-family="monospace" font-size="10.5" font-weight="bold" fill="#4b5563">+ NEW CONTACT MET IN PLAY:</text>
  <line x1="54" y1="${y + 50}" x2="444" y2="${y + 50}" stroke="#9ca3af" stroke-width="1"/>
  <line x1="54" y1="${y + 74}" x2="444" y2="${y + 74}" stroke="#9ca3af" stroke-width="1"/>
''');
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 08 OF 14 · ASYMMETRIC PLAYER INFO</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="25" font-weight="900" fill="#111827">YOUR CONTACTS</text>
  <text x="42" y="146" font-family="monospace" font-size="10" fill="#4b5563">PEOPLE ONLY ${_esc(d.characterName.toUpperCase())} STARTS KNOWING — SHARE AT THE TABLE</text>
  $cards
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 14,
      runningHead: 'YOUR CONTACTS',
      bodySvg: body,
    );
    final md =
        '# Your Contacts (${d.characterName})\n\n'
        '${d.contacts.map((c) => '* **${c.name}** (${c.role}, Trust ${c.trust}/5): ${c.note}').join('\n')}';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 15: YOUR SLICE OF THE WORLD (LOCAL MAP & RUMORS)
  // ===========================================================================
  static _RenderedPlate _buildLocalWorldPage(CharacterbookDraft d) {
    final rumorEls = StringBuffer();
    int ry = 480;
    for (int i = 0; i < d.rumors.length && i < 3; i++) {
      final lines = _wrapText(d.rumors[i], 46, maxLines: 2);
      rumorEls.writeln('''
  <rect x="42" y="$ry" width="416" height="62" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <text x="54" y="${ry + 20}" font-family="monospace" font-size="10" font-weight="bold" fill="#ec4899">RUMOR #${i + 1}</text>
  ${_renderLines(lines, x: 54, startY: ry + 38, lineHeight: 16, fontSize: 11)}
''');
      ry += 72;
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 09 OF 14 · YOUR NEIGHBORHOOD</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="24" font-weight="900" fill="#111827">YOUR SLICE OF THE WORLD</text>
  <text x="42" y="146" font-family="monospace" font-size="10" fill="#4b5563">DISTRICT: ${_esc(_clip(d.homeDistrict.toUpperCase(), 38))}</text>

  <!-- Annotated Local Sketch Map Box -->
  <rect x="42" y="160" width="416" height="278" fill="#ffffff" stroke="#111827" stroke-width="2.5"/>
  <!-- Stylized street grid lines so players can draw landmarks right onto it -->
  <line x1="42" y1="230" x2="458" y2="230" stroke="#e5e7eb" stroke-width="10"/>
  <line x1="42" y1="340" x2="458" y2="340" stroke="#e5e7eb" stroke-width="8"/>
  <line x1="168" y1="160" x2="168" y2="438" stroke="#e5e7eb" stroke-width="10"/>
  <line x1="330" y1="160" x2="330" y2="438" stroke="#e5e7eb" stroke-width="8"/>
  <rect x="76" y="178" width="70" height="36" fill="#faf8f2" stroke="#111827" stroke-width="1.5"/>
  <text x="111" y="200" text-anchor="middle" font-family="monospace" font-size="9" font-weight="bold" fill="#111827">SAFEHOUSE</text>
  <rect x="196" y="252" width="108" height="62" fill="#fffbeb" stroke="#111827" stroke-width="2"/>
  <text x="250" y="278" text-anchor="middle" font-family="monospace" font-size="10" font-weight="bold" fill="#111827">HOME BLOCK</text>
  <text x="250" y="296" text-anchor="middle" font-family="monospace" font-size="8.5" fill="#4b5563">MARK NEW SPOTS</text>
  <rect x="352" y="356" width="84" height="58" fill="#faf8f2" stroke="#111827" stroke-width="1.5" stroke-dasharray="4 3"/>
  <text x="394" y="388" text-anchor="middle" font-family="monospace" font-size="9" fill="#6b7280">DEAD DROP?</text>
  <text x="250" y="428" text-anchor="middle" font-family="monospace" font-size="9" fill="#6b7280">SKETCH NEW LANDMARKS, HAZARDS &amp; ROUTES AS YOU EXPLORE</text>

  <text x="42" y="466" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">RUMORS &amp; LEADS ONLY YOU START WITH</text>
  $rumorEls
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 15,
      runningHead: 'YOUR SLICE OF THE WORLD',
      bodySvg: body,
    );
    final md =
        '# Your Slice of the World — ${d.homeDistrict}\n\n'
        '### Starting Rumors\n'
        '${d.rumors.map((r) => '* $r').join('\n')}';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 16: THE CREW / YOUR TABLE (4–6 PLAYERS) — FUTURE LIVE PLAYBOOKS SLOT
  // ===========================================================================
  static _RenderedPlate _buildTableCrewPage(CharacterbookDraft d) {
    final slots = StringBuffer();
    int y = 166;
    for (int i = 1; i <= 5; i++) {
      slots.writeln('''
  <rect x="42" y="$y" width="416" height="92" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <text x="54" y="${y + 22}" font-family="monospace" font-size="10.5" font-weight="bold" fill="#111827">PLAYER #$i  ·  CHARACTER NAME &amp; ARCHETYPE:</text>
  <line x1="54" y1="${y + 44}" x2="444" y2="${y + 44}" stroke="#9ca3af" stroke-width="1"/>
  <text x="54" y="${y + 64}" font-family="monospace" font-size="9.5" fill="#6b7280">SHARED HOOK / DEBT / WHAT WE OWE EACH OTHER:</text>
  <line x1="54" y1="${y + 82}" x2="444" y2="${y + 82}" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
''');
      y += 104;
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 10 OF 14 · 4–6 PLAYER TABLE</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="25" font-weight="900" fill="#111827">THE CREW / YOUR TABLE</text>
  <text x="42" y="146" font-family="monospace" font-size="10" fill="#4b5563">FILL IN SESSION ZERO WITH THE OTHER PLAYERS AT YOUR TABLE</text>
  $slots
  <rect x="42" y="692" width="416" height="46" fill="#f3f4f6" stroke="#9ca3af" stroke-width="1" stroke-dasharray="4 3"/>
  <text x="250" y="719" text-anchor="middle" font-family="monospace" font-size="9.5" fill="#4b5563">ROADMAP NOTE: FUTURE EDITIONS CAN SWAP/SHARE THIS SLOT WITH &quot;LIVE PLAYBOOKS INDEX&quot;</text>
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 16,
      runningHead: 'THE CREW / YOUR TABLE',
      bodySvg: body,
    );
    const md =
        '# The Crew / Your Table\n\n'
        'Write-in boxes for the other 3–5 players at your weekly table.\n\n'
        '*(Saved for later: future Roll-Up editions can integrate the "What\'s Still Live" Playbooks Index here.)*';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 18: ADVANCEMENT & NEXT UPGRADES
  // ===========================================================================
  static _RenderedPlate _buildAdvancementPage(CharacterbookDraft d) {
    final xpBubbles = List.generate(10, (i) {
      final cx = 64 + (i * 40);
      return '<circle cx="$cx" cy="212" r="12" fill="#ffffff" stroke="#111827" stroke-width="2"/>'
          '<text x="$cx" y="216" text-anchor="middle" font-family="monospace" font-size="10" fill="#6b7280">${i + 1}</text>';
    }).join();

    final upgEls = StringBuffer();
    int y = 286;
    for (int i = 0; i < d.nextUpgrades.length && i < 5; i++) {
      final lines = _wrapText(d.nextUpgrades[i], 46, maxLines: 2);
      upgEls.writeln('''
  <rect x="42" y="$y" width="416" height="66" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  ${_renderLines(lines, x: 54, startY: y + 26, lineHeight: 19, fontSize: 11.5)}
''');
      y += 78;
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 11 OF 14 · CAMPAIGN GROWTH</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="24" font-weight="900" fill="#111827">ADVANCEMENT &amp; UPGRADES</text>
  <line x1="42" y1="142" x2="458" y2="142" stroke="#111827" stroke-width="2.5"/>

  <rect x="42" y="158" width="416" height="90" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <text x="54" y="182" font-family="monospace" font-size="10.5" font-weight="bold" fill="#111827">XP / MILESTONE TRACK (MARK AFTER EACH 3-HOUR SESSION)</text>
  $xpBubbles

  <text x="42" y="274" font-family="monospace" font-size="11" font-weight="bold" fill="#111827">YOUR NEXT UNLOCKABLE UPGRADES (CHECK OFF AS EARNED)</text>
  $upgEls

  <rect x="42" y="676" width="416" height="62" fill="#faf8f2" stroke="#111827" stroke-width="1.5" stroke-dasharray="4 3"/>
  <text x="54" y="700" font-family="monospace" font-size="10" font-weight="bold" fill="#111827">CUSTOM GOAL / WISHLIST:</text>
  <line x1="54" y1="724" x2="444" y2="724" stroke="#9ca3af" stroke-width="1"/>
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 18,
      runningHead: 'ADVANCEMENT & UPGRADES',
      bodySvg: body,
    );
    final md =
        '# Advancement & Upgrades\n\n'
        '${d.nextUpgrades.map((u) => '* $u').join('\n')}';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 19: DOWNTIME & ROLL-UP CHECKLIST
  // ===========================================================================
  static _RenderedPlate _buildDowntimeRollupPage(CharacterbookDraft d) {
    final moves = [
      ('RECOVER', 'Clear stress, patch injuries, or reset depleted gear before next session.'),
      ('HUSTLE', 'Work a side gig or trade contraband for credits between weekly games.'),
      ('DIG FOR INFO', 'Ping a Contact (p. 14) or follow up on a Rumor (p. 15) for next week.'),
      ('CRAFT / UPGRADE', 'Modify an item on p. 10 or prep a custom schematic.'),
    ];

    final moveSvg = StringBuffer();
    int y = 166;
    for (final (title, desc) in moves) {
      moveSvg.writeln('''
  <rect x="42" y="$y" width="416" height="68" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <rect x="52" y="${y + 12}" width="16" height="16" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <text x="78" y="${y + 25}" font-family="Arial, sans-serif" font-size="13.5" font-weight="900" fill="#111827">$title</text>
  ${_renderLines(_wrapText(desc, 48, maxLines: 2), x: 78, startY: y + 44, lineHeight: 16, fontSize: 11)}
''');
      y += 78;
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 12 OF 14 · BETWEEN SESSIONS</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="24" font-weight="900" fill="#111827">DOWNTIME &amp; ROLL-UP</text>
  <text x="42" y="146" font-family="monospace" font-size="10" fill="#4b5563">PICK 1–2 ACTIONS BETWEEN WEEKLY SESSIONS</text>
  $moveSvg

  <!-- Roll-Up Checklist Box -->
  <rect x="42" y="494" width="416" height="244" fill="#111827"/>
  <text x="56" y="524" font-family="monospace" font-size="12" font-weight="bold" fill="#00FF41">READY FOR YOUR NEXT CHARACTERBOOK EDITION?</text>
  <text x="56" y="546" font-family="Arial, sans-serif" font-size="11.5" fill="#faf8f2">When your pages get messy or you level up, roll your changes</text>
  <text x="56" y="564" font-family="Arial, sans-serif" font-size="11.5" fill="#faf8f2">into Edition ${(d.editionNumber + 1).toString().padLeft(2, '0')} so a clean new booklet prints:</text>

  <text x="56" y="600" font-family="monospace" font-size="11" fill="#faf8f2">[ ] Log new HP / Stats / Upgrades from pp. 12 &amp; 18</text>
  <text x="56" y="626" font-family="monospace" font-size="11" fill="#faf8f2">[ ] Confirm surviving Gear &amp; Credits from p. 10</text>
  <text x="56" y="652" font-family="monospace" font-size="11" fill="#faf8f2">[ ] Update Contact Trust &amp; New Scars from pp. 4 &amp; 14</text>
  <text x="56" y="678" font-family="monospace" font-size="11" fill="#faf8f2">[ ] Note which other playbooks in your stack stay LIVE</text>
  <text x="56" y="716" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CURRENT EDITION: ${d.editionNumber.toString().padLeft(2, '0')} · CODE: ${_esc(d.shortCode)}</text>
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 19,
      runningHead: 'DOWNTIME & ROLL-UP',
      bodySvg: body,
    );
    const md =
        '# Downtime & Roll-Up Checklist\n\n'
        'Pick 1–2 downtime actions between weekly sessions (Recover, Hustle, Dig for Info, Craft/Upgrade) and use the Roll-Up Checklist when compiling your next Characterbook edition.';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 20: SESSION LOG (PENCIL JOURNAL)
  // ===========================================================================
  static _RenderedPlate _buildSessionLogPage(CharacterbookDraft d) {
    final entries = StringBuffer();
    int y = 160;
    for (int i = 1; i <= 6; i++) {
      entries.writeln('''
  <rect x="42" y="$y" width="416" height="88" fill="#ffffff" stroke="#111827" stroke-width="1.5"/>
  <text x="54" y="${y + 20}" font-family="monospace" font-size="10" font-weight="bold" fill="#111827">SESSION 0$i   |   DATE: __________   |   JOB / LOCATION:</text>
  <line x1="54" y1="${y + 42}" x2="444" y2="${y + 42}" stroke="#d1d5db" stroke-width="1"/>
  <line x1="54" y1="${y + 62}" x2="444" y2="${y + 62}" stroke="#d1d5db" stroke-width="1"/>
  <line x1="54" y1="${y + 80}" x2="444" y2="${y + 80}" stroke="#d1d5db" stroke-width="1"/>
''');
      y += 96;
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 13 OF 14 · CAMPAIGN JOURNAL</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="25" font-weight="900" fill="#111827">SESSION LOG</text>
  <text x="42" y="146" font-family="monospace" font-size="10" fill="#4b5563">WHAT HAPPENED, WHO YOU MET &amp; WHAT CHANGED</text>
  $entries
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 20,
      runningHead: 'SESSION LOG',
      bodySvg: body,
    );
    const md =
        '# Session Log\n\nStructured pencil journal for 6 weekly tabletop sessions.';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // PAGE 22: FIELD NOTES, SKETCHES & LOOT OVERFLOW (DOT GRID)
  // ===========================================================================
  static _RenderedPlate _buildFieldNotesPage(CharacterbookDraft d) {
    final dots = StringBuffer();
    for (int gx = 60; gx <= 440; gx += 20) {
      for (int gy = 180; gy <= 640; gy += 20) {
        dots.writeln('<circle cx="$gx" cy="$gy" r="1.2" fill="#9ca3af"/>');
      }
    }

    final body = '''
  <text x="42" y="96" font-family="monospace" font-size="10.5" font-weight="bold" fill="#ec4899">CONTENT PAGE 14 OF 14 · OPEN SCRATCHPAD</text>
  <text x="42" y="128" font-family="Arial, sans-serif" font-size="24" font-weight="900" fill="#111827">FIELD NOTES &amp; SKETCHES</text>
  <text x="42" y="146" font-family="monospace" font-size="10" fill="#4b5563">DOT GRID FOR MAPS, PUZZLES, CLUES &amp; LOOT OVERFLOW</text>

  <rect x="42" y="160" width="416" height="498" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  $dots

  <rect x="42" y="672" width="416" height="66" fill="#faf8f2" stroke="#111827" stroke-width="1.5"/>
  <text x="54" y="694" font-family="monospace" font-size="10" font-weight="bold" fill="#111827">DISCOVERED CODES / STICKERS / OTHER ZINES:</text>
  <line x1="54" y1="720" x2="444" y2="720" stroke="#9ca3af" stroke-width="1" stroke-dasharray="3 3"/>
''';

    final svg = _wrapZinePage(
      draft: d,
      pageNumber: 22,
      runningHead: 'FIELD NOTES & OVERFLOW',
      bodySvg: body,
    );
    const md =
        '# Field Notes, Sketches & Loot Overflow\n\nOpen dot-grid page for player drawings, clues, and overflow codes.';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // 8 AD PAGES (pp. 3, 5, 9, 11, 17, 21, 23, 24)
  // ===========================================================================
  static _RenderedPlate _buildAdPage(
    CharacterbookDraft d, {
    required int adIndex,
    required int pageNumber,
    bool isBackCover = false,
  }) {
    final title = adIndex < d.adSlotTitles.length
        ? d.adSlotTitles[adIndex]
        : 'AD #${adIndex + 1} · RESERVED PRINT AD SLOT';
    final wrappedTitle = _wrapText(title, 28, maxLines: 3);
    final bg = isBackCover ? '#111827' : '#f3f4f6';
    final fg = isBackCover ? '#faf8f2' : '#111827';
    final accent = isBackCover ? '#00FF41' : '#ec4899';

    final svg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 500 800" width="500" height="800">
  <rect width="500" height="800" fill="$bg"/>
  <rect x="18" y="18" width="464" height="764" fill="none" stroke="$fg" stroke-width="4"/>
  <rect x="30" y="30" width="440" height="740" fill="none" stroke="$fg" stroke-width="1.5" stroke-dasharray="6 5"/>

  <text x="250" y="74" text-anchor="middle" font-family="monospace" font-size="12" font-weight="bold" fill="$accent">${isBackCover ? "BACK COVER AD SLOT (8 OF 8)" : "PRINTED AD SLOT ${adIndex + 1} OF 8 · PAGE ${pageNumber.toString().padLeft(2, '0')}"}</text>

  <rect x="58" y="150" width="384" height="440" fill="${isBackCover ? "#1f2937" : "#ffffff"}" stroke="$fg" stroke-width="2.5"/>
  <line x1="58" y1="150" x2="442" y2="590" stroke="$fg" stroke-opacity="0.12" stroke-width="2"/>
  <line x1="442" y1="150" x2="58" y2="590" stroke="$fg" stroke-opacity="0.12" stroke-width="2"/>

  ${_renderLines(wrappedTitle, x: 250, startY: 330, lineHeight: 28, fontSize: 18, fill: fg, anchor: 'middle', bold: true)}

  <text x="250" y="454" text-anchor="middle" font-family="monospace" font-size="11" fill="$accent">FULL-PAGE FANZINE AD / IN-WORLD HOOK</text>
  <text x="250" y="482" text-anchor="middle" font-family="Arial, sans-serif" font-size="12" fill="${isBackCover ? "#d1d5db" : "#4b5563"}">Placed to avoid double-ad interior spreads</text>
  <text x="250" y="504" text-anchor="middle" font-family="Arial, sans-serif" font-size="12" fill="${isBackCover ? "#d1d5db" : "#4b5563"}">and frame 2-page playable spreads.</text>

  <text x="250" y="656" text-anchor="middle" font-family="monospace" font-size="11" fill="$fg">BQOPD 24-PAGE SADDLE-STITCH BUDGET: 8 AD PAGES</text>
  <text x="250" y="684" text-anchor="middle" font-family="monospace" font-size="10" fill="${isBackCover ? "#9ca3af" : "#6b7280"}">${_esc(d.bookTitle.toUpperCase())} · PAGE ${pageNumber.toString().padLeft(2, '0')}</text>
</svg>''';

    final md =
        '# $title\n\nReserved Ad Slot ${adIndex + 1} of 8 (Page $pageNumber).';
    return _RenderedPlate(_toDataUri(svg), md);
  }

  // ===========================================================================
  // SVG CHROME & TYPOGRAPHY HELPERS
  // ===========================================================================
  static String _wrapZinePage({
    required CharacterbookDraft draft,
    required int pageNumber,
    required String runningHead,
    required String bodySvg,
    bool centerfoldSpineRight = false,
    bool centerfoldSpineLeft = false,
  }) {
    final isLeft = pageNumber.isEven;
    final padNum = pageNumber.toString().padLeft(2, '0');
    final ed = draft.editionNumber.toString().padLeft(2, '0');
    final headerText = isLeft
        ? '${_clip(draft.bookTitle.toUpperCase(), 26)} · ED. $ed'
        : _clip(runningHead.toUpperCase(), 30);

    final spineMark = centerfoldSpineRight
        ? '<line x1="496" y1="20" x2="496" y2="780" stroke="#ec4899" stroke-width="3" stroke-dasharray="8 6"/>'
        : (centerfoldSpineLeft
            ? '<line x1="4" y1="20" x2="4" y2="780" stroke="#ec4899" stroke-width="3" stroke-dasharray="8 6"/>'
            : '');

    return '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 500 800" width="500" height="800">
  <rect width="500" height="800" fill="#faf8f2"/>
  <rect x="12" y="12" width="476" height="776" fill="none" stroke="#111827" stroke-width="3"/>
  $spineMark

  <!-- Running Header -->
  <text x="${isLeft ? 34 : 466}" y="42" text-anchor="${isLeft ? "start" : "end"}" font-family="monospace" font-size="10.5" font-weight="bold" fill="#4b5563">${_esc(headerText)}</text>
  <line x1="28" y1="52" x2="472" y2="52" stroke="#111827" stroke-width="1.2"/>

  $bodySvg

  <!-- Running Footer & Outer Folio Page Number -->
  <line x1="28" y1="752" x2="472" y2="752" stroke="#111827" stroke-width="1.2"/>
  <text x="${isLeft ? 34 : 466}" y="774" text-anchor="${isLeft ? "start" : "end"}" font-family="monospace" font-size="13" font-weight="900" fill="#111827">$padNum</text>
  <text x="${isLeft ? 466 : 34}" y="773" text-anchor="${isLeft ? "end" : "start"}" font-family="monospace" font-size="9.5" fill="#6b7280">BQOPD CHARACTERBOOK · ${isLeft ? "LEFT PAGE" : "RIGHT PAGE"}</text>
</svg>''';
  }

  static String _statShield({
    required int x,
    required int y,
    required String label,
    required String value,
    bool dashed = false,
  }) {
    return '''
  <rect x="$x" y="$y" width="68" height="114" rx="6" fill="${dashed ? "#faf8f2" : "#ffffff"}" stroke="#111827" stroke-width="${dashed ? "1.5" : "2.5"}" ${dashed ? 'stroke-dasharray="4 3"' : ''}/>
  <text x="${x + 34}" y="${y + 22}" text-anchor="middle" font-family="monospace" font-size="10" font-weight="bold" fill="#4b5563">${_esc(label)}</text>
  <text x="${x + 34}" y="${y + 66}" text-anchor="middle" font-family="Arial, sans-serif" font-size="26" font-weight="900" fill="${dashed ? "#9ca3af" : "#111827"}">${_esc(value)}</text>
  <rect x="${x + 12}" y="${y + 82}" width="44" height="22" rx="4" fill="#f3f4f6" stroke="#111827" stroke-width="1.2"/>
  <text x="${x + 34}" y="${y + 97}" text-anchor="middle" font-family="monospace" font-size="9.5" fill="#6b7280">MOD</text>
''';
  }

  static String _qrStampSvg({
    required int x,
    required int y,
    required int w,
    required int h,
    required String code,
    required String caption,
  }) {
    final qrX = x + ((w - 76) ~/ 2);
    final qrY = y + 18;
    // Crisp deterministic stylized QR finder pattern for print layout preview
    return '''
  <rect x="$x" y="$y" width="$w" height="$h" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <rect x="$qrX" y="$qrY" width="76" height="76" fill="#ffffff" stroke="#111827" stroke-width="2"/>
  <rect x="${qrX + 6}" y="${qrY + 6}" width="20" height="20" fill="#111827"/>
  <rect x="${qrX + 10}" y="${qrY + 10}" width="12" height="12" fill="#ffffff"/>
  <rect x="${qrX + 13}" y="${qrY + 13}" width="6" height="6" fill="#111827"/>
  <rect x="${qrX + 50}" y="${qrY + 6}" width="20" height="20" fill="#111827"/>
  <rect x="${qrX + 54}" y="${qrY + 10}" width="12" height="12" fill="#ffffff"/>
  <rect x="${qrX + 57}" y="${qrY + 13}" width="6" height="6" fill="#111827"/>
  <rect x="${qrX + 6}" y="${qrY + 50}" width="20" height="20" fill="#111827"/>
  <rect x="${qrX + 10}" y="${qrY + 54}" width="12" height="12" fill="#ffffff"/>
  <rect x="${qrX + 13}" y="${qrY + 57}" width="6" height="6" fill="#111827"/>
  <rect x="${qrX + 34}" y="${qrY + 34}" width="10" height="10" fill="#111827"/>
  <rect x="${qrX + 50}" y="${qrY + 36}" width="8" height="8" fill="#111827"/>
  <rect x="${qrX + 36}" y="${qrY + 52}" width="14" height="8" fill="#111827"/>
  <rect x="${qrX + 56}" y="${qrY + 54}" width="12" height="14" fill="#111827"/>
  <text x="${x + (w ~/ 2)}" y="${y + h - 32}" text-anchor="middle" font-family="monospace" font-size="11" font-weight="900" fill="#111827">${_esc(code)}</text>
  <text x="${x + (w ~/ 2)}" y="${y + h - 14}" text-anchor="middle" font-family="monospace" font-size="8.5" font-weight="bold" fill="#ec4899">${_esc(caption)}</text>
''';
  }

  static String _renderLines(
    List<String> lines, {
    required int x,
    required int startY,
    required int lineHeight,
    required double fontSize,
    String fill = '#111827',
    String anchor = 'start',
    bool mono = false,
    bool bold = false,
  }) {
    final buf = StringBuffer();
    int y = startY;
    for (final line in lines) {
      buf.writeln(
        '<text x="$x" y="$y" text-anchor="$anchor" font-family="${mono ? "monospace" : "Arial, sans-serif"}" font-size="$fontSize" font-weight="${bold ? "900" : "normal"}" fill="$fill">${_esc(line)}</text>',
      );
      y += lineHeight;
    }
    return buf.toString();
  }

  static List<String> _wrapText(
    String text,
    int maxCharsPerLine, {
    int maxLines = 4,
  }) {
    final words = text.trim().split(RegExp(r'\s+'));
    if (words.isEmpty || (words.length == 1 && words.first.isEmpty)) {
      return const [''];
    }
    final lines = <String>[];
    var current = '';
    for (final word in words) {
      if (current.isEmpty) {
        current = word;
      } else if (current.length + 1 + word.length <= maxCharsPerLine) {
        current = '$current $word';
      } else {
        lines.add(current);
        current = word;
        if (lines.length >= maxLines - 1) break;
      }
    }
    if (current.isNotEmpty && lines.length < maxLines) {
      lines.add(_clip(current, maxCharsPerLine));
    }
    return lines;
  }

  static String _clip(String text, int maxLen) {
    if (text.length <= maxLen) return text;
    return '${text.substring(0, maxLen - 1)}…';
  }

  static String _esc(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  static String _toDataUri(String svg) =>
      'data:image/svg+xml;utf8,${Uri.encodeComponent(svg)}';
}

class _RenderedPlate {
  final String svgDataUri;
  final String markdown;

  const _RenderedPlate(this.svgDataUri, this.markdown);
}
