import '../models/game_models.dart';

/// Pure-Dart LambdaMOO-style parent/child inheritance and message-allowlist
/// resolver for `terminal`.
///
/// Design rules:
/// - **Parent objects (`isPrototype: true`)** define default `messages`, `verbs`,
///   and the narrow `editableMessages` allowlist that children may override.
/// - **Child objects (`isPrototype: false`)** store `parentId`, `ownerId`, and
///   only their overridden `messages`. Updating a parent automatically updates
///   every child that hasn't overridden that key.
/// - Zero executable scripting: all messages are plain strings with safe token
///   interpolation (`%actor%`, `%object%`, `%room%`, `%item%`, `%price%`, `%target%`).
class MooObjectSystem {
  static const int maxInheritanceDepth = 8;
  static const int maxMessageLength = 300;
  static const int maxObjectNameLength = 80;

  static const String protoRootId = 'proto_root';
  static const String protoPropId = 'proto_prop';
  static const String protoNoteId = 'proto_note';
  static const String protoVendorId = 'proto_vendor';
  static const String protoAudioDeckId = 'proto_audio_deck';
  static const String protoLockableId = 'proto_lockable';
  static const String protoDoorId = 'proto_door';

  /// Built-in canonical parent prototypes. GMs can override or extend these
  /// with live docs in `terminal_world/live/objects/{protoId}`.
  static Map<String, MooObject> seedPrototypes() {
    return {
      protoRootId: const MooObject(
        id: protoRootId,
        name: 'Root Object',
        description: 'Base prototype for all objects in terminal.',
        kenneyAssetId: 'prop_cargo_pallet',
        verbs: ['look'],
        ownerId: 'gm_world',
        isPrototype: true,
        messages: {
          'look_msg': '%object% sits here.',
          'examine_msg': 'You see nothing special about %object%.',
        },
        editableMessages: ['look_msg', 'examine_msg'],
      ),
      protoPropId: const MooObject(
        id: protoPropId,
        name: 'Generic Prop',
        aliases: ['prop'],
        description: 'Static scenery or street dressing.',
        kenneyAssetId: 'prop_cargo_pallet',
        verbs: ['look'],
        parentId: protoRootId,
        ownerId: 'gm_world',
        isPrototype: true,
        messages: {
          'look_msg': '%object% sits here.',
          'examine_msg': '%object% looks worn from the rain.',
        },
        editableMessages: ['look_msg', 'examine_msg'],
      ),
      protoNoteId: const MooObject(
        id: protoNoteId,
        name: 'Note / Dead Drop',
        aliases: ['note', 'flyer', 'sign', 'graffiti'],
        description: 'A readable message, flyer, or wall tag.',
        kenneyAssetId: 'prop_cargo_pallet',
        verbs: ['look', 'read'],
        parentId: protoRootId,
        ownerId: 'gm_world',
        isPrototype: true,
        messages: {
          'look_msg': 'A creased note (%object%) is taped nearby.',
          'examine_msg': 'Try "read %object%" to see what is written on it.',
          'read_msg': '(blank page)',
          // Locked on parent so child owners cannot spoof room broadcasts.
          'oread_msg': '%actor% reads %object%.',
        },
        editableMessages: ['look_msg', 'examine_msg', 'read_msg'],
      ),
      protoVendorId: const MooObject(
        id: protoVendorId,
        name: 'Vendor Crate / Dispenser',
        aliases: ['vendor', 'shop', 'crate', 'dispenser'],
        description: 'A surplus vendor unit stocked with street gear.',
        kenneyAssetId: 'prop_crate_grenades',
        verbs: ['look', 'buy'],
        parentId: protoRootId,
        ownerId: 'gm_world',
        isPrototype: true,
        messages: {
          'look_msg': '%object% hums beside the wall.',
          'examine_msg': 'Stocked with %item% (%price%c).',
          'buy_msg': 'You buy %item% from %object% for %price%c.',
          // Locked on parent.
          'obuy_msg': '%actor% buys %item% from %object%.',
          'sold_out_msg': '%object% blinks red: SOLD OUT.',
        },
        editableMessages: ['look_msg', 'examine_msg', 'buy_msg'],
      ),
      protoAudioDeckId: const MooObject(
        id: protoAudioDeckId,
        name: 'Audio Deck / Boombox',
        aliases: ['deck', 'audio', 'boombox', 'radio', 'tape'],
        description: 'A cassette or synth deck that plays for the room.',
        kenneyAssetId: 'prop_boombox_mixtape',
        verbs: ['look', 'listen'],
        parentId: protoRootId,
        ownerId: 'gm_world',
        isPrototype: true,
        messages: {
          'look_msg': '%object% loops static-laced synth.',
          'examine_msg': 'A scuffed cassette deck labeled "%item%".',
          'play_msg': 'You press PLAY on %object%. %item% fills the room.',
          // Locked on parent.
          'oplay_msg': '%actor% hits PLAY on %object%.',
        },
        editableMessages: ['look_msg', 'examine_msg', 'play_msg'],
      ),
      protoLockableId: const MooObject(
        id: protoLockableId,
        name: 'Locked Container / Door',
        aliases: ['lockable', 'locker', 'safe', 'door'],
        description: 'Heavy steel housing protected by a numeric keypad.',
        kenneyAssetId: 'prop_dead_drop_locker',
        verbs: ['look', 'unlock'],
        parentId: protoRootId,
        ownerId: 'gm_world',
        isPrototype: true,
        messages: {
          'look_msg': '%object% is bolted shut.',
          'examine_msg': 'Heavy steel housing with a 4-digit keypad.',
          // Security feedback locked on parent.
          'locked_msg': 'ACCESS DENIED on %object%.',
          'unlock_msg': 'CLACK-HISS! %object% pops open.',
          'ounlock_msg': '%actor% unlocks %object%.',
        },
        editableMessages: ['look_msg', 'examine_msg'],
      ),
      protoDoorId: const MooObject(
        id: protoDoorId,
        name: 'Apartment Door',
        aliases: ['door', 'entry', 'apt'],
        description: 'Steel security door with a mag-lock keypad.',
        kenneyAssetId: 'prop_dead_drop_locker',
        verbs: ['look', 'open', 'close', 'lock', 'unlock', 'knock'],
        parentId: protoRootId,
        ownerId: 'gm_world',
        isPrototype: true,
        messages: {
          'look_msg': '%object% blocks the doorway.',
          'examine_msg': 'A reinforced door fitted with a numeric mag-lock.',
          'knock_msg': 'You knock firmly on %object%.',
          // Security & room broadcast messages locked on parent.
          'oknock_msg': 'KNOCK-KNOCK! Someone knocks on %object%.',
          'locked_msg': 'ACCESS DENIED — %object% stays bolted.',
          'lock_msg': 'CLICK-CLACK! You bolt %object%.',
          'olock_msg': '%actor% locks %object%.',
          'unlock_msg': 'CLACK-HISS! %object% unlocks.',
          'ounlock_msg': '%actor% unlocks %object%.',
          'open_msg': 'You push %object% open.',
          'oopen_msg': '%actor% opens %object%.',
          'close_msg': 'You pull %object% shut.',
          'oclose_msg': '%actor% closes %object%.',
        },
        editableMessages: ['look_msg', 'examine_msg', 'knock_msg'],
      ),
    };
  }

  /// Merges built-in prototypes with live Firestore objects (live overrides seed).
  static Map<String, MooObject> buildCatalog(Iterable<MooObject> liveObjects) {
    final catalog = seedPrototypes();
    for (final obj in liveObjects) {
      if (obj.id.isNotEmpty) {
        catalog[obj.id] = obj;
      }
    }
    return catalog;
  }

  /// Walks `obj -> parent -> ... -> root`, stopping on missing parent,
  /// cycle detection, or [maxInheritanceDepth].
  static List<MooObject> inheritanceChain(
    MooObject obj,
    Map<String, MooObject> catalog,
  ) {
    final chain = <MooObject>[obj];
    final visited = <String>{obj.id};
    String? nextParentId = obj.parentId;
    while (nextParentId != null &&
        nextParentId.isNotEmpty &&
        chain.length < maxInheritanceDepth) {
      if (!visited.add(nextParentId)) break; // cycle guard
      final parent = catalog[nextParentId];
      if (parent == null) break;
      chain.add(parent);
      nextParentId = parent.parentId;
    }
    return chain;
  }

  /// Resolves all verbs inherited by [obj] (deduplicated, child-first order).
  static List<String> resolveVerbs(
    MooObject obj,
    Map<String, MooObject> catalog,
  ) {
    final out = <String>[];
    final seen = <String>{};
    for (final node in inheritanceChain(obj, catalog)) {
      for (final v in node.verbs) {
        final lower = v.toLowerCase();
        if (seen.add(lower)) out.add(lower);
      }
    }
    return out;
  }

  /// Resolves the raw template and defining object ID for [key], or null if unset.
  static ({String template, String sourceId})? resolveMessageEntry(
    MooObject obj,
    String key,
    Map<String, MooObject> catalog,
  ) {
    final k = key.trim().toLowerCase();
    for (final node in inheritanceChain(obj, catalog)) {
      final val = node.messages[k];
      if (val != null && val.isNotEmpty) {
        return (template: val, sourceId: node.id);
      }
    }
    return null;
  }

  /// Resolves and interpolates message [key] for [obj], falling back to [fallback].
  static String resolveMessage(
    MooObject obj,
    String key,
    Map<String, MooObject> catalog, {
    Map<String, String> tokens = const {},
    String fallback = '',
  }) {
    final entry = resolveMessageEntry(obj, key, catalog);
    final raw = entry?.template ?? fallback;
    if (raw.isEmpty) return '';
    return interpolateTokens(raw, {
      'object': obj.name,
      ...tokens,
    });
  }

  /// Safe, non-executable token substitution (`%actor%`, `%object%`, `%room%`, etc.).
  static String interpolateTokens(
    String template,
    Map<String, String> tokens,
  ) {
    var result = template;
    tokens.forEach((key, value) {
      result = result.replaceAll('%$key%', value);
    });
    return result;
  }

  /// Returns all unique message keys visible anywhere in [obj]'s inheritance chain.
  static List<String> allMessageKeys(
    MooObject obj,
    Map<String, MooObject> catalog,
  ) {
    final keys = <String>[];
    final seen = <String>{};
    for (final node in inheritanceChain(obj, catalog)) {
      for (final k in node.messages.keys) {
        if (seen.add(k)) keys.add(k);
      }
      for (final k in node.editableMessages) {
        if (seen.add(k)) keys.add(k);
      }
    }
    return keys;
  }

  /// Resolves the narrow allowlist of message keys a child object owner may edit.
  /// Looks at the nearest ancestor prototype defining `editableMessages`.
  static Set<String> resolveEditableMessages(
    MooObject obj,
    Map<String, MooObject> catalog,
  ) {
    final chain = inheritanceChain(obj, catalog);
    final startIdx = obj.isPrototype ? 0 : 1;
    for (int i = startIdx; i < chain.length; i++) {
      final node = chain[i];
      if (node.editableMessages.isNotEmpty) {
        return node.editableMessages.map((k) => k.toLowerCase()).toSet();
      }
    }
    return const <String>{};
  }

  /// Checks whether [actorId] may override message [key] on [obj].
  static ({bool allowed, String reason}) canEditMessage({
    required MooObject obj,
    required String key,
    required String actorId,
    required bool isGm,
    required Map<String, MooObject> catalog,
  }) {
    final k = key.trim().toLowerCase();
    if (k.isEmpty) {
      return (allowed: false, reason: 'Message key cannot be empty.');
    }
    if (!RegExp(r'^[a-z0-9_]{1,32}$').hasMatch(k)) {
      return (
        allowed: false,
        reason: 'Message key must be 1-32 lowercase letters, numbers, or _.',
      );
    }
    if (isGm) {
      return (allowed: true, reason: '');
    }
    if (obj.isPrototype) {
      return (
        allowed: false,
        reason: 'Only a GM can edit parent prototype "${obj.id}".',
      );
    }
    if (obj.ownerId != actorId) {
      return (
        allowed: false,
        reason: 'You do not own "${obj.name}".',
      );
    }
    final editable = resolveEditableMessages(obj, catalog);
    if (!editable.contains(k)) {
      final allowedList = editable.isEmpty ? 'none' : editable.join(', ');
      return (
        allowed: false,
        reason:
            '"$k" is locked by parent "${obj.parentId ?? protoRootId}". Editable slots: $allowedList.',
      );
    }
    return (allowed: true, reason: '');
  }

  /// Validates user-supplied message text before persisting.
  static String? validateMessageText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 'Message text cannot be empty.';
    if (trimmed.length > maxMessageLength) {
      return 'Message text exceeds $maxMessageLength characters.';
    }
    return null;
  }

  /// Creates a clean child [MooObject] inheriting defaults from [prototype].
  static MooObject cloneFromPrototype({
    required MooObject prototype,
    required String newId,
    required String name,
    required String ownerId,
    required String roomId,
    required int nowMs,
    List<String> aliases = const [],
  }) {
    final cleanName = name.trim();
    final autoAliases = <String>{
      ...aliases.map((a) => a.toLowerCase()),
      ...cleanName
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 3),
    }.toList();

    return MooObject(
      id: newId,
      name: cleanName.isEmpty ? prototype.name : cleanName,
      aliases: autoAliases,
      description: '',
      kenneyAssetId: prototype.kenneyAssetId,
      verbs: const [],
      parentId: prototype.id,
      ownerId: ownerId,
      roomId: roomId,
      isPrototype: false,
      messages: const {},
      editableMessages: const [],
      updatedAtMs: nowMs,
    );
  }

  /// Builds a concise, human-readable slug ID for a cloned child object.
  static String buildChildId(String parentId, String name, int nowMs) {
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final shortSlug = slug.isEmpty
        ? 'obj'
        : (slug.length > 20 ? slug.substring(0, 20) : slug);
    final suffix = (nowMs % 1000000).toString().padLeft(6, '0');
    return 'obj_${shortSlug}_$suffix';
  }

  /// Renders a classic MOO `@messages <object>` inspection listing.
  static List<String> formatMessagesView(
    MooObject obj,
    Map<String, MooObject> catalog, {
    bool isGm = false,
  }) {
    final editable = resolveEditableMessages(obj, catalog);
    final keys = allMessageKeys(obj, catalog);
    final lines = <String>[
      '== MESSAGES: ${obj.name} (${obj.id}) ==',
      if (obj.isPrototype)
        'Role: PARENT PROTOTYPE · Child-editable: ${obj.editableMessages.join(', ')}'
      else
        'Parent: ${obj.parentId ?? protoRootId} · Editable: ${editable.isEmpty ? "none" : editable.join(', ')}',
    ];
    for (final key in keys) {
      final entry = resolveMessageEntry(obj, key, catalog);
      final isCustom = obj.messages.containsKey(key);
      final isEditable = isGm || (!obj.isPrototype && editable.contains(key));
      final origin = isCustom
          ? 'CUSTOM'
          : 'from ${entry?.sourceId ?? "none"}';
      final lock = isEditable ? 'EDITABLE' : 'LOCKED';
      lines.add(
        '  $key [$origin · $lock]: ${entry?.template ?? "(unset)"}',
      );
    }
    return lines;
  }

  /// Renders the list of parent prototypes for `@parents`.
  static List<String> formatParentList(Map<String, MooObject> catalog) {
    final protos = catalog.values
        .where((o) => o.isPrototype && o.id != protoRootId)
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return [
      '== PARENT PROTOTYPES ==',
      for (final p in protos)
        '  ${p.id} — ${p.name} · editable: [${p.editableMessages.join(', ')}] · verbs: [${resolveVerbs(p, catalog).join(', ')}]',
      'Clone one with: @clone <parentId> as <object name>',
    ];
  }
}
