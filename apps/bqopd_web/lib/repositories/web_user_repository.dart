import 'dart:async';
import 'dart:convert';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/firebase_mocks.dart';

/// Concrete web implementation of IUserRepository.
/// Handles user metadata lookup and real-time public works/mentions synchronizations.
class WebUserRepository implements IUserRepository {
  @override
  Stream<UserProfile?> watchUser(String uid) {
    final controller = StreamController<UserProfile?>();
    final unsub = fsListenDoc('profiles/$uid', (String jsonStr) {
      final decoded = jsonDecode(jsonStr);
      if (decoded['exists'] == true) {
        controller.add(UserProfile.fromMap(decoded['id'], restoreTimestamps(decoded['data'])));
      } else {
        controller.add(null);
      }
    });
    controller.onCancel = () { unsub.callAsFunction(); };
    return controller.stream;
  }

  static const List<String> _capabilityRoleKeys = [
    'admin',
    'moderator',
    'curator',
    'terminalGM',
  ];

  /// Merges the private `Users/{uid}` document with the authoritative `roles/{uid}`
  /// Firestore mirror and Firebase Auth custom claims (`tokenClaims`).
  ///
  /// Never trusts self-asserted role fields (`admin`, `isAdmin`, `role`, `roles`, etc.)
  /// stored on `Users/{uid}`—capability roles come exclusively from `roles/{uid}`
  /// (written only by the `set_user_roles` Admin SDK Cloud Function) or Auth `tokenClaims`.
  static Map<String, dynamic> mergeAccountWithRoles(
    Map<String, dynamic>? userData,
    Map<String, dynamic>? rolesData, [
    Map<String, dynamic>? tokenClaims,
  ]) {
    final merged = <String, dynamic>{...?userData};

    // Strip any untrusted client-writable role fields from Users/{uid}
    for (final untrustedKey in const [
      'admin',
      'isAdmin',
      'moderator',
      'isModerator',
      'curator',
      'isCurator',
      'isCuratorRole',
      'terminalGM',
      'isTerminalGM',
      'Editor',
      'roles',
    ]) {
      merged.remove(untrustedKey);
    }
    merged['role'] = 'user';

    final rawRoles = <String>[];

    for (final key in _capabilityRoleKeys) {
      final bool enabled;
      if (rolesData != null && rolesData.containsKey(key)) {
        enabled = rolesData[key] == true;
      } else if (tokenClaims != null) {
        enabled = tokenClaims[key] == true;
      } else {
        enabled = false;
      }

      merged[key] = enabled;

      if (key == 'admin') {
        merged['isAdmin'] = enabled;
      } else if (key == 'moderator') {
        merged['isModerator'] = enabled;
      } else if (key == 'curator') {
        merged['isCuratorRole'] = enabled;
        merged['isCurator'] = enabled;
      } else if (key == 'terminalGM') {
        merged['isTerminalGM'] = enabled;
      }

      if (enabled) {
        rawRoles.add(key);
      }
    }

    merged['roles'] = rawRoles;
    if (merged['isAdmin'] == true) {
      merged['role'] = 'admin';
    } else if (merged['isModerator'] == true) {
      merged['role'] = 'moderator';
    } else if (merged['isCuratorRole'] == true) {
      merged['role'] = 'curator';
    }
    return merged;
  }

  @override
  Stream<UserAccount?> watchUserAccount(String uid) {
    final controller = StreamController<UserAccount?>();

    bool hasUserSnap = false;
    bool userExists = false;
    Map<String, dynamic>? userData;

    bool hasRolesSnap = false;
    Map<String, dynamic>? rolesData;

    Map<String, dynamic>? tokenClaims;
    bool fallbackFired = false;
    bool didForceRefreshToken = false;

    void maybeRefreshTokenClaims() {
      if (didForceRefreshToken || uid != getCurrentUserId()) return;
      if (rolesData == null || tokenClaims == null) return;

      final needsRefresh = _capabilityRoleKeys.any((key) =>
          rolesData!.containsKey(key) &&
          (rolesData![key] == true) != (tokenClaims![key] == true));
      if (needsRefresh) {
        didForceRefreshToken = true;
        getAuthClaims(forceRefresh: true).then((freshClaims) {
          tokenClaims = freshClaims;
        });
      }
    }

    void emitIfReady() {
      if (controller.isClosed) return;
      if (!hasUserSnap || (!hasRolesSnap && !fallbackFired)) return;

      if (!userExists && (rolesData == null || rolesData!.isEmpty)) {
        controller.add(null);
        return;
      }

      maybeRefreshTokenClaims();
      final merged = mergeAccountWithRoles(userData, rolesData, tokenClaims);
      controller.add(UserAccount.fromMap(uid, restoreTimestamps(merged)));
    }

    final fallbackTimer = Timer(const Duration(milliseconds: 1500), () {
      if (!hasRolesSnap && !controller.isClosed) {
        fallbackFired = true;
        emitIfReady();
      }
    });

    if (uid == getCurrentUserId()) {
      getAuthClaims().then((claims) {
        tokenClaims = claims;
        if (!controller.isClosed && hasUserSnap && (hasRolesSnap || fallbackFired)) {
          emitIfReady();
        }
      });
    }

    final userUnsub = fsListenDoc('Users/$uid', (String jsonStr) {
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      hasUserSnap = true;
      userExists = decoded['exists'] == true;
      userData = userExists && decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : null;
      emitIfReady();
    });

    final rolesUnsub = fsListenDoc('roles/$uid', (String jsonStr) {
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      hasRolesSnap = true;
      rolesData = decoded['exists'] == true && decoded['data'] is Map
          ? Map<String, dynamic>.from(decoded['data'] as Map)
          : null;
      emitIfReady();
    });

    controller.onCancel = () {
      fallbackTimer.cancel();
      userUnsub.callAsFunction();
      rolesUnsub.callAsFunction();
    };
    return controller.stream;
  }

  @override
  Future<void> updateProfile(String uid, Map<String, dynamic> data) async {
    final publicFields = [
      'username',
      'displayName',
      'displayNameLower',
      'bio',
      'photoUrl',
      'profileType',
      'isBusiness',
      'isOpenToPublic',
      'businessHours',
      'xHandle',
      'xHandleHidden',
      'instagramHandle',
      'instagramHandleHidden',
      'githubHandle',
      'githubHandleHidden',
      'wikipediaTitle',
      'wikipediaUrl',
      'wikipediaHidden',
      'updatedAt',
    ];
    final Map<String, dynamic> publicData = {};
    final Map<String, dynamic> privateData = {};
    data.forEach((key, value) {
      if (publicFields.contains(key)) {
        publicData[key] = value;
      } else {
        privateData[key] = value;
      }
    });
    if (publicData.containsKey('displayName') && publicData['displayName'] != null) {
      publicData['displayNameLower'] = publicData['displayName'].toString().trim().toLowerCase();
    }
    if (publicData.isNotEmpty) await fsSetDoc('profiles/$uid', jsonEncode(publicData), true);
    if (privateData.isNotEmpty) await fsSetDoc('Users/$uid', jsonEncode(privateData), true);
  }

  @override
  Stream<List<Map<String, dynamic>>> watchUserWorks(
    String uid, {
    bool includeDrafts = false,
  }) {
    final controller = StreamController<List<Map<String, dynamic>>>();
    if (uid.trim().isEmpty) {
      scheduleMicrotask(() {
        if (!controller.isClosed) controller.add(const []);
      });
      return controller.stream;
    }

    void handleSnapshot(String jsonStr) {
      try {
        final List decoded = jsonDecode(jsonStr);
        if (!controller.isClosed) {
          controller.add(decoded.map((d) {
            final data = restoreTimestamps(d['data'] as Map<String, dynamic>);
            data['id'] = d['id'];
            return data;
          }).toList());
        }
      } catch (e) {
        print('[watchUserWorks parse error] $e');
        if (!controller.isClosed) controller.add(const []);
      }
    }

    void handleError(String err) {
      print('[watchUserWorks query error] $err');
      if (!controller.isClosed) controller.add(const []);
    }

    final unsub = includeDrafts
        ? fsListenQuery(
            'fanzines',
            'editorId',
            '==',
            jsonEncode(uid),
            '',
            false,
            handleSnapshot,
            onError: handleError,
          )
        : fsListenQueryMulti(
            'fanzines',
            [
              {'field': 'editorId', 'op': '==', 'value': uid},
              {'field': 'isLive', 'op': '==', 'value': true},
            ],
            handleSnapshot,
            onError: handleError,
          );
    controller.onCancel = () {
      unsub.callAsFunction();
    };
    return controller.stream;
  }

  @override
  Stream<List<Map<String, dynamic>>> watchUserMentions(String uid) {
    final controller = StreamController<List<Map<String, dynamic>>>();

    if (uid.trim().isEmpty) {
      scheduleMicrotask(() {
        if (!controller.isClosed) controller.add(const []);
      });
      return controller.stream;
    }

    // Stream only live fanzines whose `mentionedUsers` array contains `user:$uid`
    final unsub = fsListenQueryMulti(
      'fanzines',
      [
        {'field': 'mentionedUsers', 'op': 'array-contains', 'value': 'user:$uid'},
        {'field': 'isLive', 'op': '==', 'value': true},
      ],
      (String jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr);
          final List<Map<String, dynamic>> filtered = [];

          for (var item in decoded) {
            final Map<String, dynamic> data =
                restoreTimestamps(item['data'] as Map<String, dynamic>?);
            data['id'] = item['id'];

            // GUARD: Only public/live fanzines are allowed to show up on the public profile page
            if (data['isLive'] != true) continue;

            filtered.add(data);
          }

          // Sort in descending order of publishing or creation timestamps
          filtered.sort((a, b) {
            final aT = a['publishedAt'] ?? a['creationDate'] ?? a['createdAt'] ?? 0;
            final bT = b['publishedAt'] ?? b['creationDate'] ?? b['createdAt'] ?? 0;
            return bT.toString().compareTo(aT.toString());
          });

          if (!controller.isClosed) {
            controller.add(filtered);
          }
        } catch (e) {
          print('[watchUserMentions parse error] $e');
          if (!controller.isClosed) {
            controller.add(const []);
          }
        }
      },
      onError: (String err) {
        print('[watchUserMentions query error] $err');
        if (!controller.isClosed) {
          controller.add(const []);
        }
      },
    );

    controller.onCancel = () {
      unsub.callAsFunction();
    };

    return controller.stream;
  }

  @override
  Future<String?> claimHandleForUser(String handle) async {
    try {
      await claimHandleWithFirebase(handle);
      return null;
    } catch (e) {
      return e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
    }
  }
}