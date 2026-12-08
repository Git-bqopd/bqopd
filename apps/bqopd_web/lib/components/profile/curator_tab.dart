import 'dart:async';
import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../../utils/web_firebase_interop.dart';
import '../../utils/web_shortcode_service.dart';
import '../../repositories/repositories.dart';
import '../editor/modals/confirm_modal.dart';
import '../fanzine_thumbnail_card.dart';
import 'curator_upload_helper.dart';
import 'curator_entities_directory.dart';

/// Local utility to normalize handles inside the curator scope consistently with settings and database.
String normalizeHandle(String input) {
  return input
      .trim()
      .toLowerCase()
      .replaceAll(' ', '-')
      .replaceAll(RegExp(r'[^a-z0-9_-]'), '');
}

/// Helper to format dates dynamically based on precision mode and estimated guess toggle.
String formatDisplayDate(String? dateStr, String? mode, bool isGuess) {
  return formatThumbnailDate(dateStr, mode, isGuess);
}

/// Curator Tab containing review lists, queue allocations, and baseline parameters.
class ProfileCuratorTab extends StatefulComponent {
  final String targetUserId;
  final IUserRepository userRepository;
  final String? initialSubTab;
  final ValueChanged<String>? onSubTabChanged;

  const ProfileCuratorTab({
    required this.targetUserId,
    required this.userRepository,
    this.initialSubTab,
    this.onSubTabChanged,
    super.key,
  });

  @override
  State<ProfileCuratorTab> createState() => _ProfileCuratorTabState();
}

class _ProfileCuratorTabState extends State<ProfileCuratorTab> {
  // 0: curator, 1: curator list, 2: entities, 3: ai training data
  int _activeSubTab = 0;
  bool _showCatalogModal = false;
  bool _showIndicia = false;
  List<Map<String, dynamic>> _userWorks = [];
  bool _loadingWorks = true;
  StreamSubscription? _worksSub;
  FirebaseSubscription? _worksFirebaseSub;

  List<Map<String, dynamic>> _aiTrainingData = [];
  bool _loadingTraining = true;
  StreamSubscription? _trainingSub;
  FirebaseSubscription? _trainingFirebaseSub;

  // Real-time error page counting
  Map<String, int> _fanzineErrorCounts = {};
  final Map<String, FirebaseSubscription> _fanzinePagesSubscriptions = {};

  // Status Message
  String _uploadStatusMessage = '';
  bool _isMigratingLegacy = false;

  // Deletion and Dialog confirmation modal states
  String? _pendingDeleteId;
  String? _pendingDeleteTitle;

  @override
  void initState() {
    super.initState();
    _resolveActiveSubTab();
    if (kIsWeb) {
      Future.microtask(() {
        if (mounted) {
          _listenToWorks();
          _listenToTrainingData();
        }
      });
    }
  }

  void _resolveActiveSubTab() {
    if (component.initialSubTab != null) {
      switch (component.initialSubTab) {
        case 'curator':
        case 'queue':
          _activeSubTab = 0;
          break;
        case 'curator_list':
        case 'curator-list':
        case 'list':
          _activeSubTab = 1;
          break;
        case 'entities':
          _activeSubTab = 2;
          break;
        case 'ai_training_data':
        case 'ai-training-data':
        case 'training':
          _activeSubTab = 3;
          break;
        default:
          _activeSubTab = 0;
      }
    }
  }

  String _getSubTabName(int index) {
    switch (index) {
      case 0:
        return 'curator';
      case 1:
        return 'curator_list';
      case 2:
        return 'entities';
      case 3:
      default:
        return 'ai_training_data';
    }
  }

  void _selectSubTab(int index) {
    setState(() => _activeSubTab = index);
    if (component.onSubTabChanged != null) {
      component.onSubTabChanged!(_getSubTabName(index));
    }
  }

  @override
  void didUpdateComponent(ProfileCuratorTab oldComponent) {
    super.didUpdateComponent(oldComponent);
    if (oldComponent.initialSubTab != component.initialSubTab) {
      _resolveActiveSubTab();
    }
    if (oldComponent.targetUserId != component.targetUserId && kIsWeb) {
      _listenToWorks();
    }
  }

  @override
  void dispose() {
    _worksSub?.cancel();
    _worksFirebaseSub?.callAsFunction();
    _trainingSub?.cancel();
    _trainingFirebaseSub?.callAsFunction();
    for (var unsub in _fanzinePagesSubscriptions.values) {
      unsub.callAsFunction();
    }
    super.dispose();
  }

  void _listenToWorks() {
    _worksSub?.cancel();
    _worksFirebaseSub?.callAsFunction();
    _worksFirebaseSub = null;
    if (component.targetUserId.trim().isEmpty) {
      setState(() {
        _userWorks = [];
        _loadingWorks = false;
      });
      return;
    }

    setState(() => _loadingWorks = true);
    final controller = StreamController<List<Map<String, dynamic>>>.broadcast();

    // Stream only fanzines whose `curators` array contains `component.targetUserId`
    _worksFirebaseSub = fsListenQuery(
      'fanzines',
      'curators',
      'array-contains',
      jsonEncode(component.targetUserId),
      '',
      false,
          (String jsonStr) {
        scheduleMicrotask(() {
          try {
            final List decoded = jsonDecode(jsonStr);
            final list = decoded.map((d) {
              final rawData = d['data'];
              final Map<String, dynamic> data =
              rawData is Map ? Map<String, dynamic>.from(rawData) : {};
              data['id'] = d['id'];
              return data;
            }).toList();
            list.sort((a, b) {
              final aT = a['creationDate'] ?? a['createdAt'] ?? '';
              final bT = b['creationDate'] ?? b['createdAt'] ?? '';
              return bT.toString().compareTo(aT.toString());
            });
            if (!controller.isClosed) {
              controller.add(list);
            }
          } catch (e) {
            print("Error streaming curator fanzines: $e");
          }
        });
      },
    );

    _worksSub = controller.stream.listen((works) {
      if (mounted) {
        setState(() {
          _userWorks = works;
          _loadingWorks = false;
        });
        _syncPageErrorObservers(works);
      }
    });
  }

  /// One-time migration helper that claims legacy unassigned ingested fanzines
  /// (`ownerId == 'system'` or missing `curators`) by adding `component.targetUserId`
  /// into their `curators` array so they appear under the `array-contains` listener.
  Future<void> _claimLegacyUnassignedIngests() async {
    final uid = component.targetUserId.trim();
    if (uid.isEmpty || _isMigratingLegacy) return;

    setState(() {
      _isMigratingLegacy = true;
      _uploadStatusMessage = 'Scanning for legacy unassigned ingests...';
    });

    try {
      final res = await fsQuery(
        'fanzines',
        'type',
        '==',
        jsonEncode('ingested'),
        '',
      );
      final List decoded = jsonDecode(res) as List;
      int migratedCount = 0;

      for (final item in decoded) {
        final String docId = (item['id'] ?? '').toString();
        if (docId.isEmpty) continue;
        final data = item['data'] as Map<String, dynamic>? ?? {};
        final String owner =
        (data['ownerId'] ?? data['editorId'] ?? data['uploaderId'] ?? '')
            .toString();
        final List editors = data['editors'] is List ? data['editors'] : const [];
        final List curators =
        data['curators'] is List ? data['curators'] : const [];

        final bool isLegacyUnassigned =
            (owner.isEmpty && editors.isEmpty && curators.isEmpty) ||
                (owner == 'system' && !curators.contains(uid));

        if (isLegacyUnassigned) {
          await fsUpdateDoc(
            'fanzines/$docId',
            jsonEncode({
              'curators': WebFieldValue.arrayUnion([uid]),
              if (owner.isEmpty || owner == 'system') 'ownerId': uid,
            }),
          );
          migratedCount++;
        }
      }

      if (mounted) {
        setState(() {
          _isMigratingLegacy = false;
          _uploadStatusMessage = migratedCount > 0
              ? 'Claimed $migratedCount legacy archival ${migratedCount == 1 ? "ingest" : "ingests"} into your curator queue!'
              : 'All archival ingests are already assigned.';
        });
        Future.delayed(const Duration(seconds: 4), () {
          if (mounted) {
            setState(() => _uploadStatusMessage = '');
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isMigratingLegacy = false;
          _uploadStatusMessage = 'Legacy migration error: $e';
        });
      }
    }
  }

  void _syncPageErrorObservers(List<Map<String, dynamic>> works) {
    final activeIds = works
        .map((w) => w['id'] as String?)
        .where((id) => id != null)
        .cast<String>()
        .toSet();
    final keysToRemove = _fanzinePagesSubscriptions.keys
        .where((k) => !activeIds.contains(k))
        .toList();
    for (var key in keysToRemove) {
      _fanzinePagesSubscriptions[key]?.callAsFunction();
      _fanzinePagesSubscriptions.remove(key);
      _fanzineErrorCounts.remove(key);
    }
    for (var fid in activeIds) {
      if (!_fanzinePagesSubscriptions.containsKey(fid)) {
        _fanzinePagesSubscriptions[fid] =
            fsListenQuery('fanzines/$fid/pages', '', '', '', '', false, (jsonStr) {
              scheduleMicrotask(() {
                try {
                  final List decoded = jsonDecode(jsonStr);
                  int errors = 0;
                  for (var d in decoded) {
                    final rawData = d['data'];
                    final Map<String, dynamic> data =
                    rawData is Map ? Map<String, dynamic>.from(rawData) : {};
                    if (data['status'] == 'error') {
                      errors++;
                    }
                  }
                  if (mounted) {
                    setState(() {
                      _fanzineErrorCounts[fid] = errors;
                    });
                  }
                } catch (e) {
                  print("Error counting page errors: $e");
                }
              });
            });
      }
    }
  }

  void _listenToTrainingData() {
    _trainingSub?.cancel();
    _trainingFirebaseSub?.callAsFunction();
    _trainingFirebaseSub = null;
    setState(() => _loadingTraining = true);
    final controller = StreamController<List<Map<String, dynamic>>>.broadcast();
    _trainingFirebaseSub = fsListenQuery(
        'images', 'isTrainingData', '==', 'true', '', false, (String jsonStr) {
      scheduleMicrotask(() {
        try {
          final List decoded = jsonDecode(jsonStr);
          final list = decoded.map((d) {
            final rawData = d['data'];
            final Map<String, dynamic> data =
            rawData is Map ? Map<String, dynamic>.from(rawData) : {};
            data['id'] = d['id'];
            return data;
          }).toList();
          if (!controller.isClosed) {
            controller.add(list);
          }
        } catch (e) {
          print("Error streaming AI training images: $e");
        }
      });
    });
    _trainingSub = controller.stream.listen((list) {
      if (mounted) {
        setState(() {
          _aiTrainingData = list;
          _loadingTraining = false;
        });
      }
    });
  }

  void _triggerPdfUpload() {
    if (!kIsWeb) return;
    CuratorUploadHelper.pickAndUploadPdf(
      onStatus: (message) {
        if (mounted) {
          setState(() {
            _uploadStatusMessage = message;
          });
        }
      },
      onUpload: (bytes, fileName) async {
        if (mounted) {
          setState(() {
            _uploadStatusMessage = 'Uploading "$fileName" to storage...';
          });
        }
        try {
          final String path = 'uploads/raw_pdfs/$fileName';
          await stUpload(path, bytes, 'image/jpeg');
          if (mounted) {
            setState(() {
              _uploadStatusMessage =
              'PDF Upload complete! Processing backend ingest pipeline...';
            });
            Future.delayed(const Duration(seconds: 4), () {
              if (mounted) {
                setState(() {
                  _uploadStatusMessage = '';
                });
              }
            });
          }
        } catch (err) {
          _handleUploadError(err.toString());
        }
      },
      onError: (errorMessage) {
        _handleUploadError(errorMessage);
      },
    );
  }

  void _handleUploadError(String err) {
    print("Error picking/uploading PDF: $err");
    if (mounted) {
      setState(() {
        _uploadStatusMessage = 'Upload failed: $err';
      });
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) {
          setState(() {
            _uploadStatusMessage = '';
          });
        }
      });
    }
  }

  Future<void> _createArchivalFanzine(String userId) async {
    final uid = getCurrentUserId() ?? 'system';
    setState(() => _loadingWorks = true);
    try {
      final fanzineId = 'ingested_${DateTime.now().millisecondsSinceEpoch}';
      final String? email = createAuthRepository().currentUser?.email;
      final bool useVanity =
          email != null && email.trim().toLowerCase() == 'kevin@712liberty.com';
      final shortCode = await WebShortcodeService.reserveUniqueCode(
        isVanity: useVanity,
      ) ??
          ShortcodeGenerator.generateStandardCode();
      // Do NOT set 'editorId': uid so archival image ingests stay exclusively in
      // the Curator workspace and never appear under Maker -> Drafts.
      final data = {
        'title': 'New Archival Ingest',
        'ownerId': uid,
        'editors': [],
        'curators': [uid],
        'collections': [uid],
        'isLive': false,
        'inCurator': true,
        'processingStatus': 'images_ready',
        'creationDate': WebFieldValue.serverTimestamp(),
        'type': 'ingested',
        'shortCode': shortCode,
        'shortCodeKey': shortCode.toUpperCase(),
        'twoPage': true,
        'hasCover': true,
        'draftEntities': [],
        'masterCreators': [],
      };
      await fsSetDoc('fanzines/$fanzineId', jsonEncode(data), true);
      await WebShortcodeService.registerShortcode(
        displayCode: shortCode,
        contentType: 'fanzine',
        contentId: fanzineId,
      );
      if (mounted) {
        setState(() => _loadingWorks = false);
        Router.of(context).push('/$shortCode/curator');
      }
    } catch (e) {
      print("Error creating archival zine: $e");
      if (mounted) setState(() => _loadingWorks = false);
    }
  }

  void _showToast(String message, {bool isError = false}) {
    print("[CURATOR DASHBOARD] $message");
    setState(() {
      _uploadStatusMessage = message;
    });
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() {
          _uploadStatusMessage = '';
        });
      }
    });
  }

  Future<void> _deleteFanzine() async {
    final fid = _pendingDeleteId;
    if (fid == null) return;
    setState(() {
      _pendingDeleteId = null;
      _pendingDeleteTitle = null;
      _loadingWorks = true;
    });
    try {
      final docRes = await fsGetDoc('fanzines/$fid');
      final doc = jsonDecode(docRes);
      if (doc['exists'] == true) {
        final String? shortCode = doc['data']['shortCode'];
        if (shortCode != null && shortCode.isNotEmpty) {
          await fsDeleteDoc('shortcodes/${shortCode.toUpperCase()}');
        }
      }
      await fsDeleteDoc('fanzines/$fid');
      _showToast("Fanzine deleted successfully.");
    } catch (e) {
      _showToast("Failed deleting fanzine: $e", isError: true);
    } finally {
      if (mounted) setState(() => _loadingWorks = false);
    }
  }

  Future<void> _toggleInCurator(String fanzineId, bool currentVal) async {
    if (fanzineId.isEmpty) return;
    final bool newVal = !currentVal;
    try {
      await fsSetDoc(
          'fanzines/$fanzineId', jsonEncode({'inCurator': newVal}), true);
    } catch (e) {
      _showToast("Error updating curator state: $e", isError: true);
    }
  }

  bool _isCuratedByUser(Map<String, dynamic> w) {
    final owner = w['ownerId'] ?? w['editorId'] ?? w['uploaderId'] ?? '';
    final List editors = w['editors'] ?? [];
    final List curators = w['curators'] ?? [];
    if (owner == '' && editors.isEmpty && curators.isEmpty) {
      return true;
    }
    return owner == component.targetUserId ||
        editors.contains(component.targetUserId) ||
        curators.contains(component.targetUserId) ||
        w['editorId'] == component.targetUserId ||
        w['uploaderId'] == component.targetUserId ||
        owner == 'system';
  }

  bool _isCuratedFanzine(Map<String, dynamic> w) {
    return w['sourceFile'] != null || w['type'] == 'ingested';
  }

  int _comparePublishedDates(Map<String, dynamic> a, Map<String, dynamic> b) {
    final aDate = a['publishedDate']?.toString() ?? '';
    final bDate = b['publishedDate']?.toString() ?? '';
    if (aDate.isEmpty && bDate.isEmpty) {
      final aT = a['creationDate'] ?? a['createdAt'] ?? '';
      final bT = b['creationDate'] ?? b['createdAt'] ?? '';
      return bT.toString().compareTo(aT.toString());
    }
    if (aDate.isEmpty) return 1;
    if (bDate.isEmpty) return -1;
    return bDate.compareTo(aDate);
  }

  Component _buildActiveSubTabContent() {
    switch (_activeSubTab) {
      case 0:
        final list = _userWorks.where((w) {
          return _isCuratedFanzine(w) &&
              _isCuratedByUser(w) &&
              (w['inCurator'] ?? true) == true;
        }).toList();
        list.sort((a, b) => _comparePublishedDates(a, b));
        return _buildWorksGridSchema(list);
      case 1:
        final list = _userWorks.where((w) {
          return _isCuratedFanzine(w) && _isCuratedByUser(w);
        }).toList();
        list.sort((a, b) => _comparePublishedDates(a, b));
        return _buildCuratorListSubView(list);
      case 2:
        final filteredWorks = _userWorks.where((w) {
          return _isCuratedFanzine(w) &&
              _isCuratedByUser(w) &&
              (w['inCurator'] ?? true) == true;
        }).toList();
        return CuratorEntitiesDirectory(
            userWorks: filteredWorks, isLoading: _loadingWorks);
      case 3:
      default:
        return _buildAITrainingDataPortal();
    }
  }

  Component _buildCuratorListSubView(List<Map<String, dynamic>> works) {
    if (_loadingWorks) {
      return div(
        [p([Component.text('Loading curated list...')])],
        classes: 'p-16 text-center text-gray italic text-sm',
      );
    }
    if (works.isEmpty) {
      return div(
        [
          span([Component.text('library_books')],
              classes: 'material-symbols-outlined text-gray-300',
              attributes: const {'style': 'font-size: 48px;'}),
          p([Component.text('No curated fanzines found for this profile.')],
              classes: 'text-sm text-gray italic mt-4',
              attributes: const {'style': 'margin-top: 16px;'})
        ],
        classes:
        'bg-white rounded-lg p-16 shadow-sm text-center border border-gray-100 flex flex-col items-center justify-center w-full mt-4',
      );
    }
    return div(
      classes:
      'bg-white rounded-lg p-6 shadow-sm border border-gray-200 w-full mt-4',
      [
        div(
          attributes: const {
            'style':
            'display: flex; justify-content: space-between; align-items: center; margin-bottom: 20px; border-bottom: 1px solid #f0f0f0; padding-bottom: 12px;'
          },
          [
            div([
              h2([Component.text("CURATED FANZINES")],
                  attributes: const {
                    'style':
                    'margin: 0; font-size: 15px; font-weight: bold; letter-spacing: 0.5px;'
                  }),
              span([
                Component.text(
                    "A complete historical log of all ingested fanzines curated by this profile.")
              ], attributes: const {'style': 'font-size: 11px; color: #666;'})
            ]),
          ],
        ),
        table(
          classes: 'stats-table text-left w-full',
          [
            thead([
              tr([
                th([Component.text('Fanzine Title')]),
                th([Component.text('Visibility')]),
                th([Component.text('Pipeline Status')]),
                th([Component.text('In Curator')],
                    attributes: const {
                      'style': 'text-align: center; width: 110px;'
                    }),
              ])
            ]),
            tbody([for (var w in works) _buildCuratorListRow(w)])
          ],
        ),
      ],
    );
  }

  Component _buildCuratorListRow(Map<String, dynamic> w) {
    final String title = w['title'] ?? 'Untitled';
    final bool isLive = w['isLive'] == true;
    final String processingStatus = w['processingStatus'] ?? 'idle';
    final String fanzineId = w['id'] ?? '';
    final bool inCurator = w['inCurator'] ?? true;
    final String codeKey = w['shortCode'] ?? fanzineId;

    return tr([
      td([
        a(
          [
            div(
                attributes: const {
                  'style': 'display: flex; flex-direction: column; gap: 2px;'
                },
                [
                  span([Component.text(title)],
                      attributes: const {
                        'style':
                        'font-weight: bold; font-size: 13.5px; color: black;'
                      }),
                  if (fanzineId.isNotEmpty)
                    span([Component.text('ID: $fanzineId')],
                        attributes: const {
                          'style':
                          'font-size: 9px; color: #888; font-family: monospace;'
                        })
                ])
          ],
          href: '/$codeKey/curator',
          attributes: const {
            'style': 'text-decoration: none; color: inherit; cursor: pointer;'
          },
        )
      ]),
      td([
        span([Component.text(isLive ? 'visible' : 'hidden')], attributes: {
          'style':
          'font-size: 11px; font-weight: bold; text-transform: uppercase; color: ${isLive ? "#16a34a" : "#ca8a04"};'
        })
      ]),
      td([
        span([Component.text(processingStatus)],
            attributes: const {
              'style':
              'font-size: 11px; font-weight: 500; font-family: monospace; color: #4b5563;'
            })
      ]),
      td(
        [
          label(
              attributes: const {
                'style':
                'position: relative; display: inline-block; width: 44px; height: 24px; vertical-align: middle;'
              },
              [
                input(
                    type: InputType.checkbox,
                    attributes: {
                      'style': 'opacity: 0; width: 0; height: 0;',
                      if (inCurator) 'checked': 'true',
                    },
                    events: {
                      'change': (dynamic e) {
                        _toggleInCurator(fanzineId, inCurator);
                      }
                    }),
                span(
                    attributes: {
                      'style':
                      'position: absolute; cursor: pointer; top: 0; left: 0; right: 0; bottom: 0; background-color: ${inCurator ? "#16a34a" : "#ccc"}; transition: .3s; border-radius: 24px;'
                    },
                    [
                      span([], attributes: {
                        'style':
                        'position: absolute; content: ""; height: 16px; width: 16px; left: 4px; bottom: 4px; background-color: white; transition: .3s; border-radius: 50%; transform: ${inCurator ? "translateX(20px)" : "translateX(0px)"};'
                      })
                    ])
              ])
        ],
        attributes: const {
          'style': 'text-align: center; vertical-align: middle;'
        },
      )
    ]);
  }

  Component _buildWorksGridSchema(List<Map<String, dynamic>> works) {
    if (_loadingWorks) {
      return div(
        [p([Component.text('Loading queue...')])],
        classes: 'p-16 text-center text-gray italic text-sm',
      );
    }
    if (works.isEmpty) {
      return div(
        [
          span([Component.text('library_books')],
              classes: 'material-symbols-outlined text-gray-300',
              attributes: const {'style': 'font-size: 48px;'}),
          p([Component.text('No items in queue.')],
              classes: 'text-sm text-gray italic mt-4',
              attributes: const {'style': 'margin-top: 16px;'})
        ],
        classes: 'bg-white rounded-lg p-16 shadow-sm text-center',
      );
    }
    return div(
        attributes: const {
          'style':
          'display: grid; grid-template-columns: repeat(auto-fill, minmax(220px, 1fr)); gap: 16px; width: 100%; box-sizing: border-box;'
        },
        [
          for (var w in works)
            FanzineThumbnailCard(
              fanzineData: w,
              targetHref: '/${w['shortCode'] ?? w['id']}/curator',
              key: ValueKey(w['id'] ?? ''),
              showIndicia: _showIndicia,
              onToggleShowIndicia: (val) {
                setState(() => _showIndicia = val);
              },
              onDelete: (id, title) {
                setState(() {
                  _pendingDeleteId = id;
                  _pendingDeleteTitle = title;
                });
              },
            )
        ]);
  }

  Component _buildAITrainingDataPortal() {
    if (_loadingTraining) {
      return div(
        [p([Component.text('Loading AI training logs...')])],
        classes: 'p-16 text-center text-gray italic text-sm',
      );
    }
    if (_aiTrainingData.isEmpty) {
      return div(
        [
          p([Component.text("No training data yet.")],
              classes: 'text-sm text-gray italic',
              attributes: const {'style': 'margin: 0;'})
        ],
        classes: 'bg-white rounded-lg p-16 shadow-sm text-center',
      );
    }
    return div(
        classes: 'bg-white rounded-lg p-6 shadow-sm flex-col gap-4',
        attributes: const {
          'style':
          'display: flex; flex-direction: column; gap: 16px; padding: 24px; background: white;'
        },
        [
          h2([Component.text("AI REINFORCEMENT BASELINES")],
              classes: 'font-bold text-sm text-gray mb-2',
              attributes: const {'style': 'margin-top: 0; margin-bottom: 8px;'}),
          for (var item in _aiTrainingData)
            div(
                attributes: const {
                  'style':
                  'display: flex; align-items: center; padding: 12px; border: 1px solid #eee; border-radius: 8px; font-size: 13px;'
                },
                [
                  if (item['fileUrl'] != null)
                    img(
                        src: item['fileUrl'],
                        attributes: const {
                          'style':
                          'width: 48px; height: 48px; object-fit: cover; border-radius: 4px; border: 1px solid #ccc;'
                        }),
                  span([],
                      attributes: const {
                        'style': 'display: inline-block; width: 16px;'
                      }),
                  div(
                      attributes: const {
                        'style':
                        'display: flex; flex-direction: column; gap: 4px;'
                      },
                      [
                        span([Component.text(item['title'] ?? 'Archival Page')],
                            attributes: const {'style': 'font-weight: bold;'}),
                        span([
                          Component.text(
                              "Correction Score: ${item['correctionScore'] ?? 0} | Link Score: ${item['linkingScore'] ?? 0}")
                        ], attributes: const {
                          'style': 'font-size: 11px; color: #666;'
                        })
                      ])
                ])
        ]);
  }

  Component _buildCatalogOptionsContent() {
    return div(
      classes:
      'white-sticker p-6 w-full h-full flex flex-col justify-center items-center',
      attributes: const {
        'style':
        'display: flex; flex-direction: column; justify-content: center; align-items: center; padding: 24px; box-sizing: border-box; width: 100%; height: 100%;'
      },
      [
        h1([Component.text('curator options')],
            classes: 'font-bold text-lg text-center mb-6',
            attributes: const {'style': 'margin-top: 0;'}),
        button(
            classes: 'profile-btn mb-4',
            attributes: const {
              'style':
              'width: 100%; height: 40px; display: flex; align-items: center; justify-content: center; font-size: 11px; font-weight: bold; border: 1px solid #ddd; border-radius: 0px !important; cursor: pointer; background: white; margin-bottom: 16px; text-transform: none;'
            },
            events: {
              'click': (e) {
                setState(() => _showCatalogModal = false);
                _triggerPdfUpload();
              }
            },
            [Component.text("upload PDF")]),
        button(
            classes: 'profile-btn mb-4',
            attributes: const {
              'style':
              'width: 100%; height: 40px; display: flex; align-items: center; justify-content: center; font-size: 11px; font-weight: bold; border: 1px solid #ddd; border-radius: 0px !important; cursor: pointer; background: white; margin-bottom: 16px; text-transform: none;'
            },
            events: {
              'click': (e) {
                setState(() => _showCatalogModal = false);
                _createArchivalFanzine(component.targetUserId);
              }
            },
            [Component.text("upload images")]),
        button(
            classes: 'profile-btn',
            attributes: {
              'style':
              'width: 100%; height: 40px; display: flex; align-items: center; justify-content: center; font-size: 11px; font-weight: bold; border: 1px solid #ddd; border-radius: 0px !important; cursor: pointer; background: white; text-transform: none;',
              if (_isMigratingLegacy) 'disabled': 'true',
            },
            events: {
              'click': (e) {
                setState(() => _showCatalogModal = false);
                _claimLegacyUnassignedIngests();
              }
            },
            [
              Component.text(_isMigratingLegacy
                  ? "syncing legacy ingests..."
                  : "claim unassigned legacy ingests")
            ]),
      ],
    );
  }

  Component _buildCatalogModalOverlay() {
    return div(
        classes: 'global-modal-overlay',
        attributes: const {
          'style':
          'position: fixed; top: 0; left: 0; right: 0; bottom: 0; background: rgba(0,0,0,0.65); z-index: 10000; display: flex; align-items: center; justify-content: center; backdrop-filter: blur(6px);'
        },
        [
          div(
              classes: 'manila-envelope',
              attributes: const {
                'style':
                'max-width: 420px; max-height: 580px; border-radius: 12px; overflow: hidden; position: relative;'
              },
              [
                button(
                    classes: 'modal-close-btn',
                    attributes: const {
                      'style':
                      'position: absolute; top: 12px; right: 12px; border: none; background: rgba(255,255,255,0.8); border-radius: 50%; width: 32px; height: 32px; display: flex; align-items: center; justify-content: center; cursor: pointer; font-size: 16px; font-weight: bold; z-index: 200;'
                    },
                    events: {
                      'click': (e) => setState(() => _showCatalogModal = false)
                    },
                    [Component.text('close')]),
                _buildCatalogOptionsContent()
              ])
        ]);
  }

  @override
  Component build(BuildContext context) {
    if (!kIsWeb) {
      return div(
          classes: 'p-16 text-center text-gray italic text-sm',
          [p([Component.text('Loading curator queue...')])]);
    }
    return div(
      [
        // Navigation segment
        div(
          [
            // Catalog trigger button
            button(
              [Component.text("catalog")],
              classes: 'transition-all cursor-pointer flex items-center',
              attributes: {
                'style':
                'height: 32px; display: inline-flex; align-items: center; justify-content: center; padding: 0 16px; border: 1px solid #ccc; background: ${_showCatalogModal ? "black" : "transparent"}; color: ${_showCatalogModal ? "white" : "black"}; font-size: 13px; text-transform: lowercase; font-family: inherit; cursor: pointer; border-radius: 0; font-weight: normal;'
              },
              events: {
                'click': (e) => setState(() => _showCatalogModal = true)
              },
            ),
            span([Component.text('|')],
                classes: 'text-xs text-gray-300',
                attributes: const {
                  'style': 'display: inline-block; margin: 0 12px;'
                }),
            // 'curator' text subtab
            span(
              [Component.text("curator")],
              classes: _activeSubTab == 0
                  ? 'text-xs font-bold text-black border-b-2 border-black cursor-pointer pb-1'
                  : 'text-xs text-gray-500 hover:text-black cursor-pointer transition-colors',
              events: {'click': (e) => _selectSubTab(0)},
            ),
            span([Component.text('|')],
                classes: 'text-xs text-gray-300',
                attributes: const {
                  'style': 'display: inline-block; margin: 0 12px;'
                }),
            // 'curator list' text subtab
            span(
              [Component.text("curator list")],
              classes: _activeSubTab == 1
                  ? 'text-xs font-bold text-black border-b-2 border-black cursor-pointer pb-1'
                  : 'text-xs text-gray-500 hover:text-black cursor-pointer transition-colors',
              events: {'click': (e) => _selectSubTab(1)},
            ),
            span([Component.text('|')],
                classes: 'text-xs text-gray-300',
                attributes: const {
                  'style': 'display: inline-block; margin: 0 12px;'
                }),
            // 'entities' text subtab
            span(
              [Component.text("entities")],
              classes: _activeSubTab == 2
                  ? 'text-xs font-bold text-black border-b-2 border-black cursor-pointer pb-1'
                  : 'text-xs text-gray-500 hover:text-black cursor-pointer transition-colors',
              events: {'click': (e) => _selectSubTab(2)},
            ),
            span([Component.text('|')],
                classes: 'text-xs text-gray-300',
                attributes: const {
                  'style': 'display: inline-block; margin: 0 12px;'
                }),
            // 'ai training data' text subtab
            span(
              [Component.text("ai training data")],
              classes: _activeSubTab == 3
                  ? 'text-xs font-bold text-black border-b-2 border-black cursor-pointer pb-1'
                  : 'text-xs text-gray-500 hover:text-black cursor-pointer transition-colors',
              events: {'click': (e) => _selectSubTab(3)},
            ),
          ],
          classes: 'bg-white rounded-md p-4 shadow-sm',
          attributes: const {
            'style':
            'display: flex; flex-wrap: wrap; justify-content: center; align-items: center; gap: 4px; box-sizing: border-box; width: 100%; margin-bottom: 16px;'
          },
        ),
        // Prominent live upload status bar
        if (_uploadStatusMessage.isNotEmpty)
          div(
              classes: 'bg-white rounded-md p-4 shadow-sm mb-4 text-center',
              attributes: const {'style': 'margin-bottom: 16px;'},
              [
                span(
                  [Component.text(_uploadStatusMessage)],
                  attributes: const {
                    'style':
                    'font-style: italic; font-weight: bold; color: #16a34a; font-size: 13px;'
                  },
                )
              ]),
        // Sub-Tab Content Routing
        _buildActiveSubTabContent(),
        // Dynamic Modal Overlays
        if (_showCatalogModal) _buildCatalogModalOverlay(),
        // Delete verification dialog modal
        if (_pendingDeleteId != null)
          ConfirmModal(
            title: 'Delete Fanzine Draft?',
            message:
            'Are you sure you want to delete "${_pendingDeleteTitle}" forever? This will remove all mapped layouts and metadata from the database.',
            confirmLabel: 'DELETE',
            isDestructive: true,
            onCancel: () => setState(() {
              _pendingDeleteId = null;
              _pendingDeleteTitle = null;
            }),
            onConfirm: () => _deleteFanzine(),
          )
      ],
    );
  }
}

/// Backwards-compatible alias for the reusable thumbnail card
typedef CuratorWorkGridTile = FanzineThumbnailCard;