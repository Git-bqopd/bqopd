import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../utils/web_firebase_interop.dart';
import '../../utils/web_utils.dart';
import '../../services/profile_search_service.dart';
import '../editor/modals/confirm_modal.dart';
import './settings_social_buttons_page.dart';

/// Unified utility to normalize handles consistently across settings, curator, and entities directory.
String normalizeHandle(String input) {
  return input
      .trim()
      .toLowerCase()
      .replaceAll(' ', '-')
      .replaceAll(RegExp(r'[^a-z0-9_-]'), '');
}

/// Settings tab on user profiles.
/// Regular users manage their own Managed Profiles here; Admin users also access
/// global shortcodes, capability permissions, and the live social buttons matrix.
class ProfileSettingsTab extends StatefulComponent {
  final UserAccount? viewerAccount;
  final String targetUserId;
  final bool isMe;
  final IUserRepository userRepository;
  final int initialSubTab;
  final String? initialSubTabName;
  final ValueChanged<int>? onSubTabChanged;
  final ValueChanged<String>? onSubTabChangedName;

  const ProfileSettingsTab({
    required this.viewerAccount,
    required this.targetUserId,
    required this.isMe,
    required this.userRepository,
    this.initialSubTab = 0,
    this.initialSubTabName,
    this.onSubTabChanged,
    this.onSubTabChangedName,
    super.key,
  });

  @override
  State<ProfileSettingsTab> createState() => _ProfileSettingsTabState();
}

class _ProfileSettingsTabState extends State<ProfileSettingsTab> {
  static const int _permissionsPageSize = 20;

  int _activeSubTab = 1; // 0: shortcodes (admin), 1: managed profiles, 2: permissions (admin), 3: social buttons (admin)

  // Create Managed Profile Inputs
  String _newManagedDisplayName = '';
  String _newManagedUsername = '';
  int _managedFormResetVersion = 0;
  bool _isCreatingManagedProfile = false;
  String? _managedProfileFeedback;
  bool _isManagedProfileError = false;

  // Active Dropdown Menu State for Managed Profiles
  String? _openMenuProfileId;

  // Deletion Modal State
  String? _pendingDeleteProfileId;
  String? _pendingDeleteProfileUsername;
  String? _pendingDeleteProfileDisplayName;

  // Global shortcode configurations
  String _loginZineShortcode = '';
  String _registerZineShortcode = '';
  bool _isSavingSettings = false;
  String? _settingsFeedback;
  bool _isSettingsError = false;

  // Real-time Managed profiles stream (bounded by `managers array-contains targetUserId`)
  List<Map<String, dynamic>> _managedProfiles = [];
  FirebaseSubscription? _managedSub;

  // Paginated Admin Permissions state (`limit(20)` + cursor stack + prefix filter)
  List<Map<String, dynamic>> _pagedUsers = [];
  final Map<String, Map<String, dynamic>> _userRolesMap = {};
  bool _loadingUsers = false;
  int _usersPageIndex = 0;
  bool _hasNextUsersPage = false;
  final List<String?> _usersPageCursors = [null]; // startAfter username cursor for each page
  String _adminUserSearchQuery = '';
  Timer? _adminSearchDebounce;

  // Notification feedbacks for operations
  String? _permissionFeedback;
  String? _permissionFeedbackUid;

  // Moderation reports state (Admin & Moderator)
  List<Map<String, dynamic>> _reports = [];
  bool _loadingReports = false;
  String? _reportsFeedback;

  bool get _isViewerAdmin => component.viewerAccount?.isAdmin ?? false;
  bool get _isViewerModerator => component.viewerAccount?.isModerator ?? false;
  bool get _isModOrAdmin => _isViewerAdmin || _isViewerModerator;

  List<Map<String, dynamic>> get _visibleManagedProfiles {
    if (_isViewerAdmin) return _managedProfiles;
    return _managedProfiles
        .where((p) =>
            p['isManaged'] == true && p['createdFromBusiness'] == true)
        .toList();
  }

  bool get _canSeeManagedProfilesTab =>
      _isViewerAdmin || _visibleManagedProfiles.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _resolveActiveSubTab();
    if (kIsWeb) {
      Future.microtask(() {
        if (mounted) {
          _listenToManagedProfiles();
          if (_isViewerAdmin) {
            _loadGlobalSettings();
          }
          if (_isModOrAdmin) {
            if (_activeSubTab == 2) {
              _loadUsersPage(pageIndex: 0);
            } else if (_activeSubTab == 5) {
              _loadReports();
            }
          }
        }
      });
    }
  }

  void _resolveActiveSubTab() {
    final String subName = (component.initialSubTabName ?? '').trim().toLowerCase();
    if (!_isModOrAdmin) {
      _activeSubTab = 1;
      return;
    }

    final int defaultModOrAdminTab =
        _isViewerAdmin ? (component.initialSubTab == 4 ? 1 : component.initialSubTab) : 2;

    if (subName.isNotEmpty) {
      switch (subName) {
        case 'shortcodes':
          _activeSubTab = _isViewerAdmin ? 0 : defaultModOrAdminTab;
          break;
        case 'managed_profiles':
        case 'managed-profiles':
        case 'managed':
          _activeSubTab = _canSeeManagedProfilesTab ? 1 : defaultModOrAdminTab;
          break;
        case 'permissions':
        case 'users':
          _activeSubTab = 2;
          break;
        case 'social_buttons':
        case 'social-buttons':
        case 'socials':
          _activeSubTab = _isViewerAdmin ? 3 : defaultModOrAdminTab;
          break;
        case 'reports':
        case 'moderation':
          _activeSubTab = 5;
          break;
        default:
          _activeSubTab = defaultModOrAdminTab;
      }
    } else {
      _activeSubTab = defaultModOrAdminTab;
    }
  }

  String _getSubTabName(int index) {
    switch (index) {
      case 0:
        return 'shortcodes';
      case 1:
        return 'managed_profiles';
      case 2:
        return 'permissions';
      case 3:
        return 'social_buttons';
      case 5:
        return 'reports';
      default:
        return 'managed_profiles';
    }
  }

  void _selectSubTab(int index) {
    final bool allowed = (index == 1 && _canSeeManagedProfilesTab) ||
        (index == 2 && _isModOrAdmin) ||
        (index == 5 && _isModOrAdmin) ||
        ((index == 0 || index == 3) && _isViewerAdmin);
    if (!allowed) return;
    setState(() => _activeSubTab = index);
    if (index == 2 && _isModOrAdmin && _pagedUsers.isEmpty && !_loadingUsers) {
      _loadUsersPage(pageIndex: 0);
    }
    if (index == 5 && _isModOrAdmin && _reports.isEmpty && !_loadingReports) {
      _loadReports();
    }
    if (component.onSubTabChanged != null) {
      component.onSubTabChanged!(index);
    }
    if (component.onSubTabChangedName != null) {
      component.onSubTabChangedName!(_getSubTabName(index));
    }
  }

  @override
  void didUpdateComponent(ProfileSettingsTab oldComponent) {
    super.didUpdateComponent(oldComponent);
    final bool wasAdmin = oldComponent.viewerAccount?.isAdmin ?? false;
    final bool wasModOrAdmin = wasAdmin || (oldComponent.viewerAccount?.isModerator ?? false);
    final bool isAdminNow = _isViewerAdmin;
    final bool isModOrAdminNow = _isModOrAdmin;

    if (oldComponent.initialSubTab != component.initialSubTab ||
        oldComponent.initialSubTabName != component.initialSubTabName ||
        wasModOrAdmin != isModOrAdminNow) {
      _resolveActiveSubTab();
    }

    if (kIsWeb) {
      if (oldComponent.targetUserId != component.targetUserId) {
        _listenToManagedProfiles();
      }
      if (!wasAdmin && isAdminNow) {
        _loadGlobalSettings();
      }
      if (!wasModOrAdmin && isModOrAdminNow) {
        if (_activeSubTab == 2) {
          _loadUsersPage(pageIndex: 0);
        } else if (_activeSubTab == 5) {
          _loadReports();
        }
      }
    }
  }

  @override
  void dispose() {
    _managedSub?.callAsFunction();
    _adminSearchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadGlobalSettings() async {
    try {
      final res = await fsGetDoc('app_settings/main_settings');
      if (!mounted) return;
      final doc = jsonDecode(res);
      if (doc['exists'] == true) {
        if (!mounted) return;
        setState(() {
          _loginZineShortcode = doc['data']['login_zine_shortcode'] ?? '';
          _registerZineShortcode = doc['data']['register_zine_shortcode'] ?? '';
        });
      }
    } catch (e) {
      print("Error loading global settings: $e");
    }
  }

  void _listenToManagedProfiles() {
    _managedSub?.callAsFunction();
    _managedSub = null;
    if (component.targetUserId.trim().isEmpty) {
      setState(() => _managedProfiles = []);
      return;
    }

    // Stream only profiles managed by `component.targetUserId`
    _managedSub = fsListenQuery(
      'profiles',
      'managers',
      'array-contains',
      jsonEncode(component.targetUserId),
      '',
      false,
          (String jsonStr) {
        try {
          final List decoded = jsonDecode(jsonStr);
          final Map<String, Map<String, dynamic>> uniqueProfiles = {};
          for (var d in decoded) {
            final data = d['data'] as Map<String, dynamic>? ?? {};
            final String id = d['id'] as String? ?? '';
            if (id.isEmpty) continue;
            data['id'] = id;
            final String username =
            (data['username'] ?? '').toString().trim().toLowerCase();
            final String key = username.isNotEmpty ? username : id;
            if (!uniqueProfiles.containsKey(key)) {
              uniqueProfiles[key] = data;
            }
          }
          final profiles = uniqueProfiles.values.toList();
          if (mounted) {
            setState(() {
              _managedProfiles = profiles;
              if (!_isViewerAdmin &&
                  _activeSubTab == 1 &&
                  _visibleManagedProfiles.isEmpty &&
                  _isViewerModerator) {
                _activeSubTab = 2;
                if (_pagedUsers.isEmpty && !_loadingUsers) {
                  _loadUsersPage(pageIndex: 0);
                }
              }
            });
          }
        } catch (e) {
          print("Error parsing managed profiles: $e");
        }
      },
    );
  }

  /// Fetches a single page (`_permissionsPageSize` = 20) of non-managed user profiles
  /// using cursor pagination (`orderBy('username')` + `startAfter`), and hydrates
  /// only those 20 users' `roles/{uid}` documents.
  Future<void> _loadUsersPage({required int pageIndex}) async {
    if (!kIsWeb || !_isModOrAdmin) return;
    setState(() => _loadingUsers = true);

    try {
      final cleanQuery = _adminUserSearchQuery.trim().toLowerCase().replaceAll(RegExp(r'^@+'), '');
      List<Map<String, dynamic>> rawUsers = [];
      bool hasNext = false;

      if (cleanQuery.isNotEmpty) {
        final searchMatches = await ProfileSearchService.searchPrefix(
          cleanQuery,
          limit: _permissionsPageSize,
        );
        rawUsers = searchMatches
            .where((u) => u['isManaged'] != true)
            .toList();
        hasNext = false;
      } else {
        final String? cursor = (pageIndex >= 0 && pageIndex < _usersPageCursors.length)
            ? _usersPageCursors[pageIndex]
            : null;

        // Fetch one extra document (`limit + 1`) to know if a next page exists
        final resStr = await fsQueryPaged(
          'profiles',
          field: 'isManaged',
          op: '==',
          valueJson: 'false',
          orderBy: 'username',
          desc: false,
          startAfterJson: cursor != null ? jsonEncode(cursor) : null,
          limit: _permissionsPageSize + 1,
        );
        final List decoded = jsonDecode(resStr) as List;
        final mapped = decoded.map((d) {
          final rawData = d['data'];
          final Map<String, dynamic> data =
          rawData is Map ? Map<String, dynamic>.from(rawData) : {};
          final id = (d['id'] ?? data['uid'] ?? '').toString();
          data['id'] = id;
          data['uid'] = id;
          return data;
        }).toList();

        if (mapped.length > _permissionsPageSize) {
          hasNext = true;
          rawUsers = mapped.sublist(0, _permissionsPageSize);
        } else {
          hasNext = false;
          rawUsers = mapped;
        }

        if (rawUsers.isNotEmpty) {
          final lastUsername = (rawUsers.last['username'] ?? '').toString();
          if (lastUsername.isNotEmpty) {
            if (_usersPageCursors.length <= pageIndex + 1) {
              _usersPageCursors.add(lastUsername);
            } else {
              _usersPageCursors[pageIndex + 1] = lastUsername;
            }
          }
        }
      }

      // Fetch `roles/{uid}` only for the visible users on this page
      await Future.wait(
        rawUsers.map((u) async {
          final uid = (u['uid'] ?? u['id'] ?? '').toString();
          if (uid.isEmpty || _userRolesMap.containsKey(uid)) return;
          try {
            final roleRes = await fsGetDoc('roles/$uid');
            final roleDoc = jsonDecode(roleRes) as Map<String, dynamic>;
            if (roleDoc['exists'] == true && roleDoc['data'] is Map) {
              _userRolesMap[uid] =
              Map<String, dynamic>.from(roleDoc['data'] as Map);
            } else {
              _userRolesMap[uid] = <String, dynamic>{};
            }
          } catch (_) {
            _userRolesMap[uid] = <String, dynamic>{};
          }
        }),
      );

      if (mounted) {
        setState(() {
          _pagedUsers = rawUsers;
          _usersPageIndex = pageIndex;
          _hasNextUsersPage = hasNext;
          _loadingUsers = false;
        });
      }
    } catch (e) {
      print("Error loading paginated users: $e");
      if (mounted) setState(() => _loadingUsers = false);
    }
  }

  void _onAdminUserSearchChanged(String val) {
    setState(() {
      _adminUserSearchQuery = val;
      _usersPageIndex = 0;
      _usersPageCursors
        ..clear()
        ..add(null);
    });
    _adminSearchDebounce?.cancel();
    _adminSearchDebounce = Timer(const Duration(milliseconds: 240), () {
      if (mounted) {
        _loadUsersPage(pageIndex: 0);
      }
    });
  }

  Future<void> _saveGlobalSettings() async {
    if (!mounted) return;
    setState(() {
      _isSavingSettings = true;
      _settingsFeedback = "Saving global settings...";
      _isSettingsError = false;
    });
    try {
      await fsSetDoc('app_settings/main_settings', jsonEncode({
        'login_zine_shortcode': _loginZineShortcode.trim(),
        'register_zine_shortcode': _registerZineShortcode.trim()
      }), true);
      if (!mounted) return;
      setState(() {
        _settingsFeedback = 'Global settings updated successfully!';
        _isSettingsError = false;
      });
    } catch (e) {
      print("Error saving global settings: $e");
      if (!mounted) return;
      setState(() {
        _settingsFeedback = 'Failed to save settings: ${e.toString()}';
        _isSettingsError = true;
      });
    }
    if (mounted) {
      setState(() => _isSavingSettings = false);
    }
  }

  String _randomSuffix([int length = 5]) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  Future<void> _createManagedProfile() async {
    if (!_isViewerAdmin) return;
    final String cleanDisplayName = _newManagedDisplayName.trim();
    final String baseHandle = HandleValidator.normalize(
      _newManagedUsername.replaceAll(' ', '-'),
    );
    if (cleanDisplayName.isEmpty) {
      setState(() {
        _managedProfileFeedback = "Display Name and Username / Handle are required.";
        _isManagedProfileError = true;
      });
      return;
    }
    final String? handleError = HandleValidator.validate(baseHandle);
    if (handleError != null) {
      setState(() {
        _managedProfileFeedback = handleError;
        _isManagedProfileError = true;
      });
      return;
    }
    setState(() {
      _isCreatingManagedProfile = true;
      _managedProfileFeedback = "Generating managed profile identity...";
      _isManagedProfileError = false;
    });
    try {
      final checks = await Future.wait([
        fsGetDoc('usernames/$baseHandle'),
        fsGetDoc('shortcodes/${baseHandle.toUpperCase()}'),
        fsGetDoc('shortcodes/$baseHandle'),
      ]);
      final userDoc = jsonDecode(checks[0]);
      final upperShortDoc = jsonDecode(checks[1]);
      final lowerShortDoc = jsonDecode(checks[2]);
      if (userDoc['exists'] == true ||
          upperShortDoc['exists'] == true ||
          lowerShortDoc['exists'] == true) {
        throw Exception('Username @$baseHandle is already taken.');
      }

      final String uniqueId =
          'managed_${DateTime.now().millisecondsSinceEpoch}_${_randomSuffix()}';
      final publicData = {
        'uid': uniqueId,
        'username': baseHandle,
        'displayName': cleanDisplayName,
        'displayNameLower': cleanDisplayName.toLowerCase(),
        'bio': '',
        'photoUrl': '',
        'isManaged': true,
        'isCurator': false,
        'isAdmin': false,
        'managers': [component.targetUserId],
        'followerCount': 0,
        'followingCount': 0,
        'updatedAt': WebFieldValue.serverTimestamp()
      };
      await fsBatchCommit(jsonEncode([
        {
          'op': 'set',
          'path': 'profiles/$uniqueId',
          'data': publicData,
          'merge': true,
        },
        {
          'op': 'set',
          'path': 'usernames/$baseHandle',
          'data': {
            'uid': uniqueId,
            'isManaged': true,
            'createdAt': WebFieldValue.serverTimestamp(),
          },
          'merge': true,
        },
        {
          'op': 'set',
          'path': 'shortcodes/${baseHandle.toUpperCase()}',
          'data': {
            'type': 'user',
            'contentId': uniqueId,
            'displayCode': baseHandle,
            'createdAt': WebFieldValue.serverTimestamp(),
          },
          'merge': true,
        },
      ]));
      if (!mounted) return;
      setState(() {
        _newManagedDisplayName = '';
        _newManagedUsername = '';
        _managedFormResetVersion++;
        _isCreatingManagedProfile = false;
        _managedProfileFeedback = "Managed profile @$baseHandle initialized successfully!";
        _isManagedProfileError = false;
      });
    } catch (e) {
      print("Error creating managed profile: $e");
      if (!mounted) return;
      setState(() {
        _isCreatingManagedProfile = false;
        _managedProfileFeedback = "Failed to initialize: ${e.toString().replaceAll('Exception:', '').trim()}";
        _isManagedProfileError = true;
      });
    }
  }

  Future<void> _deleteManagedProfile(String id, String username) async {
    if (!mounted || !_isViewerAdmin) return;
    setState(() {
      _managedProfileFeedback = "Deleting managed profile @$username...";
      _isManagedProfileError = false;
    });
    try {
      final cleanUsername = username.trim().toLowerCase();
      final profileDocId = id.isNotEmpty ? id : cleanUsername;
      final List<Future<void>> deletions = [
        fsDeleteDoc('profiles/$profileDocId'),
      ];
      if (cleanUsername.isNotEmpty) {
        deletions.add(fsDeleteDoc('usernames/$cleanUsername'));
        deletions.add(fsDeleteDoc('shortcodes/${cleanUsername.toUpperCase()}'));
      }
      await Future.wait(deletions);
      if (!mounted) return;
      setState(() {
        _managedProfileFeedback = "Managed profile @$username deleted successfully.";
        _isManagedProfileError = false;
      });
    } catch (e) {
      print("[SETTINGS TAB] Error deleting managed profile: $e");
      if (!mounted) return;
      setState(() {
        _managedProfileFeedback = "Failed to delete: ${e.toString()}";
        _isManagedProfileError = true;
      });
    }
  }

  Future<void> _updateUserPermission(String uid, String roleKey) async {
    if (!mounted || !_isViewerAdmin) return;
    setState(() {
      _permissionFeedbackUid = uid;
      _permissionFeedback = "Updating access levels via Auth Custom Claims...";
    });
    try {
      final existingRoles = Map<String, dynamic>.from(_userRolesMap[uid] ?? {});
      final bool currentVal = existingRoles[roleKey] == true;
      final rolesPayload = <String, bool>{
        'admin': existingRoles['admin'] == true,
        'moderator': existingRoles['moderator'] == true,
        'curator': existingRoles['curator'] == true,
        'terminalGM': existingRoles['terminalGM'] == true,
      };
      rolesPayload[roleKey] = !currentVal;

      // Optimistically update _userRolesMap immediately so the UI chip toggles instantly
      setState(() {
        final updated = Map<String, dynamic>.from(existingRoles);
        updated[roleKey] = !currentVal;
        _userRolesMap[uid] = updated;
      });

      // Call the privileged set_user_roles Cloud Function (updates Custom Claims + roles mirror + audit log)
      await callSetUserRoles(uid, rolesPayload);

      if (!mounted) return;
      setState(() {
        _permissionFeedback = "Capability '$roleKey' ${!currentVal ? 'granted' : 'revoked'}!";
      });
    } catch (e) {
      if (!mounted) return;
      // Revert optimistic update on failure
      setState(() {
        final existingRoles = Map<String, dynamic>.from(_userRolesMap[uid] ?? {});
        existingRoles[roleKey] = !(existingRoles[roleKey] == true);
        _userRolesMap[uid] = existingRoles;
        _permissionFeedback = "Update failed: ${e.toString()}";
      });
    }
  }

  Future<void> _toggleUserBan(
    String uid,
    bool currentlyBanned, {
    String? reason,
  }) async {
    if (!mounted || !_isModOrAdmin || uid.isEmpty) return;
    final bool nextDisabled = !currentlyBanned;
    setState(() {
      _permissionFeedbackUid = uid;
      _permissionFeedback = nextDisabled
          ? "Disabling account & revoking sessions..."
          : "Re-enabling account...";
    });
    try {
      await callSetUserDisabledStatus(uid, nextDisabled, reason: reason);
      if (!mounted) return;
      setState(() {
        final existing = Map<String, dynamic>.from(_userRolesMap[uid] ?? {});
        existing['isBanned'] = nextDisabled;
        _userRolesMap[uid] = existing;
        _permissionFeedback = nextDisabled
            ? "Account disabled (banned)."
            : "Account re-enabled.";
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _permissionFeedback = "Moderation action failed: ${e.toString()}";
      });
    }
  }

  Future<void> _loadReports() async {
    if (!kIsWeb || !_isModOrAdmin) return;
    setState(() {
      _loadingReports = true;
      _reportsFeedback = null;
    });
    try {
      final resStr = await fsQueryLimit(
        'reports',
        null,
        null,
        null,
        'createdAt',
        true,
        50,
      );
      final List decoded = jsonDecode(resStr) as List;
      final list = decoded.map((d) {
        final rawData = d['data'];
        final Map<String, dynamic> data =
            rawData is Map ? Map<String, dynamic>.from(rawData) : {};
        data['id'] = (d['id'] ?? '').toString();
        return data;
      }).toList();
      if (!mounted) return;
      setState(() {
        _reports = list;
        _loadingReports = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingReports = false;
        _reportsFeedback = 'Failed to load reports: $e';
      });
    }
  }

  Future<void> _updateReportStatus(String reportId, String status) async {
    if (!kIsWeb || !_isModOrAdmin || reportId.isEmpty) return;
    try {
      await fsUpdateDoc(
        'reports/$reportId',
        jsonEncode({
          'status': status,
          'reviewedBy': getCurrentUserId() ?? '',
          'reviewedAt': WebFieldValue.serverTimestamp(),
        }),
      );
      if (!mounted) return;
      setState(() {
        for (final r in _reports) {
          if (r['id'] == reportId) {
            r['status'] = status;
          }
        }
        _reportsFeedback = 'Report marked $status.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _reportsFeedback = 'Could not update report: $e';
      });
    }
  }

  Component _buildManagedProfilesSettingsView() {
    final visibleProfiles = _visibleManagedProfiles;
    return div(
      [
        if (_isViewerAdmin)
          div(
            [
              h3([Component.text("Create Managed Identity (Human or Estate)")], classes: 'font-bold text-sm text-black', attributes: const {'style': 'margin-top: 0;'}),
              p([Component.text("Initialize dedicated gallery portfolios representing historical creators or archives you manage.")], classes: 'text-xs text-gray italic mb-2', attributes: const {'style': 'margin: 0 0 8px 0;'}),
              div(
                classes: 'flex-col gap-3 w-full',
                attributes: const {'style': 'display: flex; flex-direction: column; gap: 12px; width: 100%; box-sizing: border-box;'},
                [
                  div([
                    span(
                      [Component.text('Display Name')],
                      classes: 'text-xs font-bold text-gray-600 block mb-1',
                    ),
                    input(
                      key: ValueKey('new-managed-display-name-$_managedFormResetVersion'),
                      attributes: {
                        'type': 'text',
                        'placeholder': 'Jane Doe',
                        'value': _newManagedDisplayName,
                        'style': 'margin-bottom: 0; background: white;',
                      },
                      events: {
                        'input': (e) => setState(() => _newManagedDisplayName = getInputValue(e)),
                      },
                    ),
                  ]),
                  div([
                    span(
                      [Component.text('Username / Handle')],
                      classes: 'text-xs font-bold text-gray-600 block mb-1',
                    ),
                    input(
                      key: ValueKey('new-managed-username-$_managedFormResetVersion'),
                      attributes: {
                        'type': 'text',
                        'placeholder': 'janedoe',
                        'value': _newManagedUsername,
                        'style': 'margin-bottom: 0; background: white;',
                      },
                      events: {
                        'input': (e) => setState(() => _newManagedUsername = getInputValue(e)),
                      },
                    ),
                  ]),
                ],
              ),
              if (_managedProfileFeedback != null)
                p([Component.text(_managedProfileFeedback!)], attributes: {
                  'style': 'font-size: 12px; font-weight: bold; margin: 4px 0; color: ${_isManagedProfileError ? "#ef4444" : "#16a34a"}'
                }),
              button(
                [Component.text(_isCreatingManagedProfile ? "initializing..." : "create profile")],
                classes: 'btn-primary nav-pill',
                attributes: _isCreatingManagedProfile
                    ? const {'disabled': 'true', 'style': 'height: 36px; display: inline-flex; align-items: center; justify-content: center; width: 180px;'}
                    : const {'style': 'height: 36px; display: inline-flex; align-items: center; justify-content: center; width: 180px; background-color: #6750A4; color: white; border-radius: 18px; border: none; font-weight: bold; cursor: pointer;'},
                events: {'click': (e) => _createManagedProfile()},
              )
            ],
            attributes: const {'style': 'border: 1px dashed #ccc; padding: 20px; border-radius: 8px; background-color: #fcfcfc; display: flex; flex-direction: column; gap: 12px; width: 100%; box-sizing: border-box;'},
          ),
        if (visibleProfiles.isNotEmpty) ...[
          if (_isViewerAdmin)
            div([], attributes: const {'style': 'height: 24px;'}),
          h3(
            [
              Component.text(_isViewerAdmin
                  ? "PROFILES CURRENTLY UNDER YOUR MANAGEMENT"
                  : "BUSINESS MANAGED PROFILE")
            ],
            classes: 'font-bold text-xs text-gray mt-4',
            attributes: const {'style': 'margin-top: 0; margin-bottom: 8px;'},
          ),
          div(
            [
              for (var p in visibleProfiles)
                _buildManagedProfileCard(p)
            ],
            attributes: const {'style': 'display: grid; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr)); gap: 12px; width: 100%; box-sizing: border-box;'},
          )
        ] else if (!_isViewerAdmin)
          p(
            [Component.text("No business managed profile created yet.")],
            classes: 'text-sm text-gray italic',
            attributes: const {'style': 'margin: 0;'},
          ),
      ],
      classes: 'bg-white rounded-lg p-6 shadow-sm flex-col gap-6',
      attributes: const {'style': 'display: flex; flex-direction: column; gap: 24px; padding: 24px; background: white; box-sizing: border-box;'},
    );
  }

  Component _buildManagedProfileCard(Map<String, dynamic> p) {
    final String profileDocId = (p['uid'] ?? p['id'] ?? '').toString();
    final String username = (p['username'] ?? '').toString();
    final String displayName = (p['displayName'] ?? username).toString();
    final bool isMenuOpen = _openMenuProfileId == profileDocId;

    final String cleanUsername = username.trim().toLowerCase();
    final String editPath = cleanUsername.isNotEmpty
        ? '/@$cleanUsername/edit-info'
        : '/edit-info?userId=$profileDocId';

    return div(
      attributes: const {
        'style': 'position: relative; display: flex; flex-direction: column; border: 1px solid #eee; border-radius: 6px; background-color: #f9f9f9; box-sizing: border-box;'
      },
      [
        a(
          [
            span([Component.text(displayName)], attributes: const {'style': 'font-size: 13px; font-weight: bold; color: black; max-width: 130px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; display: block;'}),
            span([Component.text('@$username')], attributes: const {'style': 'font-size: 11px; color: #666; margin-top: 4px; max-width: 130px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; display: block;'}),
          ],
          href: '/@$username',
          classes: 'hover:bg-gray-100 transition-all flex-1',
          attributes: const {
            'style': 'display: flex; flex-direction: column; padding: 14px 12px; text-decoration: none; border-radius: 6px;'
          },
        ),
        if (!_isViewerAdmin)
          div(
            attributes: const {
              'style': 'position: absolute; top: 8px; right: 8px; z-index: 10;'
            },
            [
              a(
                [
                  span(
                    classes: 'material-symbols-outlined',
                    attributes: const {'style': 'font-size: 16px; color: #4b5563; margin-right: 4px;'},
                    [Component.text('edit_note')],
                  ),
                  Component.text('edit'),
                ],
                href: editPath,
                attributes: const {
                  'title': 'Edit Business Profile',
                  'style': 'display: inline-flex; align-items: center; padding: 4px 8px; font-size: 11px; font-weight: 600; color: #374151; background: white; border: 1px solid #d1d5db; border-radius: 4px; text-decoration: none;',
                },
                events: {
                  'click': (dynamic e) {
                    try {
                      e.preventDefault();
                      e.stopPropagation();
                    } catch (_) {}
                    Router.of(context).push(editPath);
                  }
                },
              ),
            ],
          )
        else
          div(
            attributes: const {
              'style': 'position: absolute; top: 8px; right: 8px; z-index: 10;'
            },
            [
              button(
                [
                  span(
                    classes: 'material-symbols-outlined',
                    attributes: const {'style': 'font-size: 20px; color: #666;'},
                    [Component.text('more_vert')],
                  ),
                ],
                attributes: const {
                  'type': 'button',
                  'title': 'Options',
                  'style': 'border: none; background: transparent; border-radius: 50%; width: 28px; height: 28px; display: flex; align-items: center; justify-content: center; cursor: pointer; color: #555; transition: background 0.15s; padding: 0;',
                },
                events: {
                  'click': (dynamic e) {
                    try {
                      e.preventDefault();
                      e.stopPropagation();
                    } catch (_) {}
                    setState(() {
                      _openMenuProfileId = isMenuOpen ? null : profileDocId;
                    });
                  }
                },
              ),
              if (isMenuOpen) ...[
                div(
                  attributes: const {
                    'style': 'position: fixed; top: 0; left: 0; right: 0; bottom: 0; z-index: 99;',
                  },
                  events: {
                    'click': (dynamic e) {
                      try {
                        e.preventDefault();
                        e.stopPropagation();
                      } catch (_) {}
                      setState(() => _openMenuProfileId = null);
                    }
                  },
                  [],
                ),
                div(
                  classes: 'three-dot-dropdown-menu',
                  attributes: const {
                    'style': 'position: absolute; right: 0; top: calc(100% + 4px); background: white; border: 1px solid #e5e7eb; border-radius: 6px; box-shadow: 0 4px 12px rgba(0,0,0,0.15); z-index: 100; min-width: 125px; overflow: hidden; display: flex; flex-direction: column;',
                  },
                  [
                    a(
                      [
                        span(
                          classes: 'material-symbols-outlined',
                          attributes: const {'style': 'font-size: 16px; color: #4b5563; margin-right: 6px;'},
                          [Component.text('edit_note')],
                        ),
                        Component.text('edit info'),
                      ],
                      href: editPath,
                      attributes: const {
                        'style': 'padding: 8px 12px; font-size: 12px; font-weight: 500; color: #374151; display: flex; align-items: center; text-decoration: none; transition: background 0.15s;',
                      },
                      events: {
                        'click': (dynamic e) {
                          try {
                            e.preventDefault();
                            e.stopPropagation();
                          } catch (_) {}
                          setState(() => _openMenuProfileId = null);
                          Router.of(context).push(editPath);
                        }
                      },
                    ),
                    div(attributes: const {'style': 'height: 1px; background-color: #f3f4f6; margin: 0;'}, []),
                    button(
                      [
                        span(
                          classes: 'material-symbols-outlined',
                          attributes: const {'style': 'font-size: 16px; color: #ef4444; margin-right: 6px;'},
                          [Component.text('delete')],
                        ),
                        Component.text('delete'),
                      ],
                      attributes: const {
                        'type': 'button',
                        'style': 'background: transparent; border: none; cursor: pointer; padding: 8px 12px; display: flex; align-items: center; width: 100%; text-align: left; font-size: 12px; font-weight: bold; color: #ef4444; transition: background 0.15s;',
                      },
                      events: {
                        'click': (dynamic e) {
                          try {
                            e.preventDefault();
                            e.stopPropagation();
                          } catch (_) {}
                          setState(() {
                            _openMenuProfileId = null;
                            _pendingDeleteProfileId = profileDocId;
                            _pendingDeleteProfileUsername = username;
                            _pendingDeleteProfileDisplayName = displayName;
                          });
                        }
                      },
                    ),
                  ],
                ),
              ],
            ],
          ),
      ],
    );
  }

  Component _buildShortcodesSettingsView() {
    return div(
      [
        h2([Component.text("GLOBAL CONGESTION ROUTING SHORTCODES")], classes: 'font-bold text-sm text-gray mb-4', attributes: const {'style': 'margin-top: 0;'}),
        p([Component.text("Configure the default shortcode bindings representing the Global 'Book of the Week' presented to guests on sign in or registration workflows.")], classes: 'text-xs text-gray italic leading-relaxed', attributes: const {'style': 'margin: 0;'}),
        div([], attributes: const {'style': 'height: 12px;'}),
        div(
          [
            span([Component.text("LOGIN STICKER SHORTCODE")], classes: 'text-xs font-bold text-gray', attributes: const {'style': 'margin-bottom: 6px;'}),
            input(attributes: {'value': _loginZineShortcode, 'style': 'margin-bottom: 0; background: white;'}, events: {'input': (e) => _loginZineShortcode = getInputValue(e)}),
          ],
          classes: 'flex-col gap-2',
          attributes: const {'style': 'display: flex; flex-direction: column; gap: 8px;'},
        ),
        div(
          [
            span([Component.text("REGISTRATION STICKER SHORTCODE")], classes: 'text-xs font-bold text-gray', attributes: const {'style': 'margin-bottom: 6px;'}),
            input(attributes: {'value': _registerZineShortcode, 'style': 'margin-bottom: 0; background: white;'}, events: {'input': (e) => _registerZineShortcode = getInputValue(e)}),
          ],
          classes: 'flex-col gap-2',
          attributes: const {'style': 'display: flex; flex-direction: column; gap: 8px;'},
        ),
        div([], attributes: const {'style': 'height: 12px;'}),
        if (_settingsFeedback != null)
          p([Component.text(_settingsFeedback!)], attributes: {
            'style': 'font-size: 12px; font-weight: bold; margin: 4px 0; color: ${_isSettingsError ? "#ef4444" : "#16a34a"}'
          }),
        button(
          [Component.text(_isSavingSettings ? "saving..." : "save settings")],
          classes: 'btn-primary nav-pill',
          attributes: _isSavingSettings
              ? const {'disabled': 'true', 'style': 'height: 38px; display: inline-flex; align-items: center; justify-content: center; width: 160px;'}
              : const {'style': 'height: 38px; display: inline-flex; align-items: center; justify-content: center; width: 160px; background-color: #6750A4; color: white; border-radius: 19px; border: none; font-weight: bold; cursor: pointer;'},
          events: {'click': (e) => _saveGlobalSettings()},
        )
      ],
      classes: 'bg-white rounded-lg p-6 shadow-sm flex-col gap-4',
      attributes: const {'style': 'display: flex; flex-direction: column; gap: 16px; padding: 24px; background: white; box-sizing: border-box;'},
    );
  }

  Component _buildPermissionsSettingsView() {
    final bool isSearching = _adminUserSearchQuery.trim().isNotEmpty;

    return div(
      [
        div(
          attributes: const {
            'style':
            'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px;'
          },
          [
            h2(
              [Component.text("SYSTEM LEVEL ROLES & ACCESS GRANTS")],
              classes: 'font-bold text-sm text-gray mb-0',
              attributes: const {'style': 'margin: 0;'},
            ),
            if (!isSearching)
              span(
                [Component.text('Page ${_usersPageIndex + 1} (${_pagedUsers.length} users)')],
                attributes: const {'style': 'font-size: 11px; color: #888;'},
              ),
          ],
        ),
        input(
          attributes: {
            'type': 'text',
            'placeholder': 'filter users by @handle or display name...',
            'value': _adminUserSearchQuery,
            'style':
            'width: 100%; padding: 8px 12px; border: 1px solid #ccc; border-radius: 6px; font-size: 12px; background: white; box-sizing: border-box; margin: 0;',
          },
          events: {
            'input': (e) => _onAdminUserSearchChanged(getInputValue(e)),
          },
        ),
        if (_permissionFeedback != null)
          p([Component.text(_permissionFeedback!)], attributes: const {
            'style': 'font-size: 12px; font-weight: bold; color: #6750A4; margin: 0;'
          }),
        if (_loadingUsers)
          div(
            [p([Component.text('Loading system accounts...')])],
            classes: 'p-12 text-center text-gray italic text-sm',
          )
        else if (_pagedUsers.isEmpty)
          div(
            [p([Component.text('No matching users found.')], classes: 'text-sm text-gray italic')],
            classes: 'p-12 text-center',
          )
        else ...[
            for (var u in _pagedUsers) _buildUserPermissionManagerRow(u),
            if (!isSearching)
              div(
                attributes: const {
                  'style':
                  'display: flex; justify-content: space-between; align-items: center; padding-top: 12px; border-top: 1px solid #f0f0f0;'
                },
                [
                  button(
                    [Component.text('← previous')],
                    classes: 'profile-btn',
                    attributes: {
                      'type': 'button',
                      'style':
                      'padding: 6px 14px; font-size: 11px; font-weight: bold; border: 1px solid #ccc; background: white; cursor: ${_usersPageIndex > 0 ? "pointer" : "default"}; opacity: ${_usersPageIndex > 0 ? "1" : "0.4"};',
                      if (_usersPageIndex == 0) 'disabled': 'true',
                    },
                    events: {
                      'click': (e) {
                        if (_usersPageIndex > 0) {
                          _loadUsersPage(pageIndex: _usersPageIndex - 1);
                        }
                      }
                    },
                  ),
                  span(
                    [Component.text('page ${_usersPageIndex + 1}')],
                    attributes: const {'style': 'font-size: 11px; color: #666; font-weight: bold;'},
                  ),
                  button(
                    [Component.text('next →')],
                    classes: 'profile-btn',
                    attributes: {
                      'type': 'button',
                      'style':
                      'padding: 6px 14px; font-size: 11px; font-weight: bold; border: 1px solid #ccc; background: white; cursor: ${_hasNextUsersPage ? "pointer" : "default"}; opacity: ${_hasNextUsersPage ? "1" : "0.4"};',
                      if (!_hasNextUsersPage) 'disabled': 'true',
                    },
                    events: {
                      'click': (e) {
                        if (_hasNextUsersPage) {
                          _loadUsersPage(pageIndex: _usersPageIndex + 1);
                        }
                      }
                    },
                  ),
                ],
              ),
          ],
      ],
      classes: 'bg-white rounded-lg p-6 shadow-sm flex-col gap-4',
      attributes: const {'style': 'display: flex; flex-direction: column; gap: 16px; padding: 24px; background: white; box-sizing: border-box;'},
    );
  }

  Component _buildUserPermissionManagerRow(Map<String, dynamic> u) {
    final String uid = u['uid'] ?? u['id'] ?? '';
    final String displayName = (u['displayName'] ?? '').toString().trim();
    final String username = (u['username'] ?? '').toString().trim();
    final String email = (u['email'] ?? '').toString().trim();
    final String primaryTitle = username.isNotEmpty
        ? '@$username${displayName.isNotEmpty && displayName != username ? " ($displayName)" : ""}'
        : (displayName.isNotEmpty ? displayName : (email.isNotEmpty ? email : 'User'));
    final String subTitle = email.isNotEmpty ? "$email | UID: $uid" : "UID: $uid";
    final Map<String, dynamic> roles = _userRolesMap[uid] ?? {};
    final bool isUserActiveInPerm = _permissionFeedbackUid == uid;
    final bool isBanned = roles['isBanned'] == true;
    final bool isTargetAdmin = roles['admin'] == true;
    final bool canModerateTarget =
        uid.isNotEmpty &&
        uid != getCurrentUserId() &&
        (_isViewerAdmin || !isTargetAdmin);

    return div(
      [
        div(
          [
            div(
              attributes: const {'style': 'display: flex; align-items: center; gap: 6px; flex-wrap: wrap;'},
              [
                span([Component.text(primaryTitle)], attributes: const {'style': 'font-size: 13px; font-weight: bold; color: black;'}),
                if (isBanned)
                  span(
                    [Component.text('BANNED')],
                    attributes: const {
                      'style': 'font-size: 9px; font-weight: 800; padding: 2px 6px; border-radius: 4px; background: #fee2e2; color: #b91c1c;'
                    },
                  ),
              ],
            ),
            span([Component.text(subTitle)], attributes: const {'style': 'font-size: 10px; color: #888; font-family: monospace;'}),
            if (isUserActiveInPerm && _permissionFeedback != null)
              span([Component.text(_permissionFeedback!)], attributes: const {'style': 'font-size: 11px; font-weight: bold; color: #6750A4; margin-top: 2px;'}),
          ],
          classes: 'flex-col gap-1',
          attributes: const {'style': 'display: flex; flex-direction: column; gap: 4px;'},
        ),
        div(
          [
            if (_isViewerAdmin) ...[
              _buildRoleBadgeSelector(uid, "admin", roles['admin'] == true),
              _buildRoleBadgeSelector(uid, "moderator", roles['moderator'] == true),
              _buildRoleBadgeSelector(uid, "curator", roles['curator'] == true),
              _buildRoleBadgeSelector(uid, "terminalGM", roles['terminalGM'] == true),
            ],
            if (canModerateTarget)
              button(
                [Component.text(isBanned ? 'unban' : 'ban')],
                attributes: {
                  'type': 'button',
                  'style': isBanned
                      ? 'height: 28px; padding: 0 10px; font-size: 10px; font-weight: bold; border-radius: 50px; cursor: pointer; border: 1px solid #16a34a; text-transform: uppercase; background: #dcfce7; color: #166534;'
                      : 'height: 28px; padding: 0 10px; font-size: 10px; font-weight: bold; border-radius: 50px; cursor: pointer; border: 1px solid #fca5a5; text-transform: uppercase; background: #fef2f2; color: #dc2626;',
                },
                events: {
                  'click': (_) => _toggleUserBan(uid, isBanned),
                },
              ),
          ],
          attributes: const {'style': 'display: flex; gap: 6px; align-items: center; flex-wrap: wrap;'},
        )
      ],
      classes: 'hover:bg-gray-50 rounded-lg p-3 transition-all',
      attributes: const {
        'style': 'display: flex; align-items: center; justify-content: space-between; border-bottom: 1px solid #f5f5f5; padding: 12px; gap: 8px; flex-wrap: wrap;'
      },
    );
  }

  Component _buildReportsSettingsView() {
    return div(
      [
        div(
          attributes: const {
            'style': 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px;'
          },
          [
            h2(
              [Component.text('MODERATION REPORTS QUEUE')],
              classes: 'font-bold text-sm text-gray mb-0',
              attributes: const {'style': 'margin: 0;'},
            ),
            button(
              [Component.text(_loadingReports ? 'refreshing...' : 'refresh')],
              attributes: const {
                'type': 'button',
                'style': 'padding: 5px 12px; font-size: 11px; font-weight: bold; border: 1px solid #d1d5db; background: white; border-radius: 6px; cursor: pointer;'
              },
              events: {'click': (_) => _loadReports()},
            ),
          ],
        ),
        if (_reportsFeedback != null)
          p([Component.text(_reportsFeedback!)], attributes: const {
            'style': 'font-size: 12px; font-weight: bold; color: #6750A4; margin: 0;'
          }),
        if (_loadingReports)
          p([Component.text('Loading reports...')], classes: 'text-sm text-gray italic p-6 text-center')
        else if (_reports.isEmpty)
          p([Component.text('No moderation reports filed yet.')], classes: 'text-sm text-gray italic p-6 text-center')
        else
          for (final r in _reports) _buildReportRow(r),
      ],
      classes: 'bg-white rounded-lg p-6 shadow-sm flex-col gap-4',
      attributes: const {'style': 'display: flex; flex-direction: column; gap: 12px; padding: 24px; background: white; box-sizing: border-box;'},
    );
  }

  Component _buildReportRow(Map<String, dynamic> r) {
    final String reportId = (r['id'] ?? '').toString();
    final String targetType = (r['targetType'] ?? '').toString();
    final String targetId = (r['targetId'] ?? '').toString();
    final String targetLabel = (r['targetLabel'] ?? '').toString();
    final String targetOwnerUid = (r['targetOwnerUid'] ?? (targetType == 'profile' ? targetId : '')).toString();
    final String reason = (r['reason'] ?? '').toString();
    final String details = (r['details'] ?? '').toString();
    final String status = (r['status'] ?? 'open').toString();
    final String reporterUid = (r['reporterUid'] ?? '').toString();
    final bool isOpen = status == 'open';

    return div(
      attributes: const {
        'style': 'border: 1px solid #e5e7eb; border-radius: 8px; padding: 12px; display: flex; flex-direction: column; gap: 6px; background: #fafafa;'
      },
      [
        div(
          attributes: const {'style': 'display: flex; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap;'},
          [
            div(
              attributes: const {'style': 'display: flex; align-items: center; gap: 6px; flex-wrap: wrap;'},
              [
                span(
                  [Component.text(targetType.toUpperCase())],
                  attributes: const {
                    'style': 'font-size: 10px; font-weight: 800; padding: 2px 6px; border-radius: 4px; background: #e0e7ff; color: #3730a3;'
                  },
                ),
                span(
                  [Component.text(reason)],
                  attributes: const {'style': 'font-size: 12px; font-weight: bold; color: #111;'},
                ),
              ],
            ),
            span(
              [Component.text(status.toUpperCase())],
              attributes: {
                'style': isOpen
                    ? 'font-size: 10px; font-weight: 800; padding: 2px 8px; border-radius: 999px; background: #fef3c7; color: #92400e;'
                    : 'font-size: 10px; font-weight: 800; padding: 2px 8px; border-radius: 999px; background: #dcfce7; color: #166534;',
              },
            ),
          ],
        ),
        if (targetLabel.isNotEmpty)
          p([Component.text(targetLabel)], attributes: const {'style': 'margin: 0; font-size: 12px; color: #374151;'}),
        if (details.isNotEmpty)
          p([Component.text('Details: $details')], attributes: const {'style': 'margin: 0; font-size: 11px; color: #4b5563; font-style: italic;'}),
        span(
          [Component.text('Target ID: $targetId | Reporter: $reporterUid')],
          attributes: const {'style': 'font-size: 10px; color: #6b7280; font-family: monospace;'},
        ),
        div(
          attributes: const {'style': 'display: flex; gap: 8px; flex-wrap: wrap; margin-top: 4px;'},
          [
            if (isOpen) ...[
              button(
                [Component.text('resolve')],
                attributes: const {
                  'type': 'button',
                  'style': 'padding: 4px 10px; font-size: 10px; font-weight: bold; border-radius: 6px; border: none; background: #16a34a; color: white; cursor: pointer; text-transform: uppercase;'
                },
                events: {'click': (_) => _updateReportStatus(reportId, 'resolved')},
              ),
              button(
                [Component.text('dismiss')],
                attributes: const {
                  'type': 'button',
                  'style': 'padding: 4px 10px; font-size: 10px; font-weight: bold; border-radius: 6px; border: 1px solid #d1d5db; background: white; color: #374151; cursor: pointer; text-transform: uppercase;'
                },
                events: {'click': (_) => _updateReportStatus(reportId, 'dismissed')},
              ),
            ],
            if (targetOwnerUid.isNotEmpty && targetOwnerUid != getCurrentUserId())
              button(
                [Component.text('ban user ($targetOwnerUid)')],
                attributes: const {
                  'type': 'button',
                  'style': 'padding: 4px 10px; font-size: 10px; font-weight: bold; border-radius: 6px; border: 1px solid #fca5a5; background: #fef2f2; color: #dc2626; cursor: pointer; text-transform: uppercase;'
                },
                events: {
                  'click': (_) => _toggleUserBan(
                        targetOwnerUid,
                        false,
                        reason: 'Report $reportId: $reason',
                      ),
                },
              ),
          ],
        ),
      ],
    );
  }

  Component _buildRoleBadgeSelector(String uid, String roleKey, bool isSelected) {
    return button(
      [Component.text(roleKey)],
      classes: isSelected ? 'active m3-chip' : 'm3-chip',
      attributes: {
        'style': isSelected
            ? 'height: 28px; padding: 0 10px; font-size: 10px; font-weight: bold; border-radius: 50px; cursor: pointer; border: none; text-transform: uppercase; background-color: #6750A4; color: white;'
            : 'height: 28px; padding: 0 10px; font-size: 10px; font-weight: bold; border-radius: 50px; cursor: pointer; border: 1px solid #ddd; text-transform: uppercase; background: #f0f0f0; color: #555;',
      },
      events: {'click': (e) => _updateUserPermission(uid, roleKey)},
    );
  }

  @override
  Component build(BuildContext context) {
    final bool isViewerAdmin = _isViewerAdmin;
    final bool isModOrAdmin = _isModOrAdmin;
    final bool canSeeManaged = _canSeeManagedProfilesTab;
    if ((!component.isMe && !isModOrAdmin) || (!isModOrAdmin && !canSeeManaged)) {
      return div([]);
    }

    final List<Component> subTabs = [];

    if (isViewerAdmin) {
      // 1. Shortcodes segment (Admin only)
      subTabs.add(span(
        [Component.text("shortcodes")],
        classes: _activeSubTab == 0 ? 'text-xs font-bold text-black border-b border-black cursor-pointer' : 'text-xs text-gray cursor-pointer',
        events: {
          'click': (e) => _selectSubTab(0),
        },
      ));
    }

    if (canSeeManaged) {
      // 2. Managed Profiles segment (Admin always; non-admin only if they created a business managed profile)
      subTabs.add(span(
        [Component.text("managed profiles")],
        classes: _activeSubTab == 1 ? 'text-xs font-bold text-black border-b border-black cursor-pointer' : 'text-xs text-gray cursor-pointer',
        events: {
          'click': (e) => _selectSubTab(1),
        },
      ));
    }

    if (isModOrAdmin) {
      // 3. Permissions / User Moderation segment (Admin + Moderator)
      subTabs.add(span(
        [Component.text(isViewerAdmin ? "permissions" : "users")],
        classes: _activeSubTab == 2 ? 'text-xs font-bold text-black border-b border-black cursor-pointer' : 'text-xs text-gray cursor-pointer',
        events: {
          'click': (e) => _selectSubTab(2),
        },
      ));

      // 4. Reports queue (Admin + Moderator)
      subTabs.add(span(
        [Component.text("reports")],
        classes: _activeSubTab == 5 ? 'text-xs font-bold text-black border-b border-black cursor-pointer' : 'text-xs text-gray cursor-pointer',
        events: {
          'click': (e) => _selectSubTab(5),
        },
      ));
    }

    if (isViewerAdmin) {
      // 5. Social Buttons architecture matrix (Admin only)
      subTabs.add(span(
        [Component.text("social buttons")],
        classes: _activeSubTab == 3 ? 'text-xs font-bold text-black border-b border-black cursor-pointer' : 'text-xs text-gray cursor-pointer',
        events: {
          'click': (e) => _selectSubTab(3),
        },
      ));
    }

    final List<Component> navItems = [];
    for (int i = 0; i < subTabs.length; i++) {
      navItems.add(subTabs[i]);
      if (i < subTabs.length - 1) {
        navItems.add(span([Component.text('|')], classes: 'text-xs text-gray', attributes: const {'style': 'display: inline-block; margin: 0 8px;'}));
      }
    }

    return div(
      [
        if (navItems.length > 1)
          div(
            navItems,
            classes: 'bg-white rounded-md p-4 shadow-sm',
            attributes: const {'style': 'display: flex; flex-wrap: wrap; justify-content: center; align-items: center; gap: 4px; box-sizing: border-box; width: 100%; margin-bottom: 16px;'},
          ),
        if (isModOrAdmin && _activeSubTab == 5)
          _buildReportsSettingsView()
        else if (isViewerAdmin && _activeSubTab == 3)
          SettingsSocialButtonsPage(
            targetUserId: component.targetUserId,
            viewerAccount: component.viewerAccount,
          )
        else if (isViewerAdmin && _activeSubTab == 0)
          _buildShortcodesSettingsView()
        else if (isModOrAdmin && _activeSubTab == 2)
          _buildPermissionsSettingsView()
        else if (canSeeManaged)
          _buildManagedProfilesSettingsView(),
        if (_isViewerAdmin && _pendingDeleteProfileId != null)
          ConfirmModal(
            title: 'Delete Managed Profile?',
            message: 'Are you sure you want to delete the profile for "${_pendingDeleteProfileDisplayName}" (@${_pendingDeleteProfileUsername}) forever? This will delete their profile and release the handle.',
            confirmLabel: 'DELETE',
            isDestructive: true,
            onCancel: () {
              setState(() {
                _pendingDeleteProfileId = null;
                _pendingDeleteProfileUsername = null;
                _pendingDeleteProfileDisplayName = null;
              });
            },
            onConfirm: () {
              final id = _pendingDeleteProfileId!;
              final username = _pendingDeleteProfileUsername!;
              _deleteManagedProfile(id, username);
              setState(() {
                _pendingDeleteProfileId = null;
                _pendingDeleteProfileUsername = null;
                _pendingDeleteProfileDisplayName = null;
              });
            },
          ),
      ],
    );
  }
}