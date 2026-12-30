import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('KenneyAssetCatalog & PageTemplateRegistry', () {
    test('maps canonical IDs to both 2D print paths and 3D .glb WebAR models', () {
      final grenadeCrate = KenneyAssetCatalog.getOrFallback('prop_crate_grenades');
      expect(grenadeCrate.kenneyKit, contains('Blaster Kit'));
      expect(grenadeCrate.sprite2dPath, endsWith('.png'));
      expect(grenadeCrate.model3dGlbPath, endsWith('.glb'));
      expect(grenadeCrate.blocksMovement, isTrue);
      expect(grenadeCrate.providesCover, isTrue);
    });

    test('registers all 4 core terminal 2000x3200 page templates', () {
      final terminalTemplates = PageTemplateRegistry.getTerminalTemplates();
      final ids = terminalTemplates.map((t) => t.id).toSet();
      expect(
        ids,
        containsAll(<String>{
          'terminal_grid_map',
          'terminal_dossier',
          'terminal_screamsheet',
          'terminal_drama_ad',
        }),
      );
      for (final tmpl in terminalTemplates) {
        expect(tmpl.width, equals(2000));
        expect(tmpl.height, equals(3200));
        expect(tmpl.aspectRatio, equals(0.625));
      }
    });
  });

  group('TerminalWorldEngine — Contextual Page Actions & Single-World State', () {
    late WorldStateSnapshot world;
    const readerId = 'reader_visitor_1';

    setUp(() {
      world = TerminalWorldEngine.seedSector7G();
      world = TerminalWorldEngine.ensureActorEntity(
        world,
        actorEntityId: readerId,
        ownerUserId: 'uid_reader_1',
        handle: 'NeonReader',
      );
    });

    test('buying hand grenades from 1-page gang ad deducts credits and crate stock', () {
      final result = TerminalWorldEngine.executePageAction(
        state: world,
        imageId: TerminalWorldEngine.gangDramaAdPageId,
        actorEntityId: readerId,
        actionId: 'buy_grenades',
      );

      final buyer = result.state.entities[readerId]!;
      final room = result.state.rooms[TerminalWorldEngine.warehouseRoomId]!;
      final crate = room.objects.firstWhere(
        (p) => p.id == TerminalWorldEngine.grenadeCrateId,
      );

      expect(buyer.credits, equals(150));
      expect(buyer.inventory.single.name, contains('Frag Grenade'));
      expect(crate.state['stock'], equals(5));
      expect(result.emittedEvents.single.verb, equals('buy_contraband'));
    });

    test('listening to mixtape increments canonical boombox play count and reveals locker hint', () {
      final result = TerminalWorldEngine.executePageAction(
        state: world,
        imageId: '7GAD01', // Lookup via printed shortCode also works (2026->2099)
        actorEntityId: readerId,
        actionId: 'listen_mixtape',
      );

      final room = result.state.rooms[TerminalWorldEngine.warehouseRoomId]!;
      final boombox = room.objects.firstWhere(
        (p) => p.id == TerminalWorldEngine.boomboxPropId,
      );
      expect(boombox.state['plays'], equals(15));
      expect(result.outputLines.join('\n'), contains('7742'));
    });

    test('killing gang member on ad page mutates canonical room state seen by SSH and future readers', () {
      WorldStateSnapshot current = world;
      // Fight until Razor falls using deterministic RNG
      final rng = math.Random(7);
      for (int i = 0; i < 4; i++) {
        final res = TerminalWorldEngine.executePageAction(
          state: current,
          imageId: TerminalWorldEngine.gangDramaAdPageId,
          actorEntityId: readerId,
          actionId: 'kill_gang_member',
          rng: rng,
        );
        current = res.state;
        if (!current.entities[TerminalWorldEngine.hiredThugId]!.isAlive) {
          break;
        }
      }

      final thug = current.entities[TerminalWorldEngine.hiredThugId]!;
      expect(thug.condition, equals(EntityCondition.dead));

      // Subsequent reader trying to buy grenades from the dead gang member gets canonical response
      final afterDeathBuy = TerminalWorldEngine.executePageAction(
        state: current,
        imageId: TerminalWorldEngine.gangDramaAdPageId,
        actorEntityId: readerId,
        actionId: 'buy_grenades',
      );
      expect(afterDeathBuy.outputLines.first, contains('dead on the warehouse floor'));

      // SSH player typing `look` in the warehouse sees Razor dead in the same world
      final sshLook = TerminalWorldEngine.executeCommand(
        state: current,
        actorEntityId: readerId,
        rawCommand: 'look',
      );
      expect(sshLook.outputLines.join('\n'), contains('Razor (Dock Gang Enforcer) (dead)'));
    });
  });

  group('TerminalWorldEngine — Tabletop WebAR (1 Anchor + Max 5 Scan-Once QR)', () {
    test('locks 1 positional grid anchor, ingests up to 5 QR participants, and blocks a 6th', () {
      var state = TerminalWorldEngine.seedSector7G();
      final startRes = TerminalWorldEngine.startTabletopArSession(
        state: state,
        anchorPageId: '7GWH01',
        hostUserId: 'user_crew_lead',
        sessionId: 'table_1',
      );
      state = startRes.state;
      expect(state.arSessions['table_1'], isNotNull);

      for (int i = 1; i <= 5; i++) {
        final scanRes = TerminalWorldEngine.ingestQrIntoArSession(
          state: state,
          sessionId: 'table_1',
          scannedQrCode: 'PLAYERQR$i',
          fallbackEntityHandle: 'Guest$i',
        );
        state = scanRes.state;
        expect(scanRes.outputLines.first, contains('QR INGESTED $i/5'));
      }

      final sixthScan = TerminalWorldEngine.ingestQrIntoArSession(
        state: state,
        sessionId: 'table_1',
        scannedQrCode: 'PLAYERQR6',
      );
      expect(sixthScan.outputLines.first, contains('Tabletop roster full'));

      // Validate grid movement blocks perimeter walls and allows interior concrete floor
      final blockedMove = TerminalWorldEngine.moveTabletopUnit(
        state: state,
        sessionId: 'table_1',
        entityId: 'qr_runner_playerqr1',
        targetCoord: const GridCoordinate(0, 0), // Reinforced wall
      );
      expect(blockedMove.outputLines.first, contains('blocked'));

      final validMove = TerminalWorldEngine.moveTabletopUnit(
        state: state,
        sessionId: 'table_1',
        entityId: 'qr_runner_playerqr1',
        targetCoord: const GridCoordinate(4, 5), // Open warehouse floor
      );
      expect(
        validMove.state.entities['qr_runner_playerqr1']!.gridPos,
        equals(const GridCoordinate(4, 5)),
      );
    });
  });

  group('TerminalWorldEngine — SSH / MOO Commands & Weekly Turn Compilation', () {
    test('unlocks dead-drop locker #42 via cipher code and compiles headlines into weekly turn packet', () {
      var state = TerminalWorldEngine.seedSector7G();
      state = TerminalWorldEngine.ensureActorEntity(
        state,
        actorEntityId: 'ssh_hacker',
        ownerUserId: 'uid_ssh',
        handle: 'AcidBurn',
      );

      final unlockRes = TerminalWorldEngine.executeCommand(
        state: state,
        actorEntityId: 'ssh_hacker',
        rawCommand: 'unlock locker 7742',
      );
      state = unlockRes.state;
      expect(unlockRes.outputLines.first, contains('unlocks'));
      expect(state.entities['ssh_hacker']!.credits, equals(350));

      final packet = TerminalWorldEngine.compileWeeklyTurnPacket(
        state: state,
        userId: 'user_crew_lead',
        playerName: 'ZeroCool',
      );
      expect(packet.turnPages, hasLength(4));
      expect(packet.turnPages[0].templateId, equals('terminal_grid_map'));
      expect(packet.turnPages[0].sidePreference, equals('left'));
      expect(packet.turnPages[1].templateId, equals('terminal_dossier'));
      expect(packet.turnPages[1].sidePreference, equals('right'));
      expect(packet.turnPages[2].templateId, equals('terminal_screamsheet'));
      expect(packet.turnPages[2].bodyMarkdown, contains('LOCKER #42'));
      expect(packet.spinOffDramaAds, hasLength(1));

      // Verify FanzineBlueprintEngine packs the 4-page turn cleanly for active terminal players
      final blueprint = ScheduledFanzine(
        id: 'bp_test',
        title: 'Terminal Variety Zine',
        shortCode: 'TVZ01',
        weekId: '2026-W44',
        createdAt: DateTime.utc(2026, 10, 31),
      );
      const activePlayer = RecipientFeedContext(
        userId: 'user_crew_lead',
        displayName: 'ZeroCool',
        playsTerminalGame: true,
      );
      final pages = FanzineBlueprintEngine.assembleHypotheticalPages(
        blueprint: blueprint,
        slotIndex: 1,
        recipient: activePlayer,
      );
      expect(pages, hasLength(24));
      // Page 7 (odd/right) receives right-preferring Dossier; Page 8 (even/left) receives left-preferring Overhead Grid!
      expect(pages[6].text, contains('CREW DOSSIER'));
      expect(pages[7].text, contains('POSITIONAL WEBAR ANCHOR · QR 7GWH01'));
      expect(pages[7].imageUrl, startsWith('data:image/svg+xml;utf8,'));
    });
  });

  group('Phase 2 — Kenney .glb/.png Synthesizer & Canonical Firestore Round-Trip', () {
    test('synthesizes spec-valid glTF 2.0 binary .glb and PNG buffers for all Kenney assets', () {
      expect(KenneyAssetCatalog.assets.length, greaterThanOrEqualTo(13));
      for (final asset in KenneyAssetCatalog.assets.values) {
        final glb = KenneyGlbSynthesizer.buildGlbForAsset(asset.id);
        expect(glb.length, greaterThan(128));
        expect(glb.length % 4, equals(0));

        final bd = ByteData.sublistView(glb);
        // glTF 2.0 header: magic 'glTF' (0x46546C67), version 2, exact byte length
        expect(bd.getUint32(0, Endian.little), equals(0x46546C67));
        expect(bd.getUint32(4, Endian.little), equals(2));
        expect(bd.getUint32(8, Endian.little), equals(glb.length));

        // Chunk 0: JSON (0x4E4F534A)
        final jsonLen = bd.getUint32(12, Endian.little);
        expect(bd.getUint32(16, Endian.little), equals(0x4E4F534A));
        final jsonStr = utf8.decode(glb.sublist(20, 20 + jsonLen)).trim();
        final parsedJson = jsonDecode(jsonStr) as Map<String, dynamic>;
        expect((parsedJson['asset'] as Map)['version'], equals('2.0'));
        expect((parsedJson['meshes'] as List), isNotEmpty);

        // Chunk 1: BIN (0x004E4942)
        final binHeaderOffset = 20 + jsonLen;
        expect(
          bd.getUint32(binHeaderOffset + 4, Endian.little),
          equals(0x004E4942),
        );

        // 2D PNG signature: 89 50 4E 47 0D 0A 1A 0A
        final png = KenneyGlbSynthesizer.buildPng2dForAsset(asset.id);
        expect(png.sublist(0, 8), equals([137, 80, 78, 71, 13, 10, 26, 10]));
      }
    });

    test('WorldStateSnapshot round-trips cleanly through JSON for WebGameService Firestore sync', () {
      var initial = TerminalWorldEngine.seedSector7G();
      initial = TerminalWorldEngine.ensureActorEntity(
        initial,
        actorEntityId: 'web_reader_99',
        ownerUserId: 'web_reader_99',
        handle: 'MobileZineReader',
      );
      final arStarted = TerminalWorldEngine.startTabletopArSession(
        state: initial,
        anchorPageId: '7GWH01',
        hostUserId: 'web_reader_99',
      );
      final unlocked = TerminalWorldEngine.executePageAction(
        state: arStarted.state,
        imageId: '7GAD01',
        actorEntityId: 'web_reader_99',
        actionId: 'unlock_dead_drop',
        inputCode: '7742',
      );

      final encodedJson = jsonEncode(unlocked.state.toMap());
      final restored = WorldStateSnapshot.fromMap(
        jsonDecode(encodedJson) as Map<String, dynamic>,
      );

      expect(restored.tick, equals(unlocked.state.tick));
      expect(restored.entities['web_reader_99']!.credits, equals(350));
      expect(restored.arSessions, isNotEmpty);
      expect(
        TerminalWorldEngine.findEncounter(restored, '7GAD01')?.title,
        contains('SECTOR 7G SURPLUS'),
      );
    });
  });

  group('TerminalAdminEngine — Full CRUD & Player Possessions Inspector', () {
    test('creates, updates, moves, manages possessions, and deletes players cleanly', () {
      var state = TerminalWorldEngine.seedSector7G();

      // Create a new player
      const newPlayer = WorldEntity(
        id: 'player_crash',
        ownerId: 'uid_crash',
        handle: 'CrashOverride',
        role: EntityRole.player,
        currentRoomId: TerminalWorldEngine.warehouseRoomId,
        gridPos: GridCoordinate(4, 5),
        str: 14,
        dex: 15,
        con: 13,
        maxHp: 39,
        currentHp: 39,
        credits: 500,
      );
      state = TerminalAdminEngine.upsertEntity(state, newPlayer);
      expect(state.entities['player_crash']?.handle, equals('CrashOverride'));
      expect(
        state.rooms[TerminalWorldEngine.warehouseRoomId]!.occupantIds,
        contains('player_crash'),
      );

      // Grant and adjust possessions
      state = TerminalAdminEngine.upsertEntityPossession(
        state,
        'player_crash',
        const InventoryItem(
          id: 'item_m99_frag',
          name: 'M99 Street Frag Grenade',
          quantity: 2,
          kenneyAssetId: 'weapon_frag_grenade',
        ),
      );
      state = TerminalAdminEngine.adjustEntityPossessionQty(
        state,
        'player_crash',
        'item_m99_frag',
        1,
      );
      expect(state.entities['player_crash']!.inventory.single.quantity, equals(3));

      // Decrement to 0 removes possession
      state = TerminalAdminEngine.adjustEntityPossessionQty(
        state,
        'player_crash',
        'item_m99_frag',
        -3,
      );
      expect(state.entities['player_crash']!.inventory, isEmpty);

      // Moving player to another room updates occupantIds on both rooms
      state = TerminalAdminEngine.upsertEntity(
        state,
        state.entities['player_crash']!.copyWith(
          currentRoomId: TerminalWorldEngine.alleyRoomId,
        ),
      );
      expect(
        state.rooms[TerminalWorldEngine.warehouseRoomId]!.occupantIds,
        isNot(contains('player_crash')),
      );
      expect(
        state.rooms[TerminalWorldEngine.alleyRoomId]!.occupantIds,
        contains('player_crash'),
      );

      // Delete player cleans entity & room occupants
      state = TerminalAdminEngine.deleteEntity(state, 'player_crash');
      expect(state.entities.containsKey('player_crash'), isFalse);
      expect(
        state.rooms[TerminalWorldEngine.alleyRoomId]!.occupantIds,
        isNot(contains('player_crash')),
      );
    });

    test('manages rooms, grid tiles, MooObject props, encounters, and live preview spreads', () {
      var state = TerminalWorldEngine.seedSector7G();

      // Create new room + paint grid tile + add prop + bind encounter
      const barRoom = WorldRoom(
        id: 'room_noodle_bar',
        sectorId: 'sector_7g',
        title: 'Neon Noodle Bar',
        description: 'Steam-shrouded counter serving synth-ramen.',
        exits: {'south': TerminalWorldEngine.alleyRoomId},
        gridSpec: OverheadGridSpec(anchorMarkerId: 'QR-NOODLE-01'),
      );
      state = TerminalAdminEngine.upsertRoom(state, barRoom);
      state = TerminalAdminEngine.setRoomGridTile(
        state,
        roomId: 'room_noodle_bar',
        coord: const GridCoordinate(2, 3),
        kenneyAssetId: 'prop_cyberdeck_desk',
      );
      state = TerminalAdminEngine.upsertRoomProp(
        state,
        'room_noodle_bar',
        const MooObject(
          id: 'ramen_bot_01',
          name: 'Auto-Ramen Dispenser',
          description: 'Dispenses spicy synth-broth for 10c.',
          kenneyAssetId: 'prop_cargo_pallet',
          gridPos: GridCoordinate(4, 2),
          verbs: ['look', 'buy'],
          state: {'stock': 12, 'priceCredits': 10},
        ),
      );
      state = TerminalAdminEngine.upsertEncounter(
        state,
        const PageEncounter(
          imageId: 'ad_noodle_bar',
          shortCode: 'NDL001',
          templateId: 'terminal_drama_ad',
          roomId: 'room_noodle_bar',
          ownerUserId: 'gm_world',
          isPublic: true,
          title: 'NEON NOODLE BAR · LATE NIGHT',
        ),
      );

      final previewPages = TerminalAdminEngine.buildAdminPreviewPages(state);
      expect(previewPages.length, greaterThanOrEqualTo(5));
      expect(
        previewPages.any((p) => (p.text ?? '').contains('Neon Noodle Bar')),
        isTrue,
      );

      // Delete prop and room cleanly
      state = TerminalAdminEngine.deleteRoomProp(
        state,
        'room_noodle_bar',
        'ramen_bot_01',
      );
      expect(state.rooms['room_noodle_bar']!.objects, isEmpty);

      state = TerminalAdminEngine.deleteRoom(state, 'room_noodle_bar');
      expect(state.rooms.containsKey('room_noodle_bar'), isFalse);
      // Encounter rebound cleanly to surviving room rather than left dangling
      expect(state.encounters['ad_noodle_bar']!.roomId, isNot('room_noodle_bar'));

      state = TerminalAdminEngine.deleteEncounter(state, 'ad_noodle_bar');
      expect(state.encounters.containsKey('ad_noodle_bar'), isFalse);
    });
  });

  group('Phase 1 Live Console — Room Chat, Presence & Command Parsing', () {
    test('parseConsoleCommand expands MUD shorthands accurately', () {
      expect(
        TerminalWorldEngine.parseConsoleCommand('"hello room'),
        equals((verb: 'say', arg: 'hello room')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand(':waves slowly.'),
        equals((verb: 'emote', arg: 'waves slowly.')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('n'),
        equals((verb: 'go', arg: 'north')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('south'),
        equals((verb: 'go', arg: 'south')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('who'),
        equals((verb: 'who', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('l'),
        equals((verb: 'look', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('?'),
        equals((verb: 'help', arg: '')),
      );
    });

    test('formatRoomChatEvent renders self vs remote MUD messages and directions', () {
      const sayEvt = RoomChatEvent(
        id: 'e1',
        roomId: 'room_warehouse_7g_east',
        actorId: 'u1',
        actorHandle: 'kevin',
        verb: 'say',
        text: 'anyone here?',
        timestampMs: 1000,
      );
      expect(
        TerminalWorldEngine.formatRoomChatEvent(sayEvt, viewerId: 'u1'),
        equals('You say, "anyone here?"'),
      );
      expect(
        TerminalWorldEngine.formatRoomChatEvent(sayEvt, viewerId: 'u2'),
        equals('kevin says, "anyone here?"'),
      );

      const emoteEvt = RoomChatEvent(
        id: 'e2',
        roomId: 'room_warehouse_7g_east',
        actorId: 'u2',
        actorHandle: 'nyx',
        verb: 'emote',
        text: 'lights a cigarette.',
        timestampMs: 2000,
      );
      expect(
        TerminalWorldEngine.formatRoomChatEvent(emoteEvt, viewerId: 'u1'),
        equals('nyx lights a cigarette.'),
      );

      const arriveEvt = RoomChatEvent(
        id: 'e3',
        roomId: 'room_alley_7g_west',
        actorId: 'u1',
        actorHandle: 'kevin',
        verb: 'arrive',
        text: '',
        direction: 'the north',
        timestampMs: 3000,
      );
      expect(
        TerminalWorldEngine.oppositeDirection('south'),
        equals('the north'),
      );
      expect(
        TerminalWorldEngine.formatRoomChatEvent(arriveEvt, viewerId: 'u2'),
        equals('kevin arrives from the north.'),
      );

      const leaveEvt = RoomChatEvent(
        id: 'e4',
        roomId: 'room_warehouse_7g_east',
        actorId: 'u1',
        actorHandle: 'kevin',
        verb: 'leave',
        text: '',
        direction: 'south',
        timestampMs: 4000,
      );
      expect(
        TerminalWorldEngine.formatRoomChatEvent(leaveEvt, viewerId: 'u2'),
        equals('kevin leaves south.'),
      );
    });

    test('RoomChatEvent, RoomPresence & TerminalPlayerSession round-trip JSON and TTL', () {
      const event = RoomChatEvent(
        id: 'evt_1',
        roomId: 'room_warehouse_7g_east',
        actorId: 'u1',
        actorHandle: 'kevin',
        verb: 'say',
        text: 'test message',
        timestampMs: 1700000000000,
      );
      expect(
        RoomChatEvent.fromMap('evt_1', event.toMap()),
        equals(event),
      );

      const presence = RoomPresence(
        uid: 'u1',
        handle: 'kevin',
        roomId: 'room_warehouse_7g_east',
        lastSeenMs: 100000,
      );
      expect(RoomPresence.fromMap('u1', presence.toMap()), equals(presence));
      expect(presence.isOnlineAt(150000), isTrue);
      expect(presence.isOnlineAt(200000), isFalse);

      const session = TerminalPlayerSession(
        uid: 'u1',
        handle: 'kevin',
        currentRoomId: 'room_alley_7g_west',
        updatedAtMs: 123456,
      );
      expect(
        TerminalPlayerSession.fromMap('u1', session.toMap()),
        equals(session),
      );
    });

    test('describeLiveRoom prints exits, props, NPCs, and online players', () {
      final state = TerminalWorldEngine.seedSector7G();
      final room = state.rooms[TerminalWorldEngine.warehouseRoomId]!;
      final lines = TerminalWorldEngine.describeLiveRoom(
        room: room,
        viewerId: 'u1',
        onlinePlayers: const [
          RoomPresence(
            uid: 'u1',
            handle: 'kevin',
            roomId: TerminalWorldEngine.warehouseRoomId,
            lastSeenMs: 1000,
          ),
          RoomPresence(
            uid: 'u2',
            handle: 'nyx',
            roomId: TerminalWorldEngine.warehouseRoomId,
            lastSeenMs: 1000,
          ),
        ],
        entities: state.entities,
      );
      final joined = lines.join('\n');
      expect(joined, contains('Exits: south, out, alley'));
      expect(joined, contains('Online here: kevin (you), nyx'));
      expect(joined, contains('Razor'));
    });
  });

  group('Phase 3 MOO Parent / Child Object System', () {
    test('cloning a prototype inherits verbs and messages, and updates flow down from parent', () {
      final initialCatalog = MooObjectSystem.buildCatalog(const []);
      final noteProto = initialCatalog[MooObjectSystem.protoNoteId]!;

      final child = MooObjectSystem.cloneFromPrototype(
        prototype: noteProto,
        newId: 'obj_flyer_001',
        name: 'Torn Flyer',
        ownerId: 'u_kevin',
        roomId: TerminalWorldEngine.warehouseRoomId,
        nowMs: 1700000001000,
      );
      expect(child.parentId, equals('proto_note'));
      expect(child.isPrototype, isFalse);
      expect(child.messages, isEmpty);

      final catalogWithChild = MooObjectSystem.buildCatalog([child]);
      expect(
        MooObjectSystem.resolveVerbs(child, catalogWithChild),
        containsAll(['look', 'read']),
      );
      expect(
        MooObjectSystem.resolveMessage(
          child,
          'oread_msg',
          catalogWithChild,
          tokens: {'actor': 'nyx'},
        ),
        equals('nyx reads Torn Flyer.'),
      );

      // GM edits the parent prototype — child inherits immediately without editing child
      final updatedProto = noteProto.copyWith(
        messages: {
          ...noteProto.messages,
          'oread_msg': '%actor% squints at %object% under the neon.',
        },
      );
      final updatedCatalog =
          MooObjectSystem.buildCatalog([updatedProto, child]);
      expect(
        MooObjectSystem.resolveMessage(
          child,
          'oread_msg',
          updatedCatalog,
          tokens: {'actor': 'nyx'},
        ),
        equals('nyx squints at Torn Flyer under the neon.'),
      );
    });

    test('child owners can only edit allowlisted messages on their own objects; GMs bypass', () {
      final base = MooObjectSystem.buildCatalog(const []);
      final child = MooObjectSystem.cloneFromPrototype(
        prototype: base[MooObjectSystem.protoNoteId]!,
        newId: 'obj_note_99',
        name: 'Dead Drop Note',
        ownerId: 'u_owner',
        roomId: TerminalWorldEngine.warehouseRoomId,
        nowMs: 123,
      );
      final catalog = MooObjectSystem.buildCatalog([child]);

      // Owner CAN edit `read_msg` (in proto_note.editableMessages)
      expect(
        MooObjectSystem.canEditMessage(
          obj: child,
          key: 'read_msg',
          actorId: 'u_owner',
          isGm: false,
          catalog: catalog,
        ).allowed,
        isTrue,
      );

      // Owner CANNOT edit `oread_msg` (locked on parent!)
      final lockedCheck = MooObjectSystem.canEditMessage(
        obj: child,
        key: 'oread_msg',
        actorId: 'u_owner',
        isGm: false,
        catalog: catalog,
      );
      expect(lockedCheck.allowed, isFalse);
      expect(lockedCheck.reason, contains('locked by parent'));

      // Non-owner CANNOT edit `read_msg`
      expect(
        MooObjectSystem.canEditMessage(
          obj: child,
          key: 'read_msg',
          actorId: 'u_other',
          isGm: false,
          catalog: catalog,
        ).allowed,
        isFalse,
      );

      // Non-GM CANNOT edit parent prototype directly
      expect(
        MooObjectSystem.canEditMessage(
          obj: base[MooObjectSystem.protoNoteId]!,
          key: 'read_msg',
          actorId: 'u_owner',
          isGm: false,
          catalog: catalog,
        ).allowed,
        isFalse,
      );

      // GM CAN edit locked slots and parent prototypes
      expect(
        MooObjectSystem.canEditMessage(
          obj: child,
          key: 'oread_msg',
          actorId: 'u_gm',
          isGm: true,
          catalog: catalog,
        ).allowed,
        isTrue,
      );
    });

    test('inheritance chain guards against cycles and round-trips MooObject fields', () {
      const a = MooObject(
        id: 'obj_a',
        name: 'A',
        description: 'A',
        kenneyAssetId: 'prop_cargo_pallet',
        parentId: 'obj_b',
        messages: {'read_msg': 'from A'},
        editableMessages: ['read_msg'],
        updatedAtMs: 55,
      );
      const b = MooObject(
        id: 'obj_b',
        name: 'B',
        description: 'B',
        kenneyAssetId: 'prop_cargo_pallet',
        parentId: 'obj_a',
      );
      final chain = MooObjectSystem.inheritanceChain(a, {'obj_a': a, 'obj_b': b});
      expect(chain.map((o) => o.id).toList(), equals(['obj_a', 'obj_b']));

      final roundTripped = MooObject.fromMap(a.toMap());
      expect(roundTripped, equals(a));
    });

    test('parseConsoleCommand recognizes Phase 3 MOO builder commands', () {
      expect(
        TerminalWorldEngine.parseConsoleCommand('@parents'),
        equals((verb: '@parents', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('@clone proto_note as Flyer'),
        equals((verb: '@clone', arg: 'proto_note as Flyer')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('@msgs flyer'),
        equals((verb: '@messages', arg: 'flyer')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('@setmsg flyer read_msg=Meet at Pier 4'),
        equals((verb: '@setmsg', arg: 'flyer read_msg=Meet at Pier 4')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('@desc flyer=Taped under the awning'),
        equals((verb: '@describe', arg: 'flyer=Taped under the awning')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('read flyer'),
        equals((verb: 'read', arg: 'flyer')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('@note Red Flyer = Meet at Pier 4'),
        equals((verb: '@note', arg: 'Red Flyer = Meet at Pier 4')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('@rename flyer = Stained Flyer'),
        equals((verb: '@rename', arg: 'flyer = Stained Flyer')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('exits'),
        equals((verb: 'exits', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('lock door'),
        equals((verb: 'lock', arg: 'door')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('knock apt201'),
        equals((verb: 'knock', arg: 'apt201')),
      );
    });
  });

  group('World Expansion Step 1 — Live Rooms & Lockable Doors', () {
    test('WorldRoom round-trips accessMode, safeZone, reentryBlocked, ownerId & exitDoors', () {
      const room = WorldRoom(
        id: 'room_apt_201',
        sectorId: 'sector_7g',
        title: 'Apt 201',
        description: 'Cramped studio above the dock.',
        exits: {'out': 'room_apt_hallway'},
        accessMode: 'locked_door',
        safeZone: true,
        reentryBlocked: false,
        ownerId: 'u_kevin',
        doorObjectId: 'door_apt_201',
        exitDoors: {'out': 'door_apt_201'},
      );
      expect(WorldRoom.fromMap(room.id, room.toMap()), equals(room));
    });

    test('proto_door locks security messages and canEnterRoom enforces access rules', () {
      final base = MooObjectSystem.buildCatalog(const []);
      final doorProto = base[MooObjectSystem.protoDoorId]!;
      final door = MooObjectSystem.cloneFromPrototype(
        prototype: doorProto,
        newId: 'door_apt_201',
        name: 'Apt 201 Door',
        ownerId: 'u_owner',
        roomId: 'room_apt_hallway',
        nowMs: 100,
      ).copyWith(state: {'locked': true, 'passcode': '4321'});
      final catalog = MooObjectSystem.buildCatalog([door]);

      // Child owner can customize knock_msg, NOT oknock_msg or locked_msg
      expect(
        MooObjectSystem.canEditMessage(
          obj: door,
          key: 'knock_msg',
          actorId: 'u_owner',
          isGm: false,
          catalog: catalog,
        ).allowed,
        isTrue,
      );
      expect(
        MooObjectSystem.canEditMessage(
          obj: door,
          key: 'oknock_msg',
          actorId: 'u_owner',
          isGm: false,
          catalog: catalog,
        ).allowed,
        isFalse,
      );

      const hallway = WorldRoom(
        id: 'room_apt_hallway',
        sectorId: 'sector_7g',
        title: 'Hallway',
        description: 'Flickering tube lights.',
        exits: {'east': 'room_apt_201'},
        exitDoors: {'east': 'door_apt_201'},
      );
      const apt = WorldRoom(
        id: 'room_apt_201',
        sectorId: 'sector_7g',
        title: 'Apt 201',
        description: 'Studio.',
        accessMode: 'locked_door',
        doorObjectId: 'door_apt_201',
      );
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: apt,
          origin: hallway,
          direction: 'east',
          viewerUid: 'u_stranger',
          catalog: catalog,
        ).allowed,
        isFalse,
      );

      final unlockedCatalog = MooObjectSystem.buildCatalog([
        door.copyWith(state: {'locked': false}),
      ]);
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: apt,
          origin: hallway,
          direction: 'east',
          viewerUid: 'u_stranger',
          catalog: unlockedCatalog,
        ).allowed,
        isTrue,
      );

      const vat = WorldRoom(
        id: 'vat_1',
        sectorId: 'sector_7g',
        title: 'Clone Vat',
        description: 'Warm nutrient tank.',
        accessMode: 'one_way_spawn',
        reentryBlocked: true,
      );
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: vat,
          origin: hallway,
          direction: 'west',
          viewerUid: 'u_owner',
          catalog: catalog,
        ).allowed,
        isFalse,
      );

      const cube = WorldRoom(
        id: 'cube_u_owner',
        sectorId: 'sector_7g',
        title: 'Cube 01',
        description: 'Solo sleeper pod.',
        accessMode: 'private_owner',
        safeZone: true,
        ownerId: 'u_owner',
      );
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: cube,
          origin: hallway,
          direction: 'in',
          viewerUid: 'u_other',
          catalog: catalog,
        ).allowed,
        isFalse,
      );
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: cube,
          origin: hallway,
          direction: 'in',
          viewerUid: 'u_owner',
          catalog: catalog,
        ).allowed,
        isTrue,
      );
    });

    test('Step 2 seeds connected Sector 7G hub with Cube Hotel Lobby & locked Apt 201/202', () {
      final state = TerminalWorldEngine.seedSector7G();
      expect(state.rooms.length, equals(6));

      final alley = state.rooms[TerminalWorldEngine.alleyRoomId]!;
      final lobby = state.rooms[TerminalWorldEngine.cubeLobbyRoomId]!;
      final hall = state.rooms[TerminalWorldEngine.aptHallwayRoomId]!;
      final apt201 = state.rooms[TerminalWorldEngine.apt201RoomId]!;
      final apt202 = state.rooms[TerminalWorldEngine.apt202RoomId]!;

      expect(alley.exits['east'], equals(TerminalWorldEngine.cubeLobbyRoomId));
      expect(alley.exits['west'], equals(TerminalWorldEngine.aptHallwayRoomId));
      expect(lobby.safeZone, isTrue);
      expect(lobby.exits['west'], equals(TerminalWorldEngine.alleyRoomId));
      expect(hall.exits['north'], equals(TerminalWorldEngine.apt201RoomId));
      expect(hall.exits['south'], equals(TerminalWorldEngine.apt202RoomId));
      expect(apt201.accessMode, equals('locked_door'));
      expect(apt202.accessMode, equals('locked_door'));

      final catalog = MooObjectSystem.buildCatalog([
        for (final r in state.rooms.values) ...r.objects,
      ]);
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: apt201,
          origin: hall,
          direction: 'north',
          viewerUid: 'u_visitor',
          catalog: catalog,
        ).allowed,
        isFalse,
      );
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: lobby,
          origin: alley,
          direction: 'east',
          viewerUid: 'u_visitor',
          catalog: catalog,
        ).allowed,
        isTrue,
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('rent cube'),
        equals((verb: 'rent_cube', arg: 'cube')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('enter cube'),
        equals((verb: 'enter_cube', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('checkout'),
        equals((verb: 'checkout_cube', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('check out'),
        equals((verb: 'checkout_cube', arg: '')),
      );
      expect(
        TerminalWorldEngine.parseConsoleCommand('exit'),
        equals((verb: 'go', arg: 'out')),
      );
    });

    test('mergeMissingSeedRooms adds missing rooms and exits without overwriting custom edits',
        () {
      final seed = TerminalWorldEngine.seedSector7G();
      final oldWarehouse = seed.rooms[TerminalWorldEngine.warehouseRoomId]!
          .copyWith(title: 'Custom Warehouse Title');
      final oldAlley = seed.rooms[TerminalWorldEngine.alleyRoomId]!.copyWith(
        exits: const {
          'warehouse': TerminalWorldEngine.warehouseRoomId,
          'in': TerminalWorldEngine.warehouseRoomId,
          'north': TerminalWorldEngine.warehouseRoomId,
        },
      );
      final stale = seed.copyWith(
        tick: 7,
        rooms: {
          TerminalWorldEngine.warehouseRoomId: oldWarehouse,
          TerminalWorldEngine.alleyRoomId: oldAlley,
        },
      );

      final res = TerminalAdminEngine.mergeMissingSeedRooms(stale);
      expect(res.addedRooms, equals(4));
      expect(res.addedExits, equals(4));
      expect(res.state.tick, equals(8));
      expect(res.state.rooms.length, equals(6));
      expect(
        res.state.rooms[TerminalWorldEngine.warehouseRoomId]!.title,
        equals('Custom Warehouse Title'),
      );
      expect(
        res.state.rooms[TerminalWorldEngine.alleyRoomId]!.exits['hotel'],
        equals(TerminalWorldEngine.cubeLobbyRoomId),
      );
      expect(
        res.state.rooms.containsKey(TerminalWorldEngine.cubeLobbyRoomId),
        isTrue,
      );

      // Re-running is a no-op.
      final second = TerminalAdminEngine.mergeMissingSeedRooms(res.state);
      expect(second.addedRooms, equals(0));
      expect(second.addedExits, equals(0));
      expect(second.state.tick, equals(8));
    });

    test('canEnterRoom ignores stale exitDoors whose linkedRoomId does not match destination',
        () {
      const staleHallway = WorldRoom(
        id: 'room_apt_hallway',
        sectorId: 'sector_7g',
        title: 'Dockside Apartments',
        description: 'Hallway',
        exits: {'north': 'street_17_6'},
        exitDoors: {'north': 'door_apt_201'},
      );
      const streetRoom = WorldRoom(
        id: 'street_17_6',
        sectorId: 'sector_7g',
        title: 'DOCKSIDE (south side)',
        description: 'Street',
      );
      const apt201 = WorldRoom(
        id: 'room_apt_201',
        sectorId: 'sector_7g',
        title: 'Apartment 201',
        description: 'Studio',
        doorObjectId: 'door_apt_201',
      );
      const lockedDoor = MooObject(
        id: 'door_apt_201',
        name: 'Apt 201 Steel Door',
        description: 'Locked door',
        kenneyAssetId: 'prop_dead_drop_locker',
        parentId: 'proto_door',
        state: {
          'locked': true,
          'linkedRoomId': 'room_apt_201',
        },
      );
      const catalog = {'door_apt_201': lockedDoor};

      // Stepping north onto the street must NOT be blocked by Apt 201's stale door binding.
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: streetRoom,
          origin: staleHallway,
          direction: 'north',
          viewerUid: 'u1',
          catalog: catalog,
        ).allowed,
        isTrue,
      );

      // Entering Apt 201 itself is still properly blocked by the locked door.
      expect(
        TerminalWorldEngine.canEnterRoom(
          destination: apt201,
          origin: staleHallway,
          direction: 'west',
          viewerUid: 'u1',
          catalog: catalog,
        ).allowed,
        isFalse,
      );
    });

    test('parseMoveSteps expands multi-step shorthand sequences', () {
      expect(
        TerminalWorldEngine.parseMoveSteps('s s s e e n'),
        equals(['south', 'south', 'south', 'east', 'east', 'north']),
      );
      expect(
        TerminalWorldEngine.parseMoveSteps('street w  n exit in'),
        equals(['street', 'west', 'north', 'out', 'in']),
      );
      expect(TerminalWorldEngine.parseMoveSteps('   '), isEmpty);
    });

    test('executeCommand supports multi-step go and stops on invalid exit', () {
      final seed = TerminalWorldEngine.seedSector7G();
      final state = TerminalWorldEngine.ensureActorEntity(
        seed,
        actorEntityId: 'runner_1',
        ownerUserId: 'runner_1',
        handle: 'Runner',
      );
      // warehouse -> south (alley) -> east (cube lobby) -> west (alley)
      final ok = TerminalWorldEngine.executeCommand(
        state: state,
        actorEntityId: 'runner_1',
        rawCommand: 'go s e w',
      );
      expect(
        ok.state.entities['runner_1']!.currentRoomId,
        equals(TerminalWorldEngine.alleyRoomId),
      );
      expect(ok.outputLines.first, contains('Walked 3 steps (south → east → west)'));

      // warehouse -> south (alley) -> down (invalid, should stop in alley)
      final partial = TerminalWorldEngine.executeCommand(
        state: state,
        actorEntityId: 'runner_1',
        rawCommand: 'go s down e',
      );
      expect(
        partial.state.entities['runner_1']!.currentRoomId,
        equals(TerminalWorldEngine.alleyRoomId),
      );
      expect(partial.outputLines.any((l) => l.contains('Cannot go')), isTrue);
    });

    test('WorldRoom feature flags round-trip JSON and renameRoom cascades safely',
        () {
      final seed = TerminalWorldEngine.seedSector7G();
      expect(
        seed.rooms[TerminalWorldEngine.alleyRoomId]!.isCloneVatExit,
        isTrue,
      );
      expect(
        seed.rooms[TerminalWorldEngine.cubeLobbyRoomId]!.isCubeHotelLobby,
        isTrue,
      );

      final custom = const WorldRoom(
        id: 'room_hotel_north',
        sectorId: 'sector_7g',
        title: 'North Capsule Hotel',
        description: 'Lobby B',
        safeZone: true,
        isCubeHotelLobby: true,
        isCloneVatExit: true,
        accessMode: 'locked_door',
      );
      expect(WorldRoom.fromMap(custom.id, custom.toMap()), equals(custom));
      expect(custom.hasLockingDoor, isTrue);

      // Duplicate ID must fail validation
      final dup = TerminalAdminEngine.renameRoom(
        seed,
        oldRoomId: TerminalWorldEngine.cubeLobbyRoomId,
        newRoomId: TerminalWorldEngine.warehouseRoomId,
      );
      expect(dup.error, isNotNull);
      expect(dup.error, contains('already in use'));

      // Reserved prefixes must fail validation
      final reserved = TerminalAdminEngine.renameRoom(
        seed,
        oldRoomId: TerminalWorldEngine.cubeLobbyRoomId,
        newRoomId: 'vat_custom_room',
      );
      expect(reserved.error, isNotNull);

      // Valid rename cascades exits, encounters, and entity locations
      final ok = TerminalAdminEngine.renameRoom(
        seed,
        oldRoomId: TerminalWorldEngine.cubeLobbyRoomId,
        newRoomId: 'room_neon_cube_lobby',
      );
      expect(ok.error, isNull);
      expect(ok.state.rooms.containsKey('room_neon_cube_lobby'), isTrue);
      expect(
        ok.state.rooms.containsKey(TerminalWorldEngine.cubeLobbyRoomId),
        isFalse,
      );
      expect(
        ok.state.rooms[TerminalWorldEngine.alleyRoomId]!.exits['hotel'],
        equals('room_neon_cube_lobby'),
      );
    });

    test('ensureCloneTemplateNpc creates isolated gang starter NPC without overwriting edits',
        () {
      final seed = TerminalWorldEngine.seedSector7G();
      const vatExit = WorldRoom(
        id: 'room_dragons_den',
        sectorId: 'sector_7g',
        title: 'Diamond Dragons Den',
        description: 'Backroom hatch.',
        isCloneVatExit: true,
      );
      final withRoom = TerminalAdminEngine.upsertRoom(seed, vatExit);
      final created =
          TerminalAdminEngine.ensureCloneTemplateNpc(withRoom, vatExit);
      expect(created.created, isTrue);

      final tplId = TerminalAdminEngine.cloneTemplateNpcId('room_dragons_den');
      final tpl = created.state.entities[tplId]!;
      expect(tpl.role, equals(EntityRole.npc));
      expect(tpl.currentRoomId, equals('room_dragons_den'));
      expect(tpl.factionId, equals('gang_room_dragons_den'));

      // Admin edits template NPC in NPCs tab; re-saving room must preserve edits.
      final customized = TerminalAdminEngine.upsertEntity(
        created.state,
        tpl.copyWith(handle: 'Dragon Recruit', maxHp: 22, factionId: 'dragons'),
      );
      final second =
          TerminalAdminEngine.ensureCloneTemplateNpc(customized, vatExit);
      expect(second.created, isFalse);
      expect(second.state.entities[tplId]!.handle, equals('Dragon Recruit'));
      expect(second.state.entities[tplId]!.factionId, equals('dragons'));
    });
  });
}
