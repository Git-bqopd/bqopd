import 'dart:async';
import 'package:bqopd_core/bqopd_core.dart';

/// Central client-side registry to hold newly created fanzines in a temporary,
/// unsaved state prior to first commitment (Save Configuration).
class UnsavedFanzineRegistry {
  static final Map<String, Fanzine> fanzines = {};
  static final Map<String, List<FanzinePage>> pages = {};
  static final Map<String, FolioManuscript> manuscripts = {};
  static final Map<String, StreamController<Fanzine>> fanzineControllers = {};
  static final Map<String, StreamController<List<FanzinePage>>> pagesControllers = {};
  static final Map<String, StreamController<FolioManuscript>> manuscriptControllers = {};

  static String? activePublisherFanzineId;
  static final StreamController<String> _activePublisherFanzineController =
      StreamController<String>.broadcast();

  static CharacterbookDraft? activeTerminalCharacterbook;
  static final StreamController<CharacterbookDraft?>
      _activeTerminalCharacterbookController =
      StreamController<CharacterbookDraft?>.broadcast();

  /// Notifies the `/publisher` workspace to display the given fanzine/blueprint in Columns 1 & 2.
  static void setActivePublisherFanzine(String fanzineId) {
    activePublisherFanzineId = fanzineId;
    if (!_activePublisherFanzineController.isClosed) {
      _activePublisherFanzineController.add(fanzineId);
    }
  }

  /// Stream of active fanzine IDs selected inside the `/publisher` panel.
  static Stream<String> watchActivePublisherFanzine() =>
      _activePublisherFanzineController.stream;

  /// Notifies the `/terminal` workspace to preview a 24-page Characterbook in Columns 1 & 2
  /// (or pass `null` to return to the canonical World Atlas preview).
  static void setActiveTerminalCharacterbook(CharacterbookDraft? draft) {
    activeTerminalCharacterbook = draft;
    if (!_activeTerminalCharacterbookController.isClosed) {
      _activeTerminalCharacterbookController.add(draft);
    }
  }

  /// Stream of active Characterbook preview drafts for `/terminal`.
  static Stream<CharacterbookDraft?> watchActiveTerminalCharacterbook() =>
      _activeTerminalCharacterbookController.stream;

  /// Checks if an in-memory temporary fanzine holds the given shortcode.
  static bool hasCode(String code) {
    final codeUpper = code.toUpperCase();
    return fanzines.values.any((fz) => fz.shortCode?.toUpperCase() == codeUpper);
  }

  /// Retrieves a temporary fanzine from its shortcode.
  static Fanzine? getByCode(String code) {
    final codeUpper = code.toUpperCase();
    for (var fz in fanzines.values) {
      if (fz.shortCode?.toUpperCase() == codeUpper) return fz;
    }
    return null;
  }

  /// Adds a new fanzine and pages list into memory.
  static void add(Fanzine fz, List<FanzinePage> pgs, {FolioManuscript? manuscript}) {
    fanzines[fz.id] = fz;
    pages[fz.id] = List<FanzinePage>.from(pgs);
    if (manuscript != null) {
      manuscripts[fz.id] = manuscript;
      manuscriptControllers[fz.id]?.add(manuscript);
    }
    fanzineControllers[fz.id]?.add(fz);
    pagesControllers[fz.id]?.add(pages[fz.id]!);
  }

  /// Sets or updates an in-memory manuscript for a draft fanzine.
  static void setManuscript(String fanzineId, FolioManuscript manuscript) {
    manuscripts[fanzineId] = manuscript;
    manuscriptControllers[fanzineId]?.add(manuscript);
  }

  /// Removes a fanzine and purges associated broadcast streams.
  static void remove(String fanzineId) {
    fanzines.remove(fanzineId);
    pages.remove(fanzineId);
    manuscripts.remove(fanzineId);
    fanzineControllers[fanzineId]?.close();
    fanzineControllers.remove(fanzineId);
    pagesControllers[fanzineId]?.close();
    pagesControllers.remove(fanzineId);
    manuscriptControllers[fanzineId]?.close();
    manuscriptControllers.remove(fanzineId);
  }

  /// Broadcast controller for fanzine metadata updates.
  static StreamController<Fanzine> getOrCreateFanzineController(String fanzineId) {
    return fanzineControllers.putIfAbsent(fanzineId, () {
      final controller = StreamController<Fanzine>.broadcast();
      scheduleMicrotask(() {
        if (fanzines.containsKey(fanzineId) && !controller.isClosed) {
          controller.add(fanzines[fanzineId]!);
        }
      });
      return controller;
    });
  }

  /// Broadcast controller for page list updates.
  static StreamController<List<FanzinePage>> getOrCreatePagesController(String fanzineId) {
    return pagesControllers.putIfAbsent(fanzineId, () {
      final controller = StreamController<List<FanzinePage>>.broadcast();
      scheduleMicrotask(() {
        if (pages.containsKey(fanzineId) && !controller.isClosed) {
          controller.add(pages[fanzineId]!);
        }
      });
      return controller;
    });
  }

  /// High-performance stream that emits the current fanzine state immediately upon listening
  /// and forwards all subsequent updates from the broadcast stream.
  static Stream<Fanzine> watchFanzine(String fanzineId) {
    final controller = StreamController<Fanzine>.broadcast();
    StreamSubscription<Fanzine>? sub;
    controller.onListen = () {
      if (fanzines.containsKey(fanzineId)) {
        controller.add(fanzines[fanzineId]!);
      }
      sub = getOrCreateFanzineController(fanzineId).stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
    };
    controller.onCancel = () {
      sub?.cancel();
    };
    return controller.stream;
  }

  /// High-performance stream that emits the current pages list state immediately upon listening
  /// and forwards all subsequent updates from the broadcast stream.
  static Stream<List<FanzinePage>> watchPages(String fanzineId) {
    final controller = StreamController<List<FanzinePage>>.broadcast();
    StreamSubscription<List<FanzinePage>>? sub;
    controller.onListen = () {
      if (pages.containsKey(fanzineId)) {
        controller.add(pages[fanzineId]!);
      }
      sub = getOrCreatePagesController(fanzineId).stream.listen(
        controller.add,
        onError: controller.addError,
        onDone: controller.close,
      );
    };
    controller.onCancel = () {
      sub?.cancel();
    };
    return controller.stream;
  }
}