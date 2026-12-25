import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/server_response.dart';
import '../utils/web_utils.dart';
import '../services/profile_search_service.dart';
import '../components/segmented_button.dart';
import '../components/profile/account_security_panel.dart';

const String _base32 = "0123456789bcdefghjkmnpqrstuvwxyz";

String _encodeGeohashLocal(double lat, double lng, [int precision = 6]) {
  List<double> latInterval = [-90.0, 90.0];
  List<double> lngInterval = [-180.0, 180.0];
  final buffer = StringBuffer();
  const bits = [16, 8, 4, 2, 1];
  int bit = 0;
  int ch = 0;
  bool even = true;

  while (buffer.length < precision) {
    if (even) {
      final mid = (lngInterval[0] + lngInterval[1]) / 2.0;
      if (lng > mid) {
        ch |= bits[bit];
        lngInterval[0] = mid;
      } else {
        lngInterval[1] = mid;
      }
    } else {
      final mid = (latInterval[0] + latInterval[1]) / 2.0;
      if (lat > mid) {
        ch |= bits[bit];
        latInterval[0] = mid;
      } else {
        latInterval[1] = mid;
      }
    }
    even = !even;
    if (bit < 4) {
      bit++;
    } else {
      buffer.write(_base32[ch]);
      bit = 0;
      ch = 0;
    }
  }
  return buffer.toString();
}

/// Full-featured Web Profile & Account Editor Page for Jaspr.
/// Supports updating public profile metadata, social media handles,
/// photo avatar URLs, and private contact/address information.
/// Allows curators and creators to toggle whether their mailing address is public or private.
class EditInfoPage extends StatefulComponent {
  final AuthState? authState;
  final AuthBloc authBloc;
  final IUserRepository userRepository;
  final String? targetUserId;

  const EditInfoPage({
    required this.authState,
    required this.authBloc,
    required this.userRepository,
    this.targetUserId,
    super.key,
  });

  @override
  State<EditInfoPage> createState() => _EditInfoPageState();
}

class _EditInfoPageState extends State<EditInfoPage> {
  bool _loading = true;
  bool _saving = false;
  bool _isAuthorized = true;
  String? _statusMessage;
  bool _isError = false;

  // Public Profile Fields
  String _displayName = '';
  String _username = '';
  String _initialUsername = '';
  String _bio = '';
  String _photoUrl = '';
  String _xHandle = '';
  bool _xHandleHidden = false;
  String _instagramHandle = '';
  bool _instagramHandleHidden = false;
  String _githubHandle = '';
  bool _githubHandleHidden = false;
  String _wikipediaTitle = '';
  String _wikipediaUrl = '';
  bool _wikipediaHidden = false;
  Map<String, dynamic> _privateSocialCache = {};
  bool _isManaged = false;

  // Profile Type ('person' | 'business') & Public Business Hours
  String _profileType = 'person';
  bool _isOpenToPublic = false;
  Map<String, BusinessDayHours> _businessHours = createDefaultBusinessHours();
  final Map<String, int> _dayResetVersion = {
    for (final day in kBusinessDaysOfWeek) day: 0,
  };

  // Existing business managed profile (for personal EditInfoPage single-business limit)
  Map<String, dynamic>? _existingBusinessProfile;
  bool _checkingBusinessProfile = false;

  // Separate form state for creating a managed business profile from personal EditInfoPage
  String _bizDisplayName = '';
  String _bizUsername = '';
  String _bizBio = '';
  String _bizPhotoUrl = '';
  bool _bizIsOpenToPublic = false;
  Map<String, BusinessDayHours> _bizBusinessHours = createDefaultBusinessHours();
  final Map<String, int> _bizDayResetVersion = {
    for (final day in kBusinessDaysOfWeek) day: 0,
  };
  String _bizXHandle = '';
  bool _bizXHandleHidden = false;
  String _bizInstagramHandle = '';
  bool _bizInstagramHandleHidden = false;
  String _bizGithubHandle = '';
  bool _bizGithubHandleHidden = false;
  String _bizWikipediaTitle = '';
  String _bizWikipediaUrl = '';
  bool _bizWikipediaHidden = false;
  String _bizStreet1 = '';
  String _bizStreet2 = '';
  String _bizCity = '';
  String _bizState = '';
  String _bizZipCode = '';
  String _bizCountry = '';
  String _bizAddressVisibility = 'private';

  // Managed Profile Managers State (bounded prefix search + hydrated chip map)
  List<String> _managers = [];
  bool _managerDropdownOpen = false;
  String _managerSearchQuery = '';
  List<Map<String, dynamic>> _managerSearchResults = [];
  Timer? _managerSearchDebounce;
  final Map<String, Map<String, dynamic>> _hydratedManagers = {};

  // User Contact & Address Fields
  String _firstName = '';
  String _lastName = '';
  String _street1 = '';
  String _street2 = '';
  String _city = '';
  String _state = '';
  String _zipCode = '';
  String _country = '';

  // Address Visibility Setting (defaults to 'private')
  // Options: 'address' (full), 'city' (city & state), 'state' (state only), 'private' (none)
  String _addressVisibility = 'private';

  // Email verification UI state (own account only)
  bool _emailVerified = false;
  bool _sendingVerification = false;
  bool _refreshingVerification = false;
  String? _verificationFeedback;
  bool _verificationFeedbackIsError = false;

  StreamSubscription? _profileSub;
  StreamSubscription? _accountSub;
  StreamSubscription? _viewerAccountSub;
  void Function()? _emailVerifiedDisposer;
  UserAccount? _viewerAccount;

  String get _editingUid =>
      component.targetUserId ?? component.authState?.user?.uid ?? getCurrentUserId() ?? '';

  bool get _isCreatingBusinessManagedProfile =>
      !_isManaged && _profileType == 'business';

  bool get _activeIsOpenToPublic =>
      _isCreatingBusinessManagedProfile ? _bizIsOpenToPublic : _isOpenToPublic;

  Map<String, BusinessDayHours> get _activeBusinessHours =>
      _isCreatingBusinessManagedProfile ? _bizBusinessHours : _businessHours;

  Map<String, int> get _activeDayResetVersion =>
      _isCreatingBusinessManagedProfile ? _bizDayResetVersion : _dayResetVersion;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _emailVerified = isCurrentUserEmailVerified();
      _emailVerifiedDisposer = listenEmailVerifiedEvent(() {
        if (!mounted) return;
        setState(() {
          _emailVerified = true;
          _verificationFeedback = 'Email verified!';
          _verificationFeedbackIsError = false;
        });
      });
      _loadData();
    }
  }

  @override
  void didUpdateComponent(EditInfoPage oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.targetUserId != component.targetUserId ||
        oldComponent.authState?.user?.uid != component.authState?.user?.uid) {
      _loadData();
    }
  }

  @override
  void dispose() {
    _emailVerifiedDisposer?.call();
    _profileSub?.cancel();
    _accountSub?.cancel();
    _viewerAccountSub?.cancel();
    _managerSearchDebounce?.cancel();
    super.dispose();
  }

  Future<void> _hydrateManagerChips() async {
    if (_managers.isEmpty) return;
    final fetched = await ProfileSearchService.fetchProfilesByIds(_managers);
    if (mounted && fetched.isNotEmpty) {
      setState(() {
        _hydratedManagers.addAll(fetched);
      });
    }
  }

  void _openManagerDropdown() {
    setState(() => _managerDropdownOpen = true);
    if (_managerSearchQuery.trim().isEmpty && _managerSearchResults.isEmpty) {
      ProfileSearchService.fetchInitialSuggestions(limit: 20).then((list) {
        if (mounted && _managerSearchQuery.trim().isEmpty) {
          setState(() {
            _managerSearchResults = list;
            for (final p in list) {
              final uid = (p['uid'] ?? p['id'] ?? '').toString();
              if (uid.isNotEmpty) _hydratedManagers[uid] = p;
            }
          });
        }
      });
    }
  }

  void _onManagerSearchInput(String query) {
    setState(() {
      _managerSearchQuery = query;
      _managerDropdownOpen = true;
    });
    _managerSearchDebounce?.cancel();
    _managerSearchDebounce = Timer(const Duration(milliseconds: 220), () async {
      final results =
      await ProfileSearchService.searchPrefix(query, limit: 20);
      if (mounted && _managerSearchQuery == query) {
        setState(() {
          _managerSearchResults = results;
          for (final p in results) {
            final uid = (p['uid'] ?? p['id'] ?? '').toString();
            if (uid.isNotEmpty) _hydratedManagers[uid] = p;
          }
        });
      }
    });
  }

  void _loadData() {
    final uid = _editingUid;
    final currentAuthUid = component.authState?.user?.uid ?? getCurrentUserId();

    if (uid.isEmpty || currentAuthUid == null) {
      setState(() {
        _loading = false;
        _isAuthorized = false;
        _statusMessage = 'Authentication required to edit profile info.';
        _isError = true;
      });
      return;
    }

    setState(() {
      _loading = true;
      _privateSocialCache = {};
    });
    _profileSub?.cancel();
    _accountSub?.cancel();
    _viewerAccountSub?.cancel();

    // Listen to the viewer account to inspect platform roles (admin / moderator)
    _viewerAccountSub = component.userRepository.watchUserAccount(currentAuthUid).listen((acc) {
      if (acc != null && mounted) {
        setState(() => _viewerAccount = acc);
      }
    });

    // Query profiles and users documents to fetch address visibility preference and pre-load location fields
    fsGetDoc('profiles/$uid').then((res) {
      try {
        final doc = jsonDecode(res);
        if (doc['exists'] == true && mounted) {
          final data = doc['data'] as Map<String, dynamic>;
          setState(() {
            if (data.containsKey('addressVisibility')) {
              _addressVisibility = data['addressVisibility']?.toString() ?? 'private';
            } else if (data.containsKey('isAddressPublic')) {
              _addressVisibility = data['isAddressPublic'] == true ? 'address' : 'private';
            } else if (data['isManaged'] == true) {
              _addressVisibility = 'city';
            }

            final bool docIsManaged = data['isManaged'] == true;
            if (docIsManaged &&
                (data.containsKey('profileType') || data.containsKey('isBusiness'))) {
              _profileType = (data['profileType']?.toString() == 'business' ||
                  data['isBusiness'] == true)
                  ? 'business'
                  : 'person';
            }
            if (data.containsKey('isOpenToPublic')) {
              _isOpenToPublic = data['isOpenToPublic'] == true;
            }
            if (data['businessHours'] is Map) {
              _businessHours = parseBusinessHours(data['businessHours']);
            }

            if (_street1.isEmpty && data['street1'] != null) _street1 = data['street1'].toString();
            if (_street2.isEmpty && data['street2'] != null) _street2 = data['street2'].toString();
            if (_city.isEmpty && data['city'] != null) _city = data['city'].toString();
            if (_state.isEmpty && data['state'] != null) _state = data['state'].toString();
            if (_zipCode.isEmpty && data['zipCode'] != null) _zipCode = data['zipCode'].toString();
            if (_country.isEmpty && data['country'] != null) _country = data['country'].toString();
            if (_firstName.isEmpty && data['firstName'] != null) _firstName = data['firstName'].toString();
            if (_lastName.isEmpty && data['lastName'] != null) _lastName = data['lastName'].toString();

            if (_city.isEmpty && _state.isEmpty && data['location'] != null && data['location'].toString().contains(',')) {
              final locParts = data['location'].toString().split(',');
              _city = locParts[0].trim();
              _state = locParts.sublist(1).join(',').trim();
            }
          });
        }
      } catch (_) {}
    });

    fsGetDoc('Users/$uid').then((res) {
      try {
        final doc = jsonDecode(res);
        if (doc['exists'] == true && mounted) {
          final data = doc['data'] as Map<String, dynamic>;
          setState(() {
            if (data.containsKey('addressVisibility')) {
              _addressVisibility = data['addressVisibility']?.toString() ?? 'private';
            } else if (data.containsKey('isAddressPublic')) {
              _addressVisibility = data['isAddressPublic'] == true ? 'address' : 'private';
            }
            const socialKeys = [
              'xHandle',
              'xHandleHidden',
              'instagramHandle',
              'instagramHandleHidden',
              'githubHandle',
              'githubHandleHidden',
              'wikipediaTitle',
              'wikipediaUrl',
              'wikipediaHidden',
            ];
            for (final k in socialKeys) {
              if (data.containsKey(k)) {
                _privateSocialCache[k] = data[k];
              }
            }
            if (data.containsKey('xHandle')) {
              _xHandle = (data['xHandle'] ?? '').toString();
            }
            if (data.containsKey('xHandleHidden')) {
              _xHandleHidden = data['xHandleHidden'] == true;
            }
            if (data.containsKey('instagramHandle')) {
              _instagramHandle = (data['instagramHandle'] ?? '').toString();
            }
            if (data.containsKey('instagramHandleHidden')) {
              _instagramHandleHidden = data['instagramHandleHidden'] == true;
            }
            if (data.containsKey('githubHandle')) {
              _githubHandle = (data['githubHandle'] ?? '').toString();
            }
            if (data.containsKey('githubHandleHidden')) {
              _githubHandleHidden = data['githubHandleHidden'] == true;
            }
            if (data.containsKey('wikipediaTitle')) {
              _wikipediaTitle = (data['wikipediaTitle'] ?? '').toString();
            }
            if (data.containsKey('wikipediaUrl')) {
              _wikipediaUrl = (data['wikipediaUrl'] ?? '').toString();
            }
            if (data.containsKey('wikipediaHidden')) {
              _wikipediaHidden = data['wikipediaHidden'] == true;
            }
          });
        }
      } catch (_) {}
    });

    _profileSub = component.userRepository.watchUser(uid).listen((profile) {
      if (profile != null && mounted) {
        final bool isSelf = currentAuthUid == uid;
        final bool isManager = profile.isManaged && profile.managers.contains(currentAuthUid);
        final bool isStaff = _viewerAccount?.role == 'admin' ||
            _viewerAccount?.role == 'moderator' ||
            (_viewerAccount?.roles.contains('admin') ?? false) ||
            (_viewerAccount?.roles.contains('moderator') ?? false);

        final bool hasPermission = isSelf || isManager || isStaff;

        setState(() {
          _displayName = profile.displayName;
          _username = profile.username;
          _initialUsername = profile.username;
          _bio = profile.bio;
          _photoUrl = profile.photoUrl;
          if (profile.isManaged || !_privateSocialCache.containsKey('xHandle')) {
            _xHandle = profile.xHandle ?? '';
          }
          if (profile.isManaged || !_privateSocialCache.containsKey('xHandleHidden')) {
            _xHandleHidden = profile.xHandleHidden;
          }
          if (profile.isManaged || !_privateSocialCache.containsKey('instagramHandle')) {
            _instagramHandle = profile.instagramHandle ?? '';
          }
          if (profile.isManaged || !_privateSocialCache.containsKey('instagramHandleHidden')) {
            _instagramHandleHidden = profile.instagramHandleHidden;
          }
          if (profile.isManaged || !_privateSocialCache.containsKey('githubHandle')) {
            _githubHandle = profile.githubHandle ?? '';
          }
          if (profile.isManaged || !_privateSocialCache.containsKey('githubHandleHidden')) {
            _githubHandleHidden = profile.githubHandleHidden;
          }
          if (profile.isManaged || !_privateSocialCache.containsKey('wikipediaTitle')) {
            _wikipediaTitle = profile.wikipediaTitle ?? '';
          }
          if (profile.isManaged || !_privateSocialCache.containsKey('wikipediaUrl')) {
            _wikipediaUrl = profile.wikipediaUrl ?? '';
          }
          if (profile.isManaged || !_privateSocialCache.containsKey('wikipediaHidden')) {
            _wikipediaHidden = profile.wikipediaHidden;
          }
          _isManaged = profile.isManaged;
          _managers = List<String>.from(profile.managers);
          if (profile.isManaged) {
            _profileType = profile.profileType;
          }
          _isOpenToPublic = profile.isOpenToPublic;
          _businessHours = profile.businessHours.isNotEmpty
              ? Map<String, BusinessDayHours>.from(profile.businessHours)
              : createDefaultBusinessHours();
          _isAuthorized = hasPermission;
          _emailVerified = isSelf ? isCurrentUserEmailVerified() : _emailVerified;
          _loading = false;
        });

        if (profile.isManaged && profile.managers.isNotEmpty) {
          _hydrateManagerChips();
        } else if (!profile.isManaged && hasPermission) {
          _loadExistingBusinessProfile(uid);
        }

        // Upgrade legacy /edit-info paths to canonical vanity /@handle/edit-info
        if (hasPermission && kIsWeb && profile.username.isNotEmpty) {
          final currentPath = getCurrentPath();
          if (currentPath.startsWith('/edit-info')) {
            try {
              Router.of(context).replace('/@${profile.username}/edit-info');
            } catch (_) {}
          }
        }
      }
    });

    _accountSub = component.userRepository.watchUserAccount(uid).listen((account) {
      if (account != null && mounted) {
        setState(() {
          if (account.firstName.isNotEmpty) _firstName = account.firstName;
          if (account.lastName.isNotEmpty) _lastName = account.lastName;
          if (account.street1 != null && account.street1!.isNotEmpty) _street1 = account.street1!;
          if (account.street2 != null && account.street2!.isNotEmpty) _street2 = account.street2!;
          if (account.city != null && account.city!.isNotEmpty) _city = account.city!;
          if (account.state != null && account.state!.isNotEmpty) _state = account.state!;
          if (account.zipCode != null && account.zipCode!.isNotEmpty) _zipCode = account.zipCode!;
          if (account.country != null && account.country!.isNotEmpty) _country = account.country!;
          if (account.preferences.containsKey('addressVisibility')) {
            _addressVisibility = account.preferences['addressVisibility']?.toString() ?? 'private';
          } else if (account.preferences.containsKey('isAddressPublic')) {
            _addressVisibility = account.preferences['isAddressPublic'] == true ? 'address' : 'private';
          }
        });
      }
    });
  }

  String _cleanHandle(String raw) {
    return raw.trim().toLowerCase().replaceAll('@', '').replaceAll(RegExp(r'[^a-z0-9_-]'), '');
  }

  Future<void> _saveProfile() async {
    final uid = _editingUid;
    if (uid.isEmpty || _saving || !_isAuthorized) return;

    setState(() {
      _saving = true;
      _statusMessage = 'Geocoding and saving profile...';
      _isError = false;
    });

    try {
      final finalUsername = HandleValidator.normalize(_username);
      final trimmedDisplayName = _displayName.trim();

      if (_initialUsername.isNotEmpty && finalUsername.isEmpty) {
        throw Exception('Handle cannot be empty.');
      }

      if (finalUsername.isNotEmpty && finalUsername != _initialUsername) {
        final handleError = HandleValidator.validate(finalUsername);
        if (handleError != null) {
          throw Exception(handleError);
        }
        final renamePayload = <String, dynamic>{
          'newHandle': finalUsername,
          if (_isManaged || uid != getCurrentUserId()) 'targetUid': uid,
        };
        final renameResStr = await fnCall(
          'change_my_handle',
          jsonEncode(renamePayload),
        );
        final renameRes = jsonDecode(renameResStr);
        if (renameRes is! Map || renameRes['status'] != 'success') {
          throw Exception(
            (renameRes is Map ? renameRes['message'] : null)?.toString() ??
                'Failed to update handle.',
          );
        }
        _initialUsername = finalUsername;
      }

      // Build address query for server geocoding
      final geoQueryParts = [
        if (_street1.trim().isNotEmpty) _street1.trim(),
        if (_city.trim().isNotEmpty) _city.trim(),
        if (_state.trim().isNotEmpty) _state.trim(),
        if (_zipCode.trim().isNotEmpty) _zipCode.trim(),
      ];
      final geoQuery = geoQueryParts.join(', ');

      Map<String, dynamic>? geoMeta;
      if (geoQuery.isNotEmpty) {
        try {
          final geoJson = await geocodeAddress(geoQuery);
          if (geoJson != null && geoJson.isNotEmpty) {
            final decoded = jsonDecode(geoJson);
            if (decoded is Map && decoded['lat'] != null && decoded['lng'] != null) {
              final double lat = (decoded['lat'] as num).toDouble();
              final double lng = (decoded['lng'] as num).toDouble();
              final String gh = decoded['geohash']?.toString() ?? _encodeGeohashLocal(lat, lng, 6);
              geoMeta = {
                'lat': lat,
                'lng': lng,
                'geohash': gh,
                'geohash_3': decoded['geohash_3']?.toString() ?? (gh.length >= 3 ? gh.substring(0, 3) : gh),
                'geohash_2': decoded['geohash_2']?.toString() ?? (gh.length >= 2 ? gh.substring(0, 2) : gh),
                'formatted': decoded['formatted']?.toString() ?? geoQuery,
                'city': decoded['city']?.toString() ?? _city.trim(),
                'state': decoded['state']?.toString() ?? _state.trim(),
                'country': decoded['country']?.toString() ?? _country.trim(),
              };
            }
          }
        } catch (e) {
          print('[EditInfoPage] Geocode error for "$geoQuery": $e');
        }
      }

      final String effectiveProfileType = _isManaged ? _profileType : 'person';
      final bool isBusiness = effectiveProfileType == 'business';
      final bool effectiveOpenToPublic = isBusiness && _isOpenToPublic;
      final serializedBusinessHours = serializeBusinessHours(_businessHours);

      final String cleanX = _cleanHandle(_xHandle);
      final String cleanIg = _cleanHandle(_instagramHandle);
      final String cleanGh = _cleanHandle(_githubHandle);
      final String cleanWikiTitle = _wikipediaTitle.trim();
      final String rawWikiUrl = _wikipediaUrl.trim();
      final String cleanWikiUrl = normalizeExternalSocialUrl(rawWikiUrl);
      if (rawWikiUrl.isNotEmpty && cleanWikiUrl.isEmpty) {
        throw Exception('Wikipedia URL must be a valid http(s) URL.');
      }

      // 1. Update public profile fields with selected geographic precision
      // For personal profiles, blank hidden socials on the public profiles doc while keeping them in Users/{uid}.
      final publicData = <String, dynamic>{
        'displayName': trimmedDisplayName,
        'displayNameLower': trimmedDisplayName.toLowerCase(),
        'bio': _bio.trim(),
        'photoUrl': _photoUrl.trim(),
        'profileType': effectiveProfileType,
        'isBusiness': isBusiness,
        'isOpenToPublic': effectiveOpenToPublic,
        'businessHours': serializedBusinessHours,
        'xHandle': (!_isManaged && _xHandleHidden) ? '' : cleanX,
        'xHandleHidden': _xHandleHidden,
        'instagramHandle': (!_isManaged && _instagramHandleHidden) ? '' : cleanIg,
        'instagramHandleHidden': _instagramHandleHidden,
        'githubHandle': (!_isManaged && _githubHandleHidden) ? '' : cleanGh,
        'githubHandleHidden': _githubHandleHidden,
        'wikipediaTitle': (!_isManaged && _wikipediaHidden) ? '' : cleanWikiTitle,
        'wikipediaUrl': (!_isManaged && _wikipediaHidden) ? '' : cleanWikiUrl,
        'wikipediaHidden': _wikipediaHidden,
        'addressVisibility': _addressVisibility,
        'isAddressPublic': _addressVisibility != 'private',
        'updatedAt': WebFieldValue.serverTimestamp(),
      };

      switch (_addressVisibility) {
        case 'address':
          publicData['street1'] = _street1.trim();
          publicData['street2'] = _street2.trim();
          publicData['city'] = _city.trim();
          publicData['state'] = _state.trim();
          publicData['zipCode'] = _zipCode.trim();
          publicData['country'] = _country.trim();
          if (geoMeta != null) {
            publicData['geo'] = geoMeta;
          }
          break;
        case 'city':
          publicData['street1'] = '';
          publicData['street2'] = '';
          publicData['city'] = _city.trim();
          publicData['state'] = _state.trim();
          publicData['zipCode'] = '';
          publicData['country'] = _country.trim();
          if (geoMeta != null) {
            // Coarse city-level geohash / centroid; suppress exact lat/lng and street formatted address
            final String gh3 = geoMeta['geohash_3']?.toString() ?? (geoMeta['geohash']?.toString().substring(0, 3) ?? '');
            final String gh2 = geoMeta['geohash_2']?.toString() ?? (geoMeta['geohash']?.toString().substring(0, 2) ?? '');
            final String cityStateFormatted = [
              if (_city.trim().isNotEmpty) _city.trim(),
              if (_state.trim().isNotEmpty) _state.trim(),
              if (_country.trim().isNotEmpty) _country.trim(),
            ].join(', ');
            publicData['geo'] = {
              'geohash_3': gh3,
              'geohash_2': gh2,
              'formatted': cityStateFormatted,
              'city': _city.trim(),
              'state': _state.trim(),
              'country': _country.trim(),
            };
          }
          break;
        case 'state':
          publicData['street1'] = '';
          publicData['street2'] = '';
          publicData['city'] = '';
          publicData['state'] = _state.trim();
          publicData['zipCode'] = '';
          publicData['country'] = _country.trim();
          if (geoMeta != null) {
            // Coarse state-level geohash / centroid; suppress city and street
            final String gh2 = geoMeta['geohash_2']?.toString() ?? (geoMeta['geohash']?.toString().substring(0, 2) ?? '');
            final String stateFormatted = [
              if (_state.trim().isNotEmpty) _state.trim(),
              if (_country.trim().isNotEmpty) _country.trim(),
            ].join(', ');
            publicData['geo'] = {
              'geohash_2': gh2,
              'formatted': stateFormatted,
              'state': _state.trim(),
              'country': _country.trim(),
            };
          }
          break;
        case 'private':
        default:
          publicData['street1'] = '';
          publicData['street2'] = '';
          publicData['city'] = '';
          publicData['state'] = '';
          publicData['zipCode'] = '';
          publicData['country'] = '';
          publicData['location'] = '';
          // Explicitly delete/blank geo from public profile
          publicData['geo'] = WebFieldValue.delete();
          break;
      }

      if (_addressVisibility != 'private') {
        final locParts = [
          if (_city.trim().isNotEmpty && _addressVisibility != 'state') _city.trim(),
          if (_state.trim().isNotEmpty) _state.trim(),
        ];
        if (locParts.isNotEmpty) {
          publicData['location'] = locParts.join(', ');
        }
      }

      if (_isManaged) {
        publicData['managers'] = _managers;
        publicData['firstName'] = _firstName.trim();
        publicData['lastName'] = _lastName.trim();
      }

      await fsSetDoc('profiles/$uid', jsonEncode(publicData), true);

      // 2. Update private user account details (always preserves full address)
      if (!_isManaged) {
        final privateData = <String, dynamic>{
          'firstName': _firstName.trim(),
          'lastName': _lastName.trim(),
          'street1': _street1.trim(),
          'street2': _street2.trim(),
          'city': _city.trim(),
          'state': _state.trim(),
          'zipCode': _zipCode.trim(),
          'country': _country.trim(),
          'addressVisibility': _addressVisibility,
          'isAddressPublic': _addressVisibility != 'private',
          'preferences.addressVisibility': _addressVisibility,
          'preferences.isAddressPublic': _addressVisibility != 'private',
          'profileType': effectiveProfileType,
          'isBusiness': isBusiness,
          'isOpenToPublic': effectiveOpenToPublic,
          'xHandle': cleanX,
          'xHandleHidden': _xHandleHidden,
          'instagramHandle': cleanIg,
          'instagramHandleHidden': _instagramHandleHidden,
          'githubHandle': cleanGh,
          'githubHandleHidden': _githubHandleHidden,
          'wikipediaTitle': cleanWikiTitle,
          'wikipediaUrl': cleanWikiUrl,
          'wikipediaHidden': _wikipediaHidden,
          if (geoMeta != null) 'geo': geoMeta,
          'updatedAt': WebFieldValue.serverTimestamp(),
        };
        await fsSetDoc('Users/$uid', jsonEncode(privateData), true);
        _privateSocialCache = {
          'xHandle': cleanX,
          'xHandleHidden': _xHandleHidden,
          'instagramHandle': cleanIg,
          'instagramHandleHidden': _instagramHandleHidden,
          'githubHandle': cleanGh,
          'githubHandleHidden': _githubHandleHidden,
          'wikipediaTitle': cleanWikiTitle,
          'wikipediaUrl': cleanWikiUrl,
          'wikipediaHidden': _wikipediaHidden,
        };
      }

      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = geoMeta != null
              ? 'Profile & coordinates updated successfully!'
              : 'Profile updated successfully!';
          _isError = false;
          _initialUsername = finalUsername;
        });

        // Navigate back to the canonical profile page using the @username format
        Future.delayed(const Duration(milliseconds: 800), () {
          if (mounted) {
            final targetPath = finalUsername.isNotEmpty ? '/@$finalUsername' : '/profile';
            Router.of(context).push(targetPath);
          }
        });
      }
    } catch (e) {
      print('[EDIT INFO ERROR] Save failed: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = 'Failed to save: ${e.toString().replaceAll('Exception:', '').trim()}';
          _isError = true;
        });
      }
    }
  }

  String _randomSuffix([int length = 5]) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random.secure();
    return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  Future<Map<String, dynamic>?> _findExistingBusinessProfile(String uid) async {
    final res = await fsQuery(
      'profiles',
      'managers',
      'array-contains',
      jsonEncode(uid),
      '',
    );
    final List decoded = jsonDecode(res) as List;
    for (final entry in decoded) {
      final rawData = entry['data'];
      if (rawData is! Map) continue;
      final data = Map<String, dynamic>.from(rawData);
      data['id'] = (entry['id'] ?? data['uid'] ?? '').toString();
      data['uid'] = (data['uid'] ?? data['id'] ?? '').toString();
      if (data['isManaged'] == true && data['createdFromBusiness'] == true) {
        return data;
      }
    }
    return null;
  }

  Future<void> _loadExistingBusinessProfile(String uid) async {
    if (!kIsWeb || uid.isEmpty) return;
    setState(() => _checkingBusinessProfile = true);
    try {
      final found = await _findExistingBusinessProfile(uid);
      if (mounted) {
        setState(() {
          _existingBusinessProfile = found;
          _checkingBusinessProfile = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _checkingBusinessProfile = false);
      }
    }
  }

  Future<void> _createBusinessManagedProfile() async {
    final uid = _editingUid;
    if (uid.isEmpty || _saving || !_isAuthorized || _isManaged) return;

    if (getCurrentUserId() == uid && !isCurrentUserEmailVerified()) {
      setState(() {
        _statusMessage =
            'Please verify your email address before creating a business managed profile.';
        _isError = true;
      });
      return;
    }

    final cleanBizName = _bizDisplayName.trim();
    if (cleanBizName.isEmpty) {
      setState(() {
        _statusMessage = 'Business / Display Name is required.';
        _isError = true;
      });
      return;
    }

    final bizHandle = HandleValidator.normalize(_bizUsername.replaceAll(' ', '-'));
    final handleError = HandleValidator.validate(bizHandle);
    if (handleError != null) {
      setState(() {
        _statusMessage = handleError;
        _isError = true;
      });
      return;
    }

    setState(() {
      _saving = true;
      _statusMessage = 'Creating business managed profile...';
      _isError = false;
    });

    try {
      // Enforce single business managed profile per person
      final existing = await _findExistingBusinessProfile(uid);
      if (existing != null) {
        if (mounted) {
          setState(() {
            _existingBusinessProfile = existing;
            _saving = false;
            _statusMessage = 'You have already created a business managed profile.';
            _isError = true;
          });
        }
        return;
      }

      // Check handle availability
      final checks = await Future.wait([
        fsGetDoc('usernames/$bizHandle'),
        fsGetDoc('shortcodes/${bizHandle.toUpperCase()}'),
        fsGetDoc('shortcodes/$bizHandle'),
      ]);
      final userDoc = jsonDecode(checks[0]);
      final upperShortDoc = jsonDecode(checks[1]);
      final lowerShortDoc = jsonDecode(checks[2]);
      if (userDoc['exists'] == true ||
          upperShortDoc['exists'] == true ||
          lowerShortDoc['exists'] == true) {
        throw Exception('Username @$bizHandle is already taken.');
      }

      // Build address query for server geocoding
      final geoQueryParts = [
        if (_bizStreet1.trim().isNotEmpty) _bizStreet1.trim(),
        if (_bizCity.trim().isNotEmpty) _bizCity.trim(),
        if (_bizState.trim().isNotEmpty) _bizState.trim(),
        if (_bizZipCode.trim().isNotEmpty) _bizZipCode.trim(),
      ];
      final geoQuery = geoQueryParts.join(', ');

      Map<String, dynamic>? geoMeta;
      if (geoQuery.isNotEmpty) {
        try {
          final geoJson = await geocodeAddress(geoQuery);
          if (geoJson != null && geoJson.isNotEmpty) {
            final decoded = jsonDecode(geoJson);
            if (decoded is Map && decoded['lat'] != null && decoded['lng'] != null) {
              final double lat = (decoded['lat'] as num).toDouble();
              final double lng = (decoded['lng'] as num).toDouble();
              final String gh = decoded['geohash']?.toString() ?? _encodeGeohashLocal(lat, lng, 6);
              geoMeta = {
                'lat': lat,
                'lng': lng,
                'geohash': gh,
                'geohash_3': decoded['geohash_3']?.toString() ?? (gh.length >= 3 ? gh.substring(0, 3) : gh),
                'geohash_2': decoded['geohash_2']?.toString() ?? (gh.length >= 2 ? gh.substring(0, 2) : gh),
                'formatted': decoded['formatted']?.toString() ?? geoQuery,
                'city': decoded['city']?.toString() ?? _bizCity.trim(),
                'state': decoded['state']?.toString() ?? _bizState.trim(),
                'country': decoded['country']?.toString() ?? _bizCountry.trim(),
              };
            }
          }
        } catch (e) {
          print('[EditInfoPage] Business geocode error for "$geoQuery": $e');
        }
      }

      final String rawBizWikiUrl = _bizWikipediaUrl.trim();
      final String cleanBizWikiUrl = normalizeExternalSocialUrl(rawBizWikiUrl);
      if (rawBizWikiUrl.isNotEmpty && cleanBizWikiUrl.isEmpty) {
        throw Exception('Wikipedia URL must be a valid http(s) URL.');
      }

      final String uniqueId =
          'managed_${DateTime.now().millisecondsSinceEpoch}_${_randomSuffix()}';
      final serializedBusinessHours = serializeBusinessHours(_bizBusinessHours);

      final publicData = <String, dynamic>{
        'uid': uniqueId,
        'username': bizHandle,
        'displayName': cleanBizName,
        'displayNameLower': cleanBizName.toLowerCase(),
        'bio': _bizBio.trim(),
        'photoUrl': _bizPhotoUrl.trim(),
        'isManaged': true,
        'createdFromBusiness': true,
        'businessOwnerUid': uid,
        'managers': [uid],
        'profileType': 'business',
        'isBusiness': true,
        'isOpenToPublic': _bizIsOpenToPublic,
        'businessHours': serializedBusinessHours,
        'xHandle': _cleanHandle(_bizXHandle),
        'xHandleHidden': _bizXHandleHidden,
        'instagramHandle': _cleanHandle(_bizInstagramHandle),
        'instagramHandleHidden': _bizInstagramHandleHidden,
        'githubHandle': _cleanHandle(_bizGithubHandle),
        'githubHandleHidden': _bizGithubHandleHidden,
        'wikipediaTitle': _bizWikipediaTitle.trim(),
        'wikipediaUrl': cleanBizWikiUrl,
        'wikipediaHidden': _bizWikipediaHidden,
        'addressVisibility': _bizAddressVisibility,
        'isAddressPublic': _bizAddressVisibility != 'private',
        'followerCount': 0,
        'followingCount': 0,
        'createdAt': WebFieldValue.serverTimestamp(),
        'updatedAt': WebFieldValue.serverTimestamp(),
      };

      switch (_bizAddressVisibility) {
        case 'address':
          publicData['street1'] = _bizStreet1.trim();
          publicData['street2'] = _bizStreet2.trim();
          publicData['city'] = _bizCity.trim();
          publicData['state'] = _bizState.trim();
          publicData['zipCode'] = _bizZipCode.trim();
          publicData['country'] = _bizCountry.trim();
          if (geoMeta != null) {
            publicData['geo'] = geoMeta;
          }
          break;
        case 'city':
          publicData['street1'] = '';
          publicData['street2'] = '';
          publicData['city'] = _bizCity.trim();
          publicData['state'] = _bizState.trim();
          publicData['zipCode'] = '';
          publicData['country'] = _bizCountry.trim();
          if (geoMeta != null) {
            final String gh3 = geoMeta['geohash_3']?.toString() ?? (geoMeta['geohash']?.toString().substring(0, 3) ?? '');
            final String gh2 = geoMeta['geohash_2']?.toString() ?? (geoMeta['geohash']?.toString().substring(0, 2) ?? '');
            final String cityStateFormatted = [
              if (_bizCity.trim().isNotEmpty) _bizCity.trim(),
              if (_bizState.trim().isNotEmpty) _bizState.trim(),
              if (_bizCountry.trim().isNotEmpty) _bizCountry.trim(),
            ].join(', ');
            publicData['geo'] = {
              'geohash_3': gh3,
              'geohash_2': gh2,
              'formatted': cityStateFormatted,
              'city': _bizCity.trim(),
              'state': _bizState.trim(),
              'country': _bizCountry.trim(),
            };
          }
          break;
        case 'state':
          publicData['street1'] = '';
          publicData['street2'] = '';
          publicData['city'] = '';
          publicData['state'] = _bizState.trim();
          publicData['zipCode'] = '';
          publicData['country'] = _bizCountry.trim();
          if (geoMeta != null) {
            final String gh2 = geoMeta['geohash_2']?.toString() ?? (geoMeta['geohash']?.toString().substring(0, 2) ?? '');
            final String stateFormatted = [
              if (_bizState.trim().isNotEmpty) _bizState.trim(),
              if (_bizCountry.trim().isNotEmpty) _bizCountry.trim(),
            ].join(', ');
            publicData['geo'] = {
              'geohash_2': gh2,
              'formatted': stateFormatted,
              'state': _bizState.trim(),
              'country': _bizCountry.trim(),
            };
          }
          break;
        case 'private':
        default:
          publicData['street1'] = '';
          publicData['street2'] = '';
          publicData['city'] = '';
          publicData['state'] = '';
          publicData['zipCode'] = '';
          publicData['country'] = '';
          publicData['location'] = '';
          break;
      }

      if (_bizAddressVisibility != 'private') {
        final locParts = [
          if (_bizCity.trim().isNotEmpty && _bizAddressVisibility != 'state') _bizCity.trim(),
          if (_bizState.trim().isNotEmpty) _bizState.trim(),
        ];
        if (locParts.isNotEmpty) {
          publicData['location'] = locParts.join(', ');
        }
      }

      await fsBatchCommit(jsonEncode([
        {
          'op': 'set',
          'path': 'profiles/$uniqueId',
          'data': publicData,
          'merge': true,
        },
        {
          'op': 'set',
          'path': 'usernames/$bizHandle',
          'data': {
            'uid': uniqueId,
            'isManaged': true,
            'createdAt': WebFieldValue.serverTimestamp(),
          },
          'merge': true,
        },
        {
          'op': 'set',
          'path': 'shortcodes/${bizHandle.toUpperCase()}',
          'data': {
            'type': 'user',
            'contentId': uniqueId,
            'displayCode': bizHandle,
            'createdAt': WebFieldValue.serverTimestamp(),
          },
          'merge': true,
        },
        {
          'op': 'set',
          'path': 'Users/$uid',
          'data': {
            'businessProfileId': uniqueId,
            'updatedAt': WebFieldValue.serverTimestamp(),
          },
          'merge': true,
        },
      ]));

      if (mounted) {
        setState(() {
          _existingBusinessProfile = publicData;
          _saving = false;
          _statusMessage = 'Business managed profile @$bizHandle created!';
          _isError = false;
        });

        Future.delayed(const Duration(milliseconds: 800), () {
          if (mounted) {
            final targetPath = _initialUsername.isNotEmpty
                ? '/@$_initialUsername/settings/managed_profiles'
                : '/@$bizHandle';
            Router.of(context).push(targetPath);
          }
        });
      }
    } catch (e) {
      print('[EDIT INFO ERROR] Business creation failed: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = 'Failed to create business profile: ${e.toString().replaceAll('Exception:', '').trim()}';
          _isError = true;
        });
      }
    }
  }

  @override
  Component build(BuildContext context) {
    if (!kIsWeb) {
      setServerHeader(context, 'Cache-Control', 'no-store');
    }
    final headComponent = Document.head(
      title: 'Edit Profile | bqopd',
      meta: const {'robots': 'noindex'},
    );

    if (_loading) {
      return div(
        classes: 'flex-col items-center justify-center w-full',
        attributes: const {'style': 'min-height: 100vh; background-color: #e5e5e5;'},
        [
          headComponent,
          p([Component.text('Loading profile details...')]),
        ],
      );
    }

    // Access Denied Shield for Unauthorized Viewers
    if (!_isAuthorized) {
      return div(
        classes: 'flex-col items-center justify-center w-full py-16 px-4',
        attributes: const {
          'style': 'min-height: 100vh; background-color: #e5e5e5; box-sizing: border-box;'
        },
        [
          headComponent,
          div(
            classes: 'manila-envelope shadow-md',
            attributes: const {
              'style': 'max-width: 440px; border-radius: 12px; overflow: hidden; padding: 24px;'
            },
            [
              div(
                classes: 'white-sticker p-8 text-center flex-col items-center gap-4',
                attributes: const {
                  'style': 'padding: 32px 24px; display: flex; flex-direction: column; align-items: center; width: 100%; box-sizing: border-box; background: white; border-radius: 8px;'
                },
                [
                  span(
                    [Component.text('lock')],
                    classes: 'material-symbols-outlined',
                    attributes: const {'style': 'font-size: 48px; color: #ef4444; margin-bottom: 8px;'},
                  ),
                  h2([Component.text('Access Denied')], classes: 'font-bold text-base text-black mb-2'),
                  p(
                    [Component.text('You do not have permission to manage or edit this profile.')],
                    classes: 'text-xs text-gray mb-4',
                    attributes: const {'style': 'margin: 0 0 16px 0; text-align: center; color: #666;'},
                  ),
                  a(
                    [Component.text(_username.isNotEmpty ? 'Return to @$_username' : 'Return Home')],
                    href: _username.isNotEmpty ? '/@$_username' : '/',
                    classes: 'btn-primary nav-pill mb-0',
                    attributes: const {
                      'style': 'display: inline-flex; align-items: center; justify-content: center; padding: 8px 20px; font-size: 12px; font-weight: bold; background-color: #6750A4; color: white; text-decoration: none; border-radius: 50px;'
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      );
    }

    return div(
      classes: 'flex-col items-center justify-start w-full py-8 px-4',
      attributes: const {
        'style': 'min-height: 100vh; background-color: #e5e5e5; box-sizing: border-box;'
      },
      [
        headComponent,
        div(
          classes: 'unified-profile-column',
          [
            div(
              classes: 'manila-envelope-flexible rounded-lg p-6 shadow-md',
              attributes: const {'style': 'width: 100%; border-radius: 12px;'},
              [
                div(
                  classes: 'white-sticker-flexible w-full p-6 bg-white rounded-lg shadow-sm',
                  attributes: const {'style': 'width: 100%; padding: 24px; box-sizing: border-box; background: white; border-radius: 8px;'},
                  [
                    // --- SECTION 1: PUBLIC PROFILE DETAILS ---
                    div(
                      classes: 'flex-row justify-between items-center mb-3 mt-0',
                      attributes: const {
                        'style': 'display: flex; flex-direction: row; justify-content: space-between; align-items: center; width: 100%; flex-wrap: wrap; gap: 8px;'
                      },
                      [
                        h2(
                          [
                            Component.text(
                              _profileType == 'business'
                                  ? 'PUBLIC PROFILE - BUSINESS'
                                  : 'PUBLIC PROFILE - PERSON',
                            )
                          ],
                          classes: 'text-xs font-bold text-gray uppercase tracking-wider mb-0 mt-0',
                          attributes: const {'style': 'margin: 0;'},
                        ),
                        SegmentedButton<String>(
                          segments: const ['person', 'business'],
                          selected: _profileType,
                          labelBuilder: (val) => val,
                          showSelectedCheckmark: true,
                          onSelectionChanged: (val) {
                            setState(() {
                              _profileType = val;
                              _statusMessage = null;
                              _isError = false;
                            });
                          },
                        ),
                      ],
                    ),
                    if (!_isManaged &&
                        (getCurrentUserId() == _editingUid) &&
                        (getCurrentUserEmail() ?? '').isNotEmpty)
                      _buildEmailVerificationCard(),
                    if (_isCreatingBusinessManagedProfile) ...[
                      if (_checkingBusinessProfile)
                        p(
                          [Component.text('Checking existing business profile...')],
                          classes: 'text-xs text-gray italic',
                          attributes: const {'style': 'margin: 12px 0;'},
                        )
                      else if (_existingBusinessProfile != null)
                        _buildExistingBusinessNoticeCard()
                      else ...[
                        div(
                          attributes: const {
                            'style': 'padding: 10px 12px; margin-bottom: 16px; border-radius: 8px; background: rgba(232, 222, 248, 0.35); border: 1px solid #D0BCFF; font-size: 12px; color: #1D192B; line-height: 1.45;'
                          },
                          [
                            Component.text(
                              'Switching to Business creates a separate managed Business profile accessible from Profile → Settings → Managed Profiles. Your personal profile (${_initialUsername.isNotEmpty ? "@$_initialUsername" : "this account"}) remains a Person profile.',
                            ),
                          ],
                        ),
                        div(classes: 'flex-col gap-3 w-full mb-6', [
                          div([
                            span(
                              [Component.text('Business / Display Name')],
                              classes: 'text-xs font-bold text-gray-600 block mb-1',
                            ),
                            input(
                              key: const ValueKey('biz-display-name'),
                              attributes: {
                                'type': 'text',
                                'placeholder': 'Acme Zine Shop',
                                'value': _bizDisplayName,
                                'style': 'margin-bottom: 0; background: white;',
                              },
                              events: {'input': (e) => setState(() => _bizDisplayName = getInputValue(e))},
                            )
                          ]),
                          div([
                            span([Component.text('Business Username / Handle')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                            input(
                              key: const ValueKey('biz-username'),
                              attributes: {
                                'type': 'text',
                                'placeholder': 'acmezineshop',
                                'value': _bizUsername,
                                'style': 'margin-bottom: 0; background: white;',
                              },
                              events: {'input': (e) => setState(() => _bizUsername = getInputValue(e))},
                            )
                          ]),
                          div([
                            span([Component.text('Biography')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                            textarea(
                                key: const ValueKey('biz-bio'),
                                classes: 'border border-gray-300 rounded-md',
                                attributes: const {
                                  'placeholder': 'Tell the community about your business...',
                                  'style': 'width: 100%; min-height: 70px; font-size: 13px; background: white; margin-bottom: 0;',
                                },
                                events: {'input': (e) => setState(() => _bizBio = getInputValue(e))},
                                [Component.text(_bizBio)]
                            )
                          ]),
                          div([
                            span([Component.text('Profile Photo URL')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                            input(
                              key: const ValueKey('biz-photo-url'),
                              attributes: {
                                'type': 'text',
                                'placeholder': 'https://example.com/logo.jpg',
                                'value': _bizPhotoUrl,
                                'style': 'margin-bottom: 0; background: white;',
                              },
                              events: {'input': (e) => setState(() => _bizPhotoUrl = getInputValue(e))},
                            )
                          ]),
                        ]),
                        div([], attributes: const {'style': 'height: 1px; background: #eee; margin: 16px 0;'}),
                        _buildBusinessHoursSection(),
                        div([], attributes: const {'style': 'height: 1px; background: #eee; margin: 16px 0;'}),
                        _buildExternalSocialsSection(),
                        div([], attributes: const {'style': 'height: 1px; background: #eee; margin: 16px 0;'}),
                        div(
                          classes: 'flex-row justify-between items-center mb-3 mt-0',
                          attributes: const {
                            'style': 'display: flex; flex-direction: row; justify-content: space-between; align-items: center; width: 100%; flex-wrap: wrap; gap: 8px;'
                          },
                          [
                            h2(
                              [
                                Component.text(
                                  () {
                                    switch (_bizAddressVisibility) {
                                      case 'address':
                                        return 'BUSINESS & MAILING DETAILS - FULL ADDRESS PUBLIC';
                                      case 'city':
                                        return 'BUSINESS & MAILING DETAILS - CITY & STATE PUBLIC';
                                      case 'state':
                                        return 'BUSINESS & MAILING DETAILS - STATE PUBLIC';
                                      case 'private':
                                      default:
                                        return 'BUSINESS & MAILING DETAILS - NOT DISPLAYED PUBLICLY';
                                    }
                                  }(),
                                )
                              ],
                              classes: 'text-xs font-bold text-gray uppercase tracking-wider mb-0 mt-0',
                              attributes: const {'style': 'margin: 0; font-size: 11px;'},
                            ),
                            SegmentedButton<String>(
                              segments: const ['address', 'city', 'state', 'private'],
                              selected: _bizAddressVisibility,
                              labelBuilder: (val) => val,
                              showSelectedCheckmark: true,
                              onSelectionChanged: (val) {
                                setState(() {
                                  _bizAddressVisibility = val;
                                });
                              },
                            ),
                          ],
                        ),
                        div(classes: 'flex-col gap-3 w-full mb-6', [
                          div([
                            span([Component.text('Street Address Line 1')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                            input(
                              key: const ValueKey('biz-street1'),
                              attributes: {'type': 'text', 'placeholder': '123 Main St', 'value': _bizStreet1, 'style': 'margin-bottom: 0; background: white;'},
                              events: {'input': (e) => setState(() => _bizStreet1 = getInputValue(e))},
                            )
                          ]),
                          div([
                            span([Component.text('Street Address Line 2')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                            input(
                              key: const ValueKey('biz-street2'),
                              attributes: {'type': 'text', 'placeholder': 'Suite / Unit', 'value': _bizStreet2, 'style': 'margin-bottom: 0; background: white;'},
                              events: {'input': (e) => setState(() => _bizStreet2 = getInputValue(e))},
                            )
                          ]),
                          div(classes: 'flex-row gap-2', attributes: const {'style': 'display: flex; gap: 8px; width: 100%;'}, [
                            div(classes: 'flex-1', [
                              span([Component.text('City')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                              input(
                                key: const ValueKey('biz-city'),
                                attributes: {'type': 'text', 'placeholder': 'City', 'value': _bizCity, 'style': 'margin-bottom: 0; background: white;'},
                                events: {'input': (e) => setState(() => _bizCity = getInputValue(e))},
                              )
                            ]),
                            div(classes: 'flex-1', [
                              span([Component.text('State / Province')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                              input(
                                key: const ValueKey('biz-state'),
                                attributes: {'type': 'text', 'placeholder': 'State', 'value': _bizState, 'style': 'margin-bottom: 0; background: white;'},
                                events: {'input': (e) => setState(() => _bizState = getInputValue(e))},
                              )
                            ]),
                          ]),
                          div(classes: 'flex-row gap-2', attributes: const {'style': 'display: flex; gap: 8px; width: 100%;'}, [
                            div(classes: 'flex-1', [
                              span([Component.text('ZIP / Postal Code')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                              input(
                                key: const ValueKey('biz-zip'),
                                attributes: {'type': 'text', 'placeholder': 'ZIP Code', 'value': _bizZipCode, 'style': 'margin-bottom: 0; background: white;'},
                                events: {'input': (e) => setState(() => _bizZipCode = getInputValue(e))},
                              )
                            ]),
                            div(classes: 'flex-1', [
                              span([Component.text('Country')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                              input(
                                key: const ValueKey('biz-country'),
                                attributes: {'type': 'text', 'placeholder': 'Country', 'value': _bizCountry, 'style': 'margin-bottom: 0; background: white;'},
                                events: {'input': (e) => setState(() => _bizCountry = getInputValue(e))},
                              )
                            ]),
                          ]),
                        ]),
                        if (_statusMessage != null)
                          p(
                            [Component.text(_statusMessage!)],
                            classes: _isError ? 'text-xs font-bold text-red-500 mb-3' : 'text-xs font-bold text-green-600 mb-3',
                            attributes: {
                              'style': 'color: ${_isError ? "#ef4444" : "#16a34a"}; margin-bottom: 12px; font-weight: bold; text-align: center;'
                            },
                          ),
                        div(
                          classes: 'flex-row justify-end gap-3 mt-4',
                          attributes: const {'style': 'display: flex; justify-content: flex-end; gap: 12px; margin-top: 16px;'},
                          [
                            button(
                              [Component.text('cancel')],
                              classes: 'profile-btn',
                              attributes: const {
                                'type': 'button',
                                'style': 'padding: 10px 20px; font-size: 12px; font-weight: bold; border: 1px solid #ccc; background: white; cursor: pointer;'
                              },
                              events: {
                                'click': (e) => setState(() {
                                  _profileType = 'person';
                                  _statusMessage = null;
                                  _isError = false;
                                }),
                              },
                            ),
                            button(
                              [Component.text(_saving ? 'creating...' : 'create business profile')],
                              classes: 'btn-primary nav-pill mb-0',
                              attributes: {
                                'type': 'button',
                                'style': 'padding: 10px 24px; font-size: 12px; font-weight: bold; background-color: #6750A4; border: none; border-radius: 50px; color: white; cursor: pointer;',
                                if (_saving) 'disabled': 'true',
                              },
                              events: {
                                'click': (e) => _createBusinessManagedProfile(),
                              },
                            ),
                          ],
                        ),
                      ],
                    ] else ...[
                    div(classes: 'flex-col gap-3 w-full mb-6', [
                      div([
                        span(
                          [Component.text(_profileType == 'business' ? 'Business / Display Name' : 'Display Name')],
                          classes: 'text-xs font-bold text-gray-600 block mb-1',
                        ),
                        input(
                          key: const ValueKey('main-display-name'),
                          attributes: {
                            'type': 'text',
                            'placeholder': _profileType == 'business' ? 'Acme Zine Shop' : 'Jane Doe',
                            'value': _displayName,
                            'style': 'margin-bottom: 0; background: white;',
                          },
                          events: {'input': (e) => setState(() => _displayName = getInputValue(e))},
                        )
                      ]),
                      div([
                        span([Component.text('Username / Handle')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                        input(
                          key: const ValueKey('main-username'),
                          attributes: {'type': 'text', 'placeholder': 'janedoe', 'value': _username, 'style': 'margin-bottom: 0; background: white;'},
                          events: {'input': (e) => setState(() => _username = getInputValue(e))},
                        )
                      ]),
                      div([
                        span([Component.text('Biography')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                        textarea(
                            key: const ValueKey('main-bio'),
                            classes: 'border border-gray-300 rounded-md',
                            attributes: {
                              'placeholder': _profileType == 'business'
                                  ? 'Tell the community about your business...'
                                  : 'Tell the community about yourself...',
                              'style': 'width: 100%; min-height: 70px; font-size: 13px; background: white; margin-bottom: 0;',
                            },
                            events: {'input': (e) => setState(() => _bio = getInputValue(e))},
                            [Component.text(_bio)]
                        )
                      ]),
                      div([
                        span([Component.text('Profile Photo URL')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                        input(
                          key: const ValueKey('main-photo-url'),
                          attributes: {'type': 'text', 'placeholder': 'https://example.com/avatar.jpg', 'value': _photoUrl, 'style': 'margin-bottom: 0; background: white;'},
                          events: {'input': (e) => setState(() => _photoUrl = getInputValue(e))},
                        )
                      ]),
                    ]),
                    div([], attributes: const {'style': 'height: 1px; background: #eee; margin: 16px 0;'}),

                    // --- SECTION 1B: BUSINESS PUBLIC ACCESS & HOURS ---
                    if (_profileType == 'business') ...[
                      _buildBusinessHoursSection(),
                      div([], attributes: const {'style': 'height: 1px; background: #eee; margin: 16px 0;'}),
                    ],

                    // --- SECTION 2: PROFILE MANAGERS (MANAGED PROFILES ONLY) ---
                    if (_isManaged) ...[
                      _buildManagersSection(),
                      div([], attributes: const {'style': 'height: 1px; background: #eee; margin: 16px 0;'}),
                    ],

                    // --- SECTION 3: SOCIAL MEDIA HANDLES ---
                    _buildExternalSocialsSection(),
                    div([], attributes: const {'style': 'height: 1px; background: #eee; margin: 16px 0;'}),

                    // --- SECTION 4: PERSONAL & MAILING DETAILS ---
                    div(
                      classes: 'flex-row justify-between items-center mb-3 mt-0',
                      attributes: const {
                        'style': 'display: flex; flex-direction: row; justify-content: space-between; align-items: center; width: 100%; flex-wrap: wrap; gap: 8px;'
                      },
                      [
                        h2(
                          [
                            Component.text(
                                  () {
                                switch (_addressVisibility) {
                                  case 'address':
                                    return 'PERSONAL & MAILING DETAILS - FULL ADDRESS PUBLIC';
                                  case 'city':
                                    return 'PERSONAL & MAILING DETAILS - CITY & STATE PUBLIC';
                                  case 'state':
                                    return 'PERSONAL & MAILING DETAILS - STATE PUBLIC';
                                  case 'private':
                                  default:
                                    return 'PERSONAL & MAILING DETAILS - NOT DISPLAYED PUBLICLY';
                                }
                              }(),
                            )
                          ],
                          classes: 'text-xs font-bold text-gray uppercase tracking-wider mb-0 mt-0',
                          attributes: const {'style': 'margin: 0; font-size: 11px;'},
                        ),
                        // 4-Option Segmented Button: [address | city | state | private] defaulting to private
                        SegmentedButton<String>(
                          segments: const ['address', 'city', 'state', 'private'],
                          selected: _addressVisibility,
                          labelBuilder: (val) => val,
                          showSelectedCheckmark: true,
                          onSelectionChanged: (val) {
                            setState(() {
                              _addressVisibility = val;
                            });
                          },
                        ),
                      ],
                    ),
                    if (!_isManaged &&
                        (getCurrentUserId() == _editingUid) &&
                        (getCurrentUserEmail() ?? '').isNotEmpty)
                      _buildEmailVerificationCard(),
                    div(classes: 'flex-col gap-3 w-full mb-6', [
                      div(classes: 'flex-row gap-2', attributes: const {'style': 'display: flex; gap: 8px; width: 100%;'}, [
                        div(classes: 'flex-1', [
                          span([Component.text('First Name')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                          input(
                            key: const ValueKey('main-first-name'),
                            attributes: {'type': 'text', 'placeholder': 'First Name', 'value': _firstName, 'style': 'margin-bottom: 0; background: white;'},
                            events: {'input': (e) => setState(() => _firstName = getInputValue(e))},
                          )
                        ]),
                        div(classes: 'flex-1', [
                          span([Component.text('Last Name')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                          input(
                            key: const ValueKey('main-last-name'),
                            attributes: {'type': 'text', 'placeholder': 'Last Name', 'value': _lastName, 'style': 'margin-bottom: 0; background: white;'},
                            events: {'input': (e) => setState(() => _lastName = getInputValue(e))},
                          )
                        ]),
                      ]),
                      div([
                        span([Component.text('Street Address Line 1')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                        input(
                          key: const ValueKey('main-street1'),
                          attributes: {'type': 'text', 'placeholder': '123 Main St', 'value': _street1, 'style': 'margin-bottom: 0; background: white;'},
                          events: {'input': (e) => setState(() => _street1 = getInputValue(e))},
                        )
                      ]),
                      div([
                        span([Component.text('Street Address Line 2')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                        input(
                          key: const ValueKey('main-street2'),
                          attributes: {'type': 'text', 'placeholder': 'Apt / Suite / Unit', 'value': _street2, 'style': 'margin-bottom: 0; background: white;'},
                          events: {'input': (e) => setState(() => _street2 = getInputValue(e))},
                        )
                      ]),
                      div(classes: 'flex-row gap-2', attributes: const {'style': 'display: flex; gap: 8px; width: 100%;'}, [
                        div(classes: 'flex-1', [
                          span([Component.text('City')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                          input(
                            key: const ValueKey('main-city'),
                            attributes: {'type': 'text', 'placeholder': 'City', 'value': _city, 'style': 'margin-bottom: 0; background: white;'},
                            events: {'input': (e) => setState(() => _city = getInputValue(e))},
                          )
                        ]),
                        div(classes: 'flex-1', [
                          span([Component.text('State / Province')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                          input(
                            key: const ValueKey('main-state'),
                            attributes: {'type': 'text', 'placeholder': 'State', 'value': _state, 'style': 'margin-bottom: 0; background: white;'},
                            events: {'input': (e) => setState(() => _state = getInputValue(e))},
                          )
                        ]),
                      ]),
                      div(classes: 'flex-row gap-2', attributes: const {'style': 'display: flex; gap: 8px; width: 100%;'}, [
                        div(classes: 'flex-1', [
                          span([Component.text('ZIP / Postal Code')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                          input(
                            key: const ValueKey('main-zip'),
                            attributes: {'type': 'text', 'placeholder': 'ZIP Code', 'value': _zipCode, 'style': 'margin-bottom: 0; background: white;'},
                            events: {'input': (e) => setState(() => _zipCode = getInputValue(e))},
                          )
                        ]),
                        div(classes: 'flex-1', [
                          span([Component.text('Country')], classes: 'text-xs font-bold text-gray-600 block mb-1'),
                          input(
                            key: const ValueKey('main-country'),
                            attributes: {'type': 'text', 'placeholder': 'Country', 'value': _country, 'style': 'margin-bottom: 0; background: white;'},
                            events: {'input': (e) => setState(() => _country = getInputValue(e))},
                          )
                        ]),
                      ]),
                    ]),

                    // Status Message Feedback Bar
                    if (_statusMessage != null)
                      p(
                        [Component.text(_statusMessage!)],
                        classes: _isError ? 'text-xs font-bold text-red-500 mb-3' : 'text-xs font-bold text-green-600 mb-3',
                        attributes: {
                          'style': 'color: ${_isError ? "#ef4444" : "#16a34a"}; margin-bottom: 12px; font-weight: bold; text-align: center;'
                        },
                      ),

                    // Action Button Bar
                    div(
                      classes: 'flex-row justify-end gap-3 mt-4',
                      attributes: const {'style': 'display: flex; justify-content: flex-end; gap: 12px; margin-top: 16px;'},
                      [
                        button(
                          [Component.text('cancel')],
                          classes: 'profile-btn',
                          attributes: const {
                            'type': 'button',
                            'style': 'padding: 10px 20px; font-size: 12px; font-weight: bold; border: 1px solid #ccc; background: white; cursor: pointer;'
                          },
                          events: {
                            'click': (e) {
                              if (_username.isNotEmpty) {
                                Router.of(context).push('/@$_username');
                              } else {
                                Router.of(context).push('/profile');
                              }
                            }
                          },
                        ),
                        button(
                          [Component.text(_saving ? 'saving...' : 'save changes')],
                          classes: 'btn-primary nav-pill mb-0',
                          attributes: {
                            'type': 'button',
                            'style': 'padding: 10px 24px; font-size: 12px; font-weight: bold; background-color: #6750A4; border: none; border-radius: 50px; color: white; cursor: pointer;',
                            if (_saving) 'disabled': 'true',
                          },
                          events: {
                            'click': (e) => _saveProfile(),
                          },
                        )
                      ],
                    ),
                    ],
                    if (!_isManaged && getCurrentUserId() == _editingUid) ...[
                      div([], attributes: const {'style': 'height: 1px; background: #eee; margin: 24px 0 8px 0;'}),
                      const AccountSecurityPanel(),
                    ],
                  ],
                )
              ],
            )
          ],
        )
      ],
    );
  }

  Component _buildManagersSection() {
    final List<Map<String, dynamic>> filtered = _managerSearchResults;

    return div(
      classes: 'flex-col',
      attributes: const {
        'style': 'position: relative; width: 100%; box-sizing: border-box;'
      },
      [
        div(
          attributes: const {
            'style': 'display: flex; justify-content: space-between; align-items: baseline; margin-bottom: 6px;'
          },
          [
            h2(
              [Component.text('PROFILE MANAGERS')],
              classes: 'text-xs font-bold text-gray uppercase tracking-wider mb-0 mt-0',
              attributes: const {'style': 'margin: 0;'},
            ),
            span(
              [Component.text('${_managers.length} assigned')],
              attributes: const {'style': 'font-size: 10px; color: #888;'},
            ),
          ],
        ),
        p(
          [Component.text('Users authorized to edit this managed profile, update historical metadata, and curate associated assets.')],
          classes: 'text-xs text-gray-500 mb-3',
          attributes: const {'style': 'margin: 0 0 10px 0; font-size: 11px; color: #666;'},
        ),
        // Selected Manager Chips Container
        if (_managers.isNotEmpty)
          div(
            attributes: const {
              'style': 'display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 10px; width: 100%; box-sizing: border-box;'
            },
            [
              for (var uid in _managers) _buildManagerChip(uid),
            ],
          ),
        // Dropdown Search Input Trigger
        div(
          attributes: const {
            'style': 'position: relative; width: 100%; box-sizing: border-box;'
          },
          [
            input(
              attributes: {
                'type': 'text',
                'placeholder': 'search user or @handle to add manager...',
                'value': _managerSearchQuery,
                'style': 'width: 100%; padding: 8px 12px; border: 1px solid #ccc; border-radius: 6px; box-sizing: border-box; font-size: 12px; background: white; outline: none; margin-bottom: 0;',
              },
              events: {
                'focus': (e) => _openManagerDropdown(),
                'input': (e) => _onManagerSearchInput(getInputValue(e)),
              },
            ),
            if (_managerDropdownOpen)
              button(
                [span([Component.text('close')], classes: 'material-symbols-outlined', attributes: const {'style': 'font-size: 16px;'})],
                attributes: const {
                  'type': 'button',
                  'style': 'position: absolute; right: 8px; top: 50%; transform: translateY(-50%); border: none; background: transparent; cursor: pointer; color: #888; padding: 2px;'
                },
                events: {'click': (e) => setState(() => _managerDropdownOpen = false)},
              ),
          ],
        ),
        // Backdrop to dismiss dropdown on click outside
        if (_managerDropdownOpen)
          div(
            attributes: const {
              'style': 'position: fixed; top: 0; left: 0; right: 0; bottom: 0; z-index: 99;'
            },
            events: {'click': (e) => setState(() => _managerDropdownOpen = false)},
            [],
          ),
        // Dropdown Results Menu
        if (_managerDropdownOpen)
          div(
            attributes: const {
              'style': 'position: absolute; top: calc(100% + 4px); left: 0; right: 0; max-height: 220px; overflow-y: auto; background: white; border: 1px solid #ccc; border-radius: 6px; box-shadow: 0 4px 12px rgba(0,0,0,0.15); z-index: 100; box-sizing: border-box;'
            },
            [
              if (filtered.isEmpty)
                div(
                  [Component.text('no matching users found.')],
                  attributes: const {
                    'style': 'padding: 12px; font-size: 11px; color: #888; font-style: italic; text-align: center;'
                  },
                )
              else
                for (var profile in filtered) _buildProfileOptionRow(profile),
            ],
          ),
      ],
    );
  }

  Component _buildManagerChip(String uid) {
    final profile = _hydratedManagers[uid] ??
        ProfileSearchService.getCached(uid) ??
        {'displayName': uid, 'username': ''};
    final String displayName = (profile['displayName'] ?? '').toString().isNotEmpty
        ? profile['displayName']
        : (profile['username'] ?? uid);
    final String? photoUrl = profile['photoUrl'];
    final bool canRemove = _managers.length > 1;

    return div(
      attributes: const {
        'style': 'display: inline-flex; align-items: center; gap: 6px; background: #E8DEF8; color: #1D192B; border: 1px solid #D0BCFF; border-radius: 16px; padding: 2px 8px 2px 4px; font-size: 11px; font-weight: 500;'
      },
      [
        div(
          attributes: const {
            'style': 'width: 20px; height: 20px; border-radius: 50%; overflow: hidden; background: #fff; display: flex; align-items: center; justify-content: center; flex-shrink: 0;'
          },
          [
            if (photoUrl != null && photoUrl.isNotEmpty)
              img(src: photoUrl, attributes: const {'style': 'width: 100%; height: 100%; object-fit: cover;'})
            else
              span([Component.text(displayName.isNotEmpty ? displayName[0].toUpperCase() : '?')],
                  attributes: const {'style': 'font-size: 10px; font-weight: bold; color: #6750A4;'}),
          ],
        ),
        span([Component.text(displayName)]),
        if (canRemove)
          button(
            [span([Component.text('close')], classes: 'material-symbols-outlined', attributes: const {'style': 'font-size: 14px;'})],
            attributes: const {
              'type': 'button',
              'title': 'Remove manager',
              'style': 'border: none; background: transparent; cursor: pointer; color: #1D192B; padding: 0; display: inline-flex; align-items: center;'
            },
            events: {
              'click': (e) {
                setState(() {
                  _managers.remove(uid);
                });
              }
            },
          ),
      ],
    );
  }

  Component _buildProfileOptionRow(Map<String, dynamic> profile) {
    final String uid = profile['uid'] ?? profile['id'] ?? '';
    final String displayName = profile['displayName'] ?? profile['username'] ?? 'User';
    final String username = profile['username'] ?? '';
    final String? photoUrl = profile['photoUrl'];
    final bool isSelected = _managers.contains(uid);

    return div(
      attributes: {
        'style':
        'display: flex; align-items: center; justify-content: space-between; padding: 8px 12px; cursor: pointer; border-bottom: 1px solid #f0f0f0; transition: background 0.15s; '
            'background: ${isSelected ? "rgba(103, 80, 164, 0.08)" : "white"};'
      },
      events: {
        'click': (e) {
          setState(() {
            if (uid.isNotEmpty) {
              _hydratedManagers[uid] = profile;
            }
            if (isSelected) {
              if (_managers.length > 1) {
                _managers.remove(uid);
              }
            } else {
              _managers.add(uid);
            }
          });
        }
      },
      [
        div(
          attributes: const {'style': 'display: flex; align-items: center; gap: 8px; overflow: hidden;'},
          [
            div(
              attributes: const {
                'style': 'width: 26px; height: 26px; border-radius: 50%; overflow: hidden; background: #eee; display: flex; align-items: center; justify-content: center; flex-shrink: 0;'
              },
              [
                if (photoUrl != null && photoUrl.isNotEmpty)
                  img(src: photoUrl, attributes: const {'style': 'width: 100%; height: 100%; object-fit: cover;'})
                else
                  span([Component.text(displayName.isNotEmpty ? displayName[0].toUpperCase() : '?')],
                      attributes: const {'style': 'font-size: 11px; font-weight: bold; color: #666;'}),
              ],
            ),
            div(
              attributes: const {'style': 'display: flex; flex-direction: column; text-align: left; overflow: hidden;'},
              [
                span([Component.text(displayName)],
                    attributes: const {'style': 'font-size: 12px; font-weight: bold; color: black; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;'}),
                if (username.isNotEmpty)
                  span([Component.text('@$username')],
                      attributes: const {'style': 'font-size: 10px; color: #666; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;'}),
              ],
            ),
          ],
        ),
        span(
          classes: 'material-symbols-outlined',
          attributes: {
            'style': 'font-size: 18px; color: ${isSelected ? "#6750A4" : "#ccc"};'
          },
          [Component.text(isSelected ? 'check_box' : 'check_box_outline_blank')],
        ),
      ],
    );
  }

  Component _buildExistingBusinessNoticeCard() {
    final biz = _existingBusinessProfile!;
    final String bizUid = (biz['uid'] ?? biz['id'] ?? '').toString();
    final String bizUsername = (biz['username'] ?? '').toString().trim();
    final String bizDisplayName =
        (biz['displayName'] ?? bizUsername).toString().trim();
    final String bizEditPath = bizUsername.isNotEmpty
        ? '/@$bizUsername/edit-info'
        : '/edit-info?userId=$bizUid';

    return div(
      attributes: const {
        'style': 'border: 1px solid #D0BCFF; border-radius: 8px; padding: 16px; background: rgba(232, 222, 248, 0.2); display: flex; flex-direction: column; gap: 10px; margin-bottom: 12px;'
      },
      [
        h3(
          [Component.text('Business Managed Profile Already Created')],
          attributes: const {'style': 'margin: 0; font-size: 14px; font-weight: bold; color: #1D192B;'},
        ),
        p(
          [
            Component.text(
              'You already have a managed business profile: $bizDisplayName (@$bizUsername). Only one business managed profile can be created per account.',
            ),
          ],
          attributes: const {'style': 'margin: 0; font-size: 12px; color: #4b5563; line-height: 1.45;'},
        ),
        div(
          attributes: const {'style': 'display: flex; gap: 10px; flex-wrap: wrap; margin-top: 4px;'},
          [
            a(
              [Component.text('edit @$bizUsername')],
              href: bizEditPath,
              classes: 'btn-primary nav-pill mb-0',
              attributes: const {
                'style': 'display: inline-flex; align-items: center; padding: 8px 16px; font-size: 12px; font-weight: bold; background-color: #6750A4; border: none; border-radius: 50px; color: white; text-decoration: none; cursor: pointer;',
              },
              events: {
                'click': (dynamic e) {
                  try {
                    e.preventDefault();
                  } catch (_) {}
                  Router.of(context).push(bizEditPath);
                },
              },
            ),
            if (_initialUsername.isNotEmpty)
              a(
                [Component.text('view in managed profiles')],
                href: '/@$_initialUsername/settings/managed_profiles',
                classes: 'profile-btn',
                attributes: const {
                  'style': 'display: inline-flex; align-items: center; padding: 8px 14px; font-size: 12px; font-weight: bold; border: 1px solid #ccc; background: white; color: #374151; text-decoration: none; cursor: pointer;',
                },
                events: {
                  'click': (dynamic e) {
                    try {
                      e.preventDefault();
                    } catch (_) {}
                    Router.of(context).push('/@$_initialUsername/settings/managed_profiles');
                  },
                },
              ),
            button(
              [Component.text('back to person profile')],
              classes: 'profile-btn',
              attributes: const {
                'type': 'button',
                'style': 'padding: 8px 14px; font-size: 12px; font-weight: bold; border: 1px solid #ccc; background: white; color: #374151; cursor: pointer;',
              },
              events: {
                'click': (_) => setState(() {
                  _profileType = 'person';
                  _statusMessage = null;
                  _isError = false;
                }),
              },
            ),
          ],
        ),
      ],
    );
  }

  Component _buildBusinessHoursSection() {
    final bool isOpenToPublic = _activeIsOpenToPublic;
    final String keyPrefix = _isCreatingBusinessManagedProfile ? 'biz' : 'main';

    return div(
      classes: 'flex-col w-full mb-2',
      attributes: const {'style': 'width: 100%; box-sizing: border-box;'},
      [
        h2(
          [Component.text('BUSINESS ACCESS & HOURS')],
          classes: 'text-xs font-bold text-gray uppercase tracking-wider mb-3 mt-0',
        ),
        div(
          attributes: {
            'style':
            'display: flex; align-items: center; gap: 8px; padding: 10px 12px; '
                'border: 1px solid ${isOpenToPublic ? "#D0BCFF" : "#e5e7eb"}; '
                'border-radius: 8px; '
                'background-color: ${isOpenToPublic ? "rgba(232, 222, 248, 0.25)" : "#fafafa"}; '
                'margin-bottom: ${isOpenToPublic ? "14px" : "0"}; '
                'box-sizing: border-box;',
          },
          [
            input(
              key: ValueKey('$keyPrefix-open-to-public-check-$isOpenToPublic'),
              type: InputType.checkbox,
              attributes: {
                'id': 'edit-info-open-to-public-checkbox',
                if (isOpenToPublic) 'checked': 'true',
                'style':
                'width: 16px; height: 16px; margin: 0; padding: 0; cursor: pointer; accent-color: #6750A4; flex-shrink: 0;',
              },
              events: {
                'change': (e) {
                  setState(() {
                    if (_isCreatingBusinessManagedProfile) {
                      _bizIsOpenToPublic = !_bizIsOpenToPublic;
                    } else {
                      _isOpenToPublic = !_isOpenToPublic;
                    }
                  });
                },
              },
            ),
            label(
              attributes: const {
                'for': 'edit-info-open-to-public-checkbox',
                'style':
                'font-size: 13px; font-weight: 600; color: #1D192B; cursor: pointer; user-select: none;',
              },
              [Component.text('Open to the public')],
            ),
          ],
        ),
        if (isOpenToPublic)
          div(
            attributes: const {
              'style':
              'border: 1px solid #e5e7eb; border-radius: 8px; padding: 12px; background-color: #fafafa; box-sizing: border-box; width: 100%;',
            },
            [
              div(
                attributes: const {
                  'style':
                  'display: grid; grid-template-columns: minmax(115px, 1.2fr) 1fr 1fr; gap: 8px; align-items: center; margin-bottom: 8px; padding: 0 2px;',
                },
                [
                  span(
                    [Component.text('DAY')],
                    attributes: const {
                      'style':
                      'font-size: 10px; font-weight: bold; color: #666; letter-spacing: 0.5px;',
                    },
                  ),
                  span(
                    [Component.text('OPEN')],
                    attributes: const {
                      'style':
                      'font-size: 10px; font-weight: bold; color: #666; letter-spacing: 0.5px;',
                    },
                  ),
                  span(
                    [Component.text('CLOSE')],
                    attributes: const {
                      'style':
                      'font-size: 10px; font-weight: bold; color: #666; letter-spacing: 0.5px;',
                    },
                  ),
                ],
              ),
              div(
                attributes: const {
                  'style': 'display: flex; flex-direction: column; gap: 8px;',
                },
                [
                  for (final day in kBusinessDaysOfWeek)
                    _buildBusinessDayRow(day),
                ],
              ),
            ],
          ),
      ],
    );
  }

  Component _buildExternalSocialsSection() {
    final bool isBiz = _isCreatingBusinessManagedProfile;
    final String keyPrefix = isBiz ? 'biz' : 'main';

    final String xVal = isBiz ? _bizXHandle : _xHandle;
    final bool xHidden = isBiz ? _bizXHandleHidden : _xHandleHidden;
    final String igVal = isBiz ? _bizInstagramHandle : _instagramHandle;
    final bool igHidden = isBiz ? _bizInstagramHandleHidden : _instagramHandleHidden;
    final String ghVal = isBiz ? _bizGithubHandle : _githubHandle;
    final bool ghHidden = isBiz ? _bizGithubHandleHidden : _githubHandleHidden;
    final String wikiTitleVal = isBiz ? _bizWikipediaTitle : _wikipediaTitle;
    final String wikiUrlVal = isBiz ? _bizWikipediaUrl : _wikipediaUrl;
    final bool wikiHidden = isBiz ? _bizWikipediaHidden : _wikipediaHidden;

    return div(
      classes: 'flex-col w-full mb-6',
      attributes: const {'style': 'width: 100%; box-sizing: border-box;'},
      [
        h2(
          [Component.text('EXTERNAL SOCIALS')],
          classes: 'text-xs font-bold text-gray uppercase tracking-wider mb-3 mt-0',
        ),
        div(
          classes: 'flex-col gap-3 w-full',
          [
            _buildHandleSocialRow(
              keyPrefix: keyPrefix,
              fieldKey: 'x-handle',
              labelText: 'X / Twitter Handle',
              placeholder: '@handle',
              value: xVal,
              isHidden: xHidden,
              onInput: (val) => setState(() {
                if (isBiz) {
                  _bizXHandle = val;
                } else {
                  _xHandle = val;
                }
              }),
              onHiddenChanged: (next) => setState(() {
                if (isBiz) {
                  _bizXHandleHidden = next;
                } else {
                  _xHandleHidden = next;
                }
              }),
            ),
            _buildHandleSocialRow(
              keyPrefix: keyPrefix,
              fieldKey: 'ig-handle',
              labelText: 'Instagram Handle',
              placeholder: '@handle',
              value: igVal,
              isHidden: igHidden,
              onInput: (val) => setState(() {
                if (isBiz) {
                  _bizInstagramHandle = val;
                } else {
                  _instagramHandle = val;
                }
              }),
              onHiddenChanged: (next) => setState(() {
                if (isBiz) {
                  _bizInstagramHandleHidden = next;
                } else {
                  _instagramHandleHidden = next;
                }
              }),
            ),
            _buildHandleSocialRow(
              keyPrefix: keyPrefix,
              fieldKey: 'gh-handle',
              labelText: 'GitHub Handle',
              placeholder: 'username',
              value: ghVal,
              isHidden: ghHidden,
              onInput: (val) => setState(() {
                if (isBiz) {
                  _bizGithubHandle = val;
                } else {
                  _githubHandle = val;
                }
              }),
              onHiddenChanged: (next) => setState(() {
                if (isBiz) {
                  _bizGithubHandleHidden = next;
                } else {
                  _githubHandleHidden = next;
                }
              }),
            ),
            _buildWikipediaSocialRow(
              keyPrefix: keyPrefix,
              titleValue: wikiTitleVal,
              urlValue: wikiUrlVal,
              isHidden: wikiHidden,
              onTitleInput: (val) => setState(() {
                if (isBiz) {
                  _bizWikipediaTitle = val;
                } else {
                  _wikipediaTitle = val;
                }
              }),
              onUrlInput: (val) => setState(() {
                if (isBiz) {
                  _bizWikipediaUrl = val;
                } else {
                  _wikipediaUrl = val;
                }
              }),
              onHiddenChanged: (next) => setState(() {
                if (isBiz) {
                  _bizWikipediaHidden = next;
                } else {
                  _wikipediaHidden = next;
                }
              }),
            ),
          ],
        ),
      ],
    );
  }

  Component _buildSocialHideCheckbox({
    required String keyPrefix,
    required String fieldKey,
    required bool isHidden,
    required void Function(bool) onHiddenChanged,
  }) {
    final String checkboxId = '$keyPrefix-$fieldKey-hidden-checkbox';
    return div(
      attributes: const {
        'style': 'display: inline-flex; align-items: center; gap: 6px;',
      },
      [
        input(
          key: ValueKey('$keyPrefix-$fieldKey-hidden-$isHidden'),
          type: InputType.checkbox,
          attributes: {
            'id': checkboxId,
            if (isHidden) 'checked': 'true',
            'style':
                'width: 15px; height: 15px; margin: 0; padding: 0; cursor: pointer; accent-color: #6750A4; flex-shrink: 0;',
          },
          events: {
            'change': (_) => onHiddenChanged(!isHidden),
          },
        ),
        label(
          attributes: {
            'for': checkboxId,
            'style':
                'font-size: 11px; font-weight: 600; color: ${isHidden ? "#6750A4" : "#6b7280"}; cursor: pointer; user-select: none;',
          },
          [Component.text('Hide from public view')],
        ),
      ],
    );
  }

  Component _buildHandleSocialRow({
    required String keyPrefix,
    required String fieldKey,
    required String labelText,
    required String placeholder,
    required String value,
    required bool isHidden,
    required void Function(String) onInput,
    required void Function(bool) onHiddenChanged,
  }) {
    return div(
      attributes: {
        'style':
            'border: 1px solid ${isHidden ? "#D0BCFF" : "#e5e7eb"}; '
                'border-radius: 8px; padding: 10px 12px; '
                'background-color: ${isHidden ? "rgba(232, 222, 248, 0.18)" : "#fafafa"}; '
                'box-sizing: border-box;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; flex-direction: row; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; margin-bottom: 6px;',
          },
          [
            span(
              [Component.text(labelText)],
              classes: 'text-xs font-bold text-gray-600',
            ),
            _buildSocialHideCheckbox(
              keyPrefix: keyPrefix,
              fieldKey: fieldKey,
              isHidden: isHidden,
              onHiddenChanged: onHiddenChanged,
            ),
          ],
        ),
        input(
          key: ValueKey('$keyPrefix-$fieldKey'),
          attributes: {
            'type': 'text',
            'placeholder': placeholder,
            'value': value,
            'style': 'margin-bottom: 0; background: white;',
          },
          events: {'input': (e) => onInput(getInputValue(e))},
        ),
      ],
    );
  }

  Component _buildWikipediaSocialRow({
    required String keyPrefix,
    required String titleValue,
    required String urlValue,
    required bool isHidden,
    required void Function(String) onTitleInput,
    required void Function(String) onUrlInput,
    required void Function(bool) onHiddenChanged,
  }) {
    return div(
      attributes: {
        'style':
            'border: 1px solid ${isHidden ? "#D0BCFF" : "#e5e7eb"}; '
                'border-radius: 8px; padding: 10px 12px; '
                'background-color: ${isHidden ? "rgba(232, 222, 248, 0.18)" : "#fafafa"}; '
                'box-sizing: border-box;',
      },
      [
        div(
          attributes: const {
            'style':
                'display: flex; flex-direction: row; justify-content: space-between; align-items: center; gap: 8px; flex-wrap: wrap; margin-bottom: 8px;',
          },
          [
            span(
              [Component.text('Wikipedia')],
              classes: 'text-xs font-bold text-gray-600',
            ),
            _buildSocialHideCheckbox(
              keyPrefix: keyPrefix,
              fieldKey: 'wikipedia',
              isHidden: isHidden,
              onHiddenChanged: onHiddenChanged,
            ),
          ],
        ),
        div(
          classes: 'flex-row gap-2',
          attributes: const {
            'style': 'display: flex; gap: 8px; width: 100%; flex-wrap: wrap;',
          },
          [
            div(
              classes: 'flex-1',
              attributes: const {'style': 'min-width: 160px; flex: 1;'},
              [
                span(
                  [Component.text('Title')],
                  classes: 'text-xs font-bold text-gray-600 block mb-1',
                ),
                input(
                  key: ValueKey('$keyPrefix-wikipedia-title'),
                  attributes: {
                    'type': 'text',
                    'placeholder': 'Article or page title',
                    'value': titleValue,
                    'style': 'margin-bottom: 0; background: white;',
                  },
                  events: {'input': (e) => onTitleInput(getInputValue(e))},
                ),
              ],
            ),
            div(
              classes: 'flex-1',
              attributes: const {'style': 'min-width: 220px; flex: 2;'},
              [
                span(
                  [Component.text('URL')],
                  classes: 'text-xs font-bold text-gray-600 block mb-1',
                ),
                input(
                  key: ValueKey('$keyPrefix-wikipedia-url'),
                  attributes: {
                    'type': 'url',
                    'placeholder': 'https://en.wikipedia.org/wiki/...',
                    'value': urlValue,
                    'style': 'margin-bottom: 0; background: white;',
                  },
                  events: {'input': (e) => onUrlInput(getInputValue(e))},
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Component _buildBusinessDayRow(String day) {
    final hoursMap = _activeBusinessHours;
    final resetMap = _activeDayResetVersion;
    final String keyPrefix = _isCreatingBusinessManagedProfile ? 'biz' : 'main';
    final dayHours = hoursMap[day] ?? const BusinessDayHours();
    final dayLabel = kBusinessDayLabels[day] ?? day;
    final resetVer = resetMap[day] ?? 0;
    final checkboxId = '$keyPrefix-biz-hours-day-$day';

    return div(
      attributes: const {
        'style':
        'display: grid; grid-template-columns: minmax(115px, 1.2fr) 1fr 1fr; gap: 8px; align-items: center;',
      },
      [
        div(
          attributes: const {
            'style': 'display: flex; align-items: center; gap: 8px;',
          },
          [
            input(
              key: ValueKey('$keyPrefix-biz-day-check-$day-${dayHours.isOpen}'),
              type: InputType.checkbox,
              attributes: {
                'id': checkboxId,
                if (dayHours.isOpen) 'checked': 'true',
                'style':
                'width: 15px; height: 15px; margin: 0; padding: 0; cursor: pointer; accent-color: #6750A4; flex-shrink: 0;',
              },
              events: {
                'change': (e) {
                  setState(() {
                    final nextOpen = !dayHours.isOpen;
                    if (!nextOpen) {
                      hoursMap[day] = const BusinessDayHours(
                        isOpen: false,
                        open: '',
                        close: '',
                      );
                      resetMap[day] = resetVer + 1;
                    } else {
                      hoursMap[day] = dayHours.copyWith(isOpen: true);
                    }
                  });
                },
              },
            ),
            label(
              attributes: {
                'for': checkboxId,
                'style':
                'font-size: 12px; font-weight: ${dayHours.isOpen ? "600" : "500"}; '
                    'color: ${dayHours.isOpen ? "#1D192B" : "#6b7280"}; cursor: pointer; user-select: none;',
              },
              [Component.text(dayLabel)],
            ),
          ],
        ),
        input(
          key: ValueKey('$keyPrefix-biz-day-open-$day-$resetVer'),
          attributes: {
            'type': 'text',
            'placeholder': dayHours.isOpen ? '9:00 AM' : 'Closed',
            'value': dayHours.open,
            'style':
            'width: 100%; padding: 7px 10px; margin-bottom: 0; font-size: 12px; border-radius: 6px; '
                'border: 1px solid ${dayHours.isOpen ? "#ccc" : "#e5e7eb"}; '
                'background-color: ${dayHours.isOpen ? "white" : "#f3f4f6"}; '
                'color: ${dayHours.isOpen ? "#111827" : "#6b7280"}; box-sizing: border-box;',
          },
          events: {
            'input': (e) {
              final val = getInputValue(e);
              setState(() {
                final current = hoursMap[day] ?? const BusinessDayHours();
                hoursMap[day] = current.copyWith(
                  open: val,
                  isOpen: current.isOpen || val.trim().isNotEmpty,
                );
              });
            },
          },
        ),
        input(
          key: ValueKey('$keyPrefix-biz-day-close-$day-$resetVer'),
          attributes: {
            'type': 'text',
            'placeholder': dayHours.isOpen ? '5:00 PM' : 'Closed',
            'value': dayHours.close,
            'style':
            'width: 100%; padding: 7px 10px; margin-bottom: 0; font-size: 12px; border-radius: 6px; '
                'border: 1px solid ${dayHours.isOpen ? "#ccc" : "#e5e7eb"}; '
                'background-color: ${dayHours.isOpen ? "white" : "#f3f4f6"}; '
                'color: ${dayHours.isOpen ? "#111827" : "#6b7280"}; box-sizing: border-box;',
          },
          events: {
            'input': (e) {
              final val = getInputValue(e);
              setState(() {
                final current = hoursMap[day] ?? const BusinessDayHours();
                hoursMap[day] = current.copyWith(
                  close: val,
                  isOpen: current.isOpen || val.trim().isNotEmpty,
                );
              });
            },
          },
        ),
      ],
    );
  }

  Future<void> _handleSendVerificationEmail() async {
    if (_sendingVerification) return;
    setState(() {
      _sendingVerification = true;
      _verificationFeedback = null;
      _verificationFeedbackIsError = false;
    });
    try {
      final result = await sendEmailVerificationFirebase();
      if (!mounted) return;
      if (result == 'already_verified') {
        setState(() {
          _emailVerified = true;
          _sendingVerification = false;
          _verificationFeedback = 'Your email is already verified.';
          _verificationFeedbackIsError = false;
        });
      } else {
        setState(() {
          _sendingVerification = false;
          _verificationFeedback = 'Verification email sent. Please check your inbox and spam folder.';
          _verificationFeedbackIsError = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      final lower = e.toString().toLowerCase();
      setState(() {
        _sendingVerification = false;
        _verificationFeedbackIsError = true;
        _verificationFeedback = lower.contains('too-many-requests')
            ? 'Verification email was sent recently. Please wait a minute before trying again.'
            : 'Could not send verification email right now.';
      });
    }
  }

  Future<void> _handleRefreshVerificationStatus() async {
    if (_refreshingVerification) return;
    setState(() {
      _refreshingVerification = true;
      _verificationFeedback = null;
      _verificationFeedbackIsError = false;
    });
    try {
      final verified = await reloadAndCheckEmailVerified();
      if (!mounted) return;
      setState(() {
        _emailVerified = verified;
        _refreshingVerification = false;
        _verificationFeedback = verified
            ? 'Email verified!'
            : 'Not verified yet — click the link in your verification email, then refresh.';
        _verificationFeedbackIsError = !verified;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _refreshingVerification = false;
        _verificationFeedback = 'Could not refresh verification status.';
        _verificationFeedbackIsError = true;
      });
    }
  }

  Component _buildEmailVerificationCard() {
    final email = getCurrentUserEmail() ?? '';
    return div(
      attributes: const {
        'style': 'width: 100%; box-sizing: border-box; padding: 10px 12px; margin-bottom: 12px; '
            'border-radius: 8px; border: 1px solid #e5e7eb; background: #fafafa; '
            'display: flex; flex-direction: column; gap: 8px;'
      },
      [
        div(
          attributes: const {
            'style': 'display: flex; flex-direction: row; align-items: center; justify-content: space-between; flex-wrap: wrap; gap: 8px;'
          },
          [
            div(
              attributes: const {'style': 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap;'},
              [
                span(
                  [Component.text(email)],
                  attributes: const {'style': 'font-size: 12px; font-weight: 600; color: #1f2937;'},
                ),
                span(
                  [Component.text(_emailVerified ? 'Verified' : 'Unverified')],
                  attributes: {
                    'style': _emailVerified
                        ? 'font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 999px; background: #dcfce7; color: #166534;'
                        : 'font-size: 11px; font-weight: 700; padding: 2px 8px; border-radius: 999px; background: #fef3c7; color: #92400e;',
                  },
                ),
              ],
            ),
            if (!_emailVerified)
              div(
                attributes: const {'style': 'display: flex; align-items: center; gap: 8px; flex-wrap: wrap;'},
                [
                  button(
                    [Component.text(_sendingVerification ? 'sending...' : 'resend verification email')],
                    attributes: {
                      'type': 'button',
                      if (_sendingVerification) 'disabled': 'true',
                      'style': 'padding: 5px 12px; font-size: 11px; font-weight: 700; border-radius: 999px; '
                          'border: none; background: #6750A4; color: white; cursor: pointer;',
                    },
                    events: {'click': (_) => _handleSendVerificationEmail()},
                  ),
                  button(
                    [Component.text(_refreshingVerification ? 'checking...' : 'refresh status')],
                    attributes: {
                      'type': 'button',
                      if (_refreshingVerification) 'disabled': 'true',
                      'style': 'padding: 5px 10px; font-size: 11px; font-weight: 600; border-radius: 999px; '
                          'border: 1px solid #d1d5db; background: white; color: #374151; cursor: pointer;',
                    },
                    events: {'click': (_) => _handleRefreshVerificationStatus()},
                  ),
                ],
              ),
          ],
        ),
        if (_verificationFeedback != null)
          p(
            [Component.text(_verificationFeedback!)],
            attributes: {
              'style': 'margin: 0; font-size: 11px; font-weight: 600; '
                  'color: ${_verificationFeedbackIsError ? "#b45309" : "#15803d"};',
            },
          ),
      ],
    );
  }
}