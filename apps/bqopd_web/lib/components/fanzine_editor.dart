import 'dart:async';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../repositories/repositories.dart';
import './editor/settings_tab.dart';
import './editor/order_tab.dart';
import './editor/upload_tab.dart';

/// A standalone, 3-tab workstation editor specifically designed for general folios.
/// Uses decoupled Settings, Order, and Upload tab components.
class FanzineEditor extends StatefulComponent {
  final String frefFanzineId;
  final String? shortCode;
  final Map<String, dynamic>? fanzineData;
  final Map<String, Map<String, dynamic>> creatorProfiles;
  final Map<String, Map<String, dynamic>> imageStats;
  final List<Map<String, dynamic>> pageStructure;
  final AuthState? authState;
  final AuthBloc? authBloc;
  final bool? twoPage;
  final void Function(bool)? onTwoPageChanged;
  final VoidCallback? onOpenManuscriptEditor;

  const FanzineEditor({
    required this.frefFanzineId,
    this.shortCode,
    this.fanzineData,
    this.creatorProfiles = const {},
    this.imageStats = const {},
    this.pageStructure = const [],
    this.authState,
    this.authBloc,
    this.twoPage,
    this.onTwoPageChanged,
    this.onOpenManuscriptEditor,
    super.key,
  });

  @override
  State<FanzineEditor> createState() => _FanzineEditorState();
}

class _FanzineEditorState extends State<FanzineEditor> {
  late final FanzineEditorBloc _bloc;
  StreamSubscription<FanzineEditorState>? _blocSubscription;
  FanzineEditorState _blocState = FanzineEditorInitial();
  int _activeTab = 0; // 0: settings, 1: order, 2: upload

  @override
  void initState() {
    super.initState();

    // Synchronously initialize _blocState if fanzineData is provided.
    // This allows the server (SSR) to render the full editor UI on frame 1
    // without awaiting asynchronous database or BLoC stream emissions.
    if (component.fanzineData != null) {
      final fz = Fanzine.fromMap(
        _frefFrefFanzineIdSafe,
        component.fanzineData!,
      );
      final pages = component.pageStructure
          .map((p) => FanzinePage.fromMap(p['id'] ?? p['__id'] ?? '', p))
          .toList();
      _blocState = FanzineEditorLoaded(fanzine: fz, pages: pages);
    }

    _bloc = FanzineEditorBloc(
      repository: createFanzineRepository(),
      pipelineRepository: createPipelineRepository(),
      fanzineId: _frefFrefFanzineIdSafe,
    );

    // CRITICAL SSR GUARD: Only listen and call setState() when running on the browser client (kIsWeb).
    // In Jaspr server rendering, calling setState() asynchronously throws
    // "Scheduling a frame is not supported on the server, and should never happen."
    if (kIsWeb) {
      _bloc.add(LoadFanzineRequested(_frefFrefFanzineIdSafe));
      _blocSubscription = _bloc.stream.listen((state) {
        if (mounted) {
          if (state is FanzineEditorFailure && _blocState is FanzineEditorLoaded) {
            return;
          }
          setState(() {
            _blocState = state;
          });
          if (state is FanzineEditorLoaded && component.onTwoPageChanged != null) {
            component.onTwoPageChanged!(state.fanzine.twoPage);
          }
        }
      });
    }
  }

  String get _frefFrefFanzineIdSafe => component.frefFanzineId;

  @override
  void dispose() {
    _blocSubscription?.cancel();
    _bloc.close();
    super.dispose();
  }

  Component _buildTabButton(String label, int index) {
    final isActive = _activeTab == index;
    return span(
      classes: 'text-xs cursor-pointer ${isActive ? 'font-bold' : 'text-gray'}',
      events: {'click': (e) => setState(() => _activeTab = index)},
      [Component.text(label)],
    );
  }

  @override
  Component build(BuildContext context) {
    final state = _blocState;
    if (state is FanzineEditorLoading || state is FanzineEditorInitial) {
      return div(
        [
          p([Component.text("Synchronizing workspace...")])
        ],
        classes: 'white-sticker-flexible w-full mt-2 p-8 text-center text-gray italic',
      );
    }
    if (state is FanzineEditorFailure) {
      return div(
        [
          h3([Component.text("Editor Interface Failure")], attributes: const {'style': 'color: #ff5252; margin: 0 0 8px 0;'}),
          p([Component.text(state.message)], attributes: const {'style': 'font-size: 13px; margin: 0;'})
        ],
        classes: 'white-sticker-flexible w-full mt-2 p-8 text-center',
      );
    }
    if (state is FanzineEditorLoaded) {
      final fanzine = state.fanzine;
      final pages = state.pages;
      final isProcessing = state.isProcessing;
      return div(
        [
          div(
            [
              _buildTabButton('settings', 0),
              span([Component.text('|')], classes: 'px-4 text-gray text-xs'),
              _buildTabButton('order', 1),
              span([Component.text('|')], classes: 'px-4 text-gray text-xs'),
              _buildTabButton('upload', 2),
            ],
            classes: 'flex-row justify-center items-center py-2 bg-gray-100',
          ),
          div(
            [
              if (_activeTab == 0)
                SettingsTab(fanzine: fanzine, pages: pages, bloc: _bloc, isSaving: isProcessing),
              if (_activeTab == 1)
                OrderTab(fanzine: fanzine, pages: pages, bloc: _bloc),
              if (_activeTab == 2)
                UploadTab(
                  fanzine: fanzine,
                  pages: pages,
                  bloc: _bloc,
                  isUploading: isProcessing,
                  onOpenManuscriptEditor: component.onOpenManuscriptEditor,
                ),
            ],
            classes: 'flex-col p-4',
          ),
        ],
        classes: 'white-sticker-flexible w-full mt-2',
      );
    }
    return div([]);
  }
}