import 'package:equatable/equatable.dart';
import 'game_models.dart';

/// Categorizes each of the 24 physical slots in a saddle-stitched Characterbook.
enum CharacterbookSlotKind {
  cover,
  indiciaToc,
  content,
  centerfoldSheet,
  ad,
}

/// Static structural definition of a single page slot (`1..24`) in a Characterbook.
class CharacterbookSlotSpec extends Equatable {
  final int pageNumber;
  final CharacterbookSlotKind kind;
  final String label;
  final String shortLabel;
  final String zone;
  final String? contentIndexLabel;

  const CharacterbookSlotSpec({
    required this.pageNumber,
    required this.kind,
    required this.label,
    required this.shortLabel,
    required this.zone,
    this.contentIndexLabel,
  });

  bool get isLeftPage => pageNumber.isEven;
  bool get isRightPage => pageNumber.isOdd;

  @override
  List<Object?> get props => [
    pageNumber,
    kind,
    label,
    shortLabel,
    zone,
    contentIndexLabel,
  ];
}

/// A single character-specific ability, move, perk, or cyberware feature printed on p. 8
/// and summarized on the Centerfold Character Sheet (p. 13).
class CharacterbookAbility extends Equatable {
  final String name;
  final String tag;
  final String summary;
  final int uses;

  const CharacterbookAbility({
    required this.name,
    this.tag = 'MOVE',
    required this.summary,
    this.uses = 1,
  });

  CharacterbookAbility copyWith({
    String? name,
    String? tag,
    String? summary,
    int? uses,
  }) {
    return CharacterbookAbility(
      name: name ?? this.name,
      tag: tag ?? this.tag,
      summary: summary ?? this.summary,
      uses: uses ?? this.uses,
    );
  }

  @override
  List<Object?> get props => [name, tag, summary, uses];
}

/// A personal NPC contact printed on p. 14 ("Your Contacts").
class CharacterbookContact extends Equatable {
  final String name;
  final String role;
  final String note;
  final int trust;

  const CharacterbookContact({
    required this.name,
    required this.role,
    required this.note,
    this.trust = 2,
  });

  CharacterbookContact copyWith({
    String? name,
    String? role,
    String? note,
    int? trust,
  }) {
    return CharacterbookContact(
      name: name ?? this.name,
      role: role ?? this.role,
      note: note ?? this.note,
      trust: trust ?? this.trust,
    );
  }

  @override
  List<Object?> get props => [name, role, note, trust];
}

/// Editable authoring draft for compiling a 24-page physical/digital
/// `"The [Character Name] Characterbook"` booklet.
class CharacterbookDraft extends Equatable {
  final String entityId;
  final String characterName;
  final String archetype;
  final int editionNumber;
  final String campaignWeek;
  final String shortCode;
  final String kenneyCharacterId;
  final String bio;
  final String personalHook;
  final String scarsOrHistory;
  final String faction;
  final String homeDistrict;
  final int str;
  final int dex;
  final int con;
  final int maxHp;
  final int currentHp;
  final int credits;
  final List<CharacterbookAbility> abilities;
  final List<InventoryItem> gear;
  final List<CharacterbookContact> contacts;
  final List<String> rumors;
  final List<String> nextUpgrades;
  final List<String> howToPlayRules;
  final List<String> conflictRules;
  final List<String> adSlotTitles;

  const CharacterbookDraft({
    required this.entityId,
    required this.characterName,
    this.archetype = 'Street Runner',
    this.editionNumber = 1,
    this.campaignWeek = '2026-W44',
    this.shortCode = 'CB0001',
    this.kenneyCharacterId = 'char_player_runner',
    this.bio = '',
    this.personalHook = 'Pay off the dockside debt before the syndicate collects.',
    this.scarsOrHistory = 'Edition 1 — Fresh off the transit line. No scars logged yet.',
    this.faction = 'independent',
    this.homeDistrict = 'Sector 7G East Docks',
    this.str = 10,
    this.dex = 12,
    this.con = 11,
    this.maxHp = 24,
    this.currentHp = 24,
    this.credits = 200,
    this.abilities = const [],
    this.gear = const [],
    this.contacts = const [],
    this.rumors = const [],
    this.nextUpgrades = const [],
    this.howToPlayRules = defaultHowToPlayRules,
    this.conflictRules = defaultConflictRules,
    this.adSlotTitles = defaultAdSlotTitles,
  });

  String get bookTitle => 'The $characterName Characterbook';

  int get armorClass => 10 + ((dex - 10) ~/ 2);

  static const List<String> defaultHowToPlayRules = [
    '1. PLAY AT THE TABLE: Meet weekly (~3 hrs). The GM describes the scene; you declare what your character does.',
    '2. MAKE A CHECK (FUZZY): When the outcome is risky, roll dice + your relevant Stat (rules TBD).',
    '3. PAPER + PHONE: Pencil HP, ammo, clues, and notes right on these pages. Scan QR icons when the app resolves hidden state.',
    '4. MAKE IT YOURS: Write all over this booklet. Need a clean sheet? Tap Share to print a duplicate or just the Centerfold.',
    '5. TEAMWORK: Ask the other 3–5 players what contacts, gear, or rumors are printed in THEIR Characterbooks.',
  ];

  static const List<String> defaultConflictRules = [
    'TURN ORDER (FUZZY): Act in spotlight order or roll DEX to jump first when shots fly.',
    'ON YOUR TURN: Move + take 1 Main Action (Strike, Use Ability, Hack/Scan, Help an Ally, or Take Cover).',
    'HELPING AN ALLY: Describe how you set them up to grant advantage or +2 on their check.',
    'TAKING HITS: Mark off HP bubbles in pencil on the Centerfold (p. 12). At 0 HP you are Downed & gain a Scar.',
    'RECOVERING: Catch your breath between scenes, or spend Downtime (p. 19) to patch up before next week.',
  ];

  static const List<String> defaultAdSlotTitles = [
    'AD #1 · WELCOME TO THE DISTRICT (IN-WORLD FLAVOR)',
    'AD #2 · STREET CLASSIFIEDS & DEAD DROPS',
    'AD #3 · CHROME & CIRCUITRY QUARTERLY',
    'AD #4 · SURPLUS HARDWARE & CONTRABAND',
    'AD #5 · LOCAL TRANSIT & NIGHT MARKET',
    'AD #6 · BOUNTIES, RUMORS & PERSONALS',
    'AD #7 · FANZINE SUBSCRIBER SWAP (INSIDE BACK)',
    'AD #8 · BACK COVER FEATURED SPONSOR',
  ];

  /// Synthesizes a rich, editable [CharacterbookDraft] from any canonical [WorldEntity]
  /// and surrounding [WorldStateSnapshot] (pulling real gear, room, NPC contacts, and ads).
  factory CharacterbookDraft.fromWorldEntity(
    WorldEntity entity,
    WorldStateSnapshot world, {
    int editionNumber = 1,
  }) {
    final room = world.rooms[entity.currentRoomId];
    final cleanCode = entity.handle
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final shortCode =
        'CB${(cleanCode.isEmpty ? 'HERO' : cleanCode).padRight(4, 'X').substring(0, 4)}';

    final inferredArchetype = switch (entity.role) {
      EntityRole.player =>
        entity.dex >= entity.str ? 'Street Netrunner' : 'Dockside Enforcer',
      EntityRole.hiredThug => 'Hired Muscle',
      EntityRole.vendor => 'Black-Market Fence',
      EntityRole.npc => 'Local Contact',
    };

    // Pull up to 3 other entities from the world as starting personal contacts
    final otherActors = world.entities.values
        .where((e) => e.id != entity.id)
        .take(3)
        .toList();
    final contacts = <CharacterbookContact>[
      for (final other in otherActors)
        CharacterbookContact(
          name: other.handle,
          role: switch (other.role) {
            EntityRole.hiredThug => 'Armed Guard / Rival',
            EntityRole.vendor => 'Street Vendor',
            EntityRole.player => 'Table Ally',
            EntityRole.npc => 'District Fixer',
          },
          note: other.dialogue?.isNotEmpty == true
              ? other.dialogue!
              : (other.bio.isNotEmpty
                  ? other.bio
                  : 'Last seen around ${world.rooms[other.currentRoomId]?.title ?? other.currentRoomId}.'),
          trust: other.role == EntityRole.hiredThug ? 1 : 3,
        ),
      if (otherActors.length < 3)
        const CharacterbookContact(
          name: 'Mina "Solder" K.',
          role: 'Back-Alley Tech',
          note: 'Patches gear on credit if you bring her salvaged parts.',
          trust: 3,
        ),
    ];

    // Pull existing 1-page drama ads into ad slots where available
    final worldAds = world.encounters.values
        .where((e) => e.templateId != 'terminal_grid_map')
        .toList();
    final adTitles = List<String>.from(defaultAdSlotTitles);
    for (int i = 0; i < worldAds.length && i < 4; i++) {
      // Slot real in-world ads into prime interior ad slots (#3, #4, #5, #6)
      adTitles[i + 2] =
          'AD #${i + 3} · ${worldAds[i].title.toUpperCase()} (${worldAds[i].shortCode})';
    }

    final defaultAbilities = <CharacterbookAbility>[
      CharacterbookAbility(
        name: entity.dex >= entity.str ? 'Ghost the Signal' : 'Breach & Clear',
        tag: '1/SCENE',
        summary: entity.dex >= entity.str
            ? 'Slip past a camera, lock, or patrol without raising alert (fuzzy rule placeholder).'
            : 'Force open a locked door or shove an enemy out of cover (fuzzy rule placeholder).',
        uses: 2,
      ),
      const CharacterbookAbility(
        name: 'Streetwise Read',
        tag: 'PASSIVE',
        summary:
            'Ask the GM one honest question about who really runs the room or where the exit is.',
        uses: 1,
      ),
      const CharacterbookAbility(
        name: 'Emergency Rig',
        tag: '1/SESSION',
        summary:
            'Jury-rig a broken tool, deck, or weapon so it works one last time under pressure.',
        uses: 1,
      ),
      const CharacterbookAbility(
        name: 'Back-Channel Ping',
        tag: 'APP HOOK',
        summary:
            'Scan a Contact or Location QR with your phone to check if they are still safe or open.',
        uses: 2,
      ),
    ];

    final rumors = <String>[
      'Someone rented the ${room?.title ?? "East Dock Warehouse"} under a shell name last Tuesday.',
      if (entity.knownCodes.isNotEmpty)
        'You memorized a cipher nobody else at the table has: ${entity.knownCodes.first}.'
      else
        'A dead-drop locker behind the noodle stand opens before midnight on Thursdays.',
      'One of the local guards is quietly selling surplus crates off the manifest.',
    ];

    final nextUpgrades = <String>[
      '[ ] Tier 2 Archetype Move — Unlock after 3 sessions or first Roll-Up',
      '[ ] +1 to any Core Stat (STR / DEX / CON) — Mark on Centerfold p. 12',
      '[ ] Signature Gear Mod — Upgrade one weapon or tool on p. 10',
      '[ ] Trusted Contact — Raise any Contact to Trust 5 on p. 14',
    ];

    return CharacterbookDraft(
      entityId: entity.id,
      characterName: entity.handle,
      archetype: inferredArchetype,
      editionNumber: editionNumber,
      campaignWeek: world.currentWeekId,
      shortCode: shortCode,
      kenneyCharacterId: entity.kenneyCharacterId,
      bio: entity.bio.isNotEmpty
          ? entity.bio
          : 'You grew up knowing every shortcut in ${room?.title ?? "Sector 7G"}. Tonight your crew meets again.',
      personalHook: entity.pendingWeeklyOrder?.isNotEmpty == true
          ? entity.pendingWeeklyOrder!
          : 'Find out who owns the manifest at ${room?.title ?? "Sector 7G"} before the syndicate locks down the block.',
      scarsOrHistory:
          'Edition ${editionNumber.toString().padLeft(2, "0")} · Record ${entity.wins}W/${entity.losses}L · Write new scars & milestones here in pencil.',
      faction: entity.factionId,
      homeDistrict: room != null
          ? '${room.title} (${room.sectorId})'
          : 'Sector 7G East Docks',
      str: entity.str,
      dex: entity.dex,
      con: entity.con,
      maxHp: entity.maxHp,
      currentHp: entity.currentHp,
      credits: entity.credits,
      abilities: defaultAbilities,
      gear: entity.inventory.isNotEmpty
          ? List<InventoryItem>.from(entity.inventory)
          : const [
              InventoryItem(
                id: 'starter_deck',
                name: 'Pocket Cyberdeck / Multi-Tool',
                quantity: 1,
                kenneyAssetId: 'prop_cyberdeck_desk',
              ),
              InventoryItem(
                id: 'starter_sidearm',
                name: 'Compact Sidearm',
                quantity: 1,
                kenneyAssetId: 'weapon_smg_blaster',
              ),
            ],
      contacts: contacts,
      rumors: rumors,
      nextUpgrades: nextUpgrades,
      adSlotTitles: adTitles,
    );
  }

  CharacterbookDraft copyWith({
    String? entityId,
    String? characterName,
    String? archetype,
    int? editionNumber,
    String? campaignWeek,
    String? shortCode,
    String? kenneyCharacterId,
    String? bio,
    String? personalHook,
    String? scarsOrHistory,
    String? faction,
    String? homeDistrict,
    int? str,
    int? dex,
    int? con,
    int? maxHp,
    int? currentHp,
    int? credits,
    List<CharacterbookAbility>? abilities,
    List<InventoryItem>? gear,
    List<CharacterbookContact>? contacts,
    List<String>? rumors,
    List<String>? nextUpgrades,
    List<String>? howToPlayRules,
    List<String>? conflictRules,
    List<String>? adSlotTitles,
  }) {
    return CharacterbookDraft(
      entityId: entityId ?? this.entityId,
      characterName: characterName ?? this.characterName,
      archetype: archetype ?? this.archetype,
      editionNumber: editionNumber ?? this.editionNumber,
      campaignWeek: campaignWeek ?? this.campaignWeek,
      shortCode: shortCode ?? this.shortCode,
      kenneyCharacterId: kenneyCharacterId ?? this.kenneyCharacterId,
      bio: bio ?? this.bio,
      personalHook: personalHook ?? this.personalHook,
      scarsOrHistory: scarsOrHistory ?? this.scarsOrHistory,
      faction: faction ?? this.faction,
      homeDistrict: homeDistrict ?? this.homeDistrict,
      str: str ?? this.str,
      dex: dex ?? this.dex,
      con: con ?? this.con,
      maxHp: maxHp ?? this.maxHp,
      currentHp: currentHp ?? this.currentHp,
      credits: credits ?? this.credits,
      abilities: abilities ?? this.abilities,
      gear: gear ?? this.gear,
      contacts: contacts ?? this.contacts,
      rumors: rumors ?? this.rumors,
      nextUpgrades: nextUpgrades ?? this.nextUpgrades,
      howToPlayRules: howToPlayRules ?? this.howToPlayRules,
      conflictRules: conflictRules ?? this.conflictRules,
      adSlotTitles: adSlotTitles ?? this.adSlotTitles,
    );
  }

  @override
  List<Object?> get props => [
    entityId,
    characterName,
    archetype,
    editionNumber,
    campaignWeek,
    shortCode,
    kenneyCharacterId,
    bio,
    personalHook,
    scarsOrHistory,
    faction,
    homeDistrict,
    str,
    dex,
    con,
    maxHp,
    currentHp,
    credits,
    abilities,
    gear,
    contacts,
    rumors,
    nextUpgrades,
    howToPlayRules,
    conflictRules,
    adSlotTitles,
  ];
}
