import 'package:web/web.dart' as web;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:async';
import 'package:bqopd_core/bqopd_core.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_router/jaspr_router.dart';

// Export web_firebase_interop_web relatively to prevent duplicate import resolution issues
export 'web_firebase_interop_web.dart';

/// JS interop extension type for Google Maps Place autocomplete options
@JS()
@anonymous
extension type _AutocompleteOptions._(JSObject _) implements JSObject {
  external factory _AutocompleteOptions({JSArray<JSString>? fields});
}

/// JS interop extension type for Google Place result objects
@JS()
extension type _PlaceResult(JSObject _) implements JSObject {
  external JSString? get formatted_address;
}

/// JS interop extension type for Google Maps Autocomplete instance
@JS('google.maps.places.Autocomplete')
extension type _GoogleAutocomplete._(JSObject _) implements JSObject {
  external factory _GoogleAutocomplete(web.Element element, [_AutocompleteOptions? options]);
  external void addListener(JSString eventName, JSFunction handler);
  external _PlaceResult? getPlace();
}

/// Scrolls an element into view within its scrollable container.
/// Defaults to vertically centering the element within the viewport (`block: 'center'`).
void scrollToElement(String id, {String block = 'center', bool smooth = true}) {
  final el = web.document.getElementById(id);
  if (el != null) {
    el.scrollIntoView(web.ScrollIntoViewOptions(
      behavior: smooth ? 'smooth' : 'auto',
      block: block,
    ));
  }
}

/// Scrolls a specific scrollable container element all the way to the top.
void scrollContainerToTop(String containerId, {bool smooth = true}) {
  final container = web.document.getElementById(containerId);
  if (container != null) {
    container.scrollTo(web.ScrollToOptions(
      top: 0,
      behavior: smooth ? 'smooth' : 'auto',
    ));
  }
}

/// Scrolls a specific scrollable container element all the way to the bottom.
void scrollContainerToBottom(String containerId, {bool smooth = true}) {
  final container = web.document.getElementById(containerId);
  if (container != null) {
    container.scrollTo(web.ScrollToOptions(
      top: container.scrollHeight.toDouble(),
      behavior: smooth ? 'smooth' : 'auto',
    ));
  }
}

/// Centers a target element vertically within its parent scroll container.
/// Uses absolute destination calculation with `scrollTo` to eliminate animation drift.
void centerElementInContainer(String containerId, String targetId, {bool smooth = true}) {
  bool attempt(int remainingTries) {
    final container = web.document.getElementById(containerId);
    final target = web.document.getElementById(targetId);

    if (container != null && target != null) {
      final containerRect = container.getBoundingClientRect();
      final targetRect = target.getBoundingClientRect();

      final currentScrollTop = container.scrollTop.toDouble();
      final targetCenter = targetRect.top + (targetRect.height / 2.0);
      final containerCenter = containerRect.top + (containerRect.height / 2.0);
      final diff = targetCenter - containerCenter;

      container.scrollTo(web.ScrollToOptions(
        top: currentScrollTop + diff,
        behavior: smooth ? 'smooth' : 'auto',
      ));
      return true;
    }

    if (remainingTries > 0) {
      web.window.setTimeout((() {
        attempt(remainingTries - 1);
      }).toJS, 40.toJS);
    }
    return false;
  }

  attempt(5);
}

/// Scrolls a target element to the top of its parent scroll container.
/// The [offset] parameter accounts for container padding (default 16px).
/// Uses absolute destination calculation with `scrollTo` for reliable single-frame alignment.
void scrollElementToTopOfContainer(
    String containerId,
    String targetId, {
      bool smooth = true,
      double offset = 16.0,
    }) {
  bool attempt(int remainingTries) {
    final container = web.document.getElementById(containerId);
    final target = web.document.getElementById(targetId);

    if (container != null && target != null) {
      final containerRect = container.getBoundingClientRect();
      final targetRect = target.getBoundingClientRect();

      final currentScrollTop = container.scrollTop.toDouble();
      final desiredScrollTop = currentScrollTop + (targetRect.top - containerRect.top) - offset;

      container.scrollTo(web.ScrollToOptions(
        top: desiredScrollTop,
        behavior: smooth ? 'smooth' : 'auto',
      ));
      return true;
    }

    if (remainingTries > 0) {
      web.window.setTimeout((() {
        attempt(remainingTries - 1);
      }).toJS, 40.toJS);
    }
    return false;
  }

  attempt(5);
}

/// Inspects the scroll position of [containerId] relative to child items identified by [itemIdBuilder].
/// - Returns 0 if scrolled to the top boundary (<= 15px).
/// - Returns `totalItems - 1` if scrolled to the bottom boundary (within 15px of scrollHeight).
/// - Otherwise, returns the index of the first item whose bounding rect sits comfortably inside
///   the container viewport (within [itemMargin] px), or null if no item is fully in frame.
int? calculateListScrollActiveIndex({
  required String containerId,
  required int totalItems,
  required String Function(int index) itemIdBuilder,
  double boundaryOffset = 15.0,
  double itemMargin = 16.0,
}) {
  final listArea = web.document.getElementById(containerId);
  if (listArea == null) return null;

  // 1. Top boundary check: when scrolled to the very top, snap to index 0
  if (listArea.scrollTop <= boundaryOffset) {
    return 0;
  }

  // 2. Bottom boundary check: when scrolled to the very bottom, snap to last index
  if (listArea.scrollTop + listArea.clientHeight >= listArea.scrollHeight - boundaryOffset) {
    return totalItems - 1;
  }

  final containerRect = listArea.getBoundingClientRect();

  // 3. Find first child item fully in frame
  for (int i = 0; i < totalItems; i++) {
    final itemId = itemIdBuilder(i);
    final itemEl = web.document.getElementById(itemId);
    if (itemEl != null) {
      final itemRect = itemEl.getBoundingClientRect();
      if (itemRect.top >= containerRect.top - itemMargin &&
          itemRect.bottom <= containerRect.bottom + itemMargin) {
        return i;
      }
    }
  }

  return null;
}



/// Copies text to the system clipboard in web environments using Navigator.
void copyToClipboard(String text) {
  try {
    web.window.navigator.clipboard.writeText(text);
  } catch (e) {
    print('[copyToClipboard Error] $e');
  }
}

void _readBlobAsDataUrlAndEmit(
  web.Blob blob,
  String fileName,
  void Function(String base64, String fileName, String objectUrl) callback, {
  void Function(String errorMessage)? onError,
}) {
  final reader = web.FileReader();
  reader.onload = (web.Event event) {
    final result = reader.result;
    if (result == null) {
      onError?.call('Could not read "$fileName".');
      return;
    }
    final dataUrl = (result as JSString).toDart;
    final splitIndex = dataUrl.indexOf(',');
    if (splitIndex == -1) {
      onError?.call('Invalid image data format for "$fileName".');
      return;
    }
    final base64 = dataUrl.substring(splitIndex + 1);
    final objectUrl = web.URL.createObjectURL(blob);
    callback(base64, fileName, objectUrl);
  }.toJS;

  reader.onerror = (web.Event event) {
    onError?.call('Failed to read "$fileName".');
  }.toJS;

  reader.readAsDataURL(blob);
}

void _stripExifViaCanvasAndEmit(
  web.File file,
  String resolvedMime,
  void Function(String base64, String fileName, String objectUrl) callback, {
  void Function(String errorMessage)? onError,
}) {
  final rawObjectUrl = web.URL.createObjectURL(file);
  final img = web.document.createElement('img') as web.HTMLImageElement;

  img.onload = (web.Event event) {
    final naturalW = img.naturalWidth;
    final naturalH = img.naturalHeight;
    final scaled = ImageUploadValidator.computeScaledDimensions(
      naturalW,
      naturalH,
    );
    web.URL.revokeObjectURL(rawObjectUrl);

    if (scaled.width <= 0 || scaled.height <= 0) {
      onError?.call('Could not decode image "${file.name}".');
      return;
    }

    final canvas = web.document.createElement('canvas') as web.HTMLCanvasElement
      ..width = scaled.width
      ..height = scaled.height;
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D?;
    if (ctx == null) {
      onError?.call('Could not initialize image sanitizer.');
      return;
    }
    ctx.drawImage(img, 0, 0, scaled.width, scaled.height);

    final outputMime = ImageUploadValidator.sanitizeOutputMimeType(resolvedMime);
    canvas.toBlob(
      ((web.Blob? sanitizedBlob) {
        if (sanitizedBlob == null) {
          onError?.call('Could not re-encode "${file.name}".');
          return;
        }
        if (sanitizedBlob.size >= ImageUploadValidator.maxBytes) {
          onError?.call(
            'Sanitized image "${file.name}" exceeds the 20 MB limit.',
          );
          return;
        }
        _readBlobAsDataUrlAndEmit(
          sanitizedBlob,
          file.name,
          callback,
          onError: onError,
        );
      }).toJS,
      outputMime,
      0.92.toJS,
    );
  }.toJS;

  img.onerror = (web.Event event) {
    web.URL.revokeObjectURL(rawObjectUrl);
    onError?.call(
      'Could not decode "${file.name}". Please choose a valid JPEG, PNG, WebP, or GIF image.',
    );
  }.toJS;

  img.src = rawObjectUrl;
}

/// Validates and reads the selected image from the DOM input element, stripping
/// EXIF/GPS metadata on non-GIF uploads through an offscreen `<canvas>`.
void readSelectedFile(
  String inputId,
  void Function(String base64, String fileName, String objectUrl) callback, {
  void Function(String errorMessage)? onError,
}) {
  final input = web.document.getElementById(inputId) as web.HTMLInputElement?;
  if (input == null) {
    print('[DART FILE READER] Input element with ID "$inputId" not found.');
    return;
  }

  final files = input.files;
  if (files == null || files.length == 0) {
    print('[DART FILE READER] No files chosen.');
    return;
  }

  final file = files.item(0);
  if (file == null) {
    print('[DART FILE READER] Selected file is null.');
    return;
  }

  final validationError = ImageUploadValidator.validate(
    fileName: file.name,
    mimeType: file.type,
    sizeBytes: file.size,
  );
  if (validationError != null) {
    print('[DART FILE READER] Rejected "${file.name}": $validationError');
    onError?.call(validationError);
    return;
  }

  final resolvedMime = ImageUploadValidator.resolveMimeType(
    fileName: file.name,
    mimeType: file.type,
  );
  print(
    '[DART FILE READER] Validated ${file.name} (${file.size} bytes, $resolvedMime)',
  );

  if (ImageUploadValidator.isGifMime(resolvedMime)) {
    _readBlobAsDataUrlAndEmit(file, file.name, callback, onError: onError);
  } else {
    _stripExifViaCanvasAndEmit(
      file,
      resolvedMime,
      callback,
      onError: onError,
    );
  }
}

/// Creates or triggers a hidden native file input restricted to supported image
/// MIME types (`JPEG`, `PNG`, `WebP`, `GIF`) and validates/strips EXIF on selection.
void triggerFilePicker(
  String inputId,
  void Function(String base64, String fileName, String objectUrl) callback, {
  void Function(String errorMessage)? onError,
}) {
  var input = web.document.getElementById(inputId) as web.HTMLInputElement?;
  if (input == null) {
    input = web.document.createElement('input') as web.HTMLInputElement
      ..id = inputId
      ..type = 'file'
      ..accept = ImageUploadValidator.acceptAttribute
      ..style.display = 'none';
    web.document.body?.append(input);
  } else {
    input.accept = ImageUploadValidator.acceptAttribute;
  }

  input.value = '';
  input.onchange = (web.Event event) {
    readSelectedFile(inputId, callback, onError: onError);
  }.toJS;

  input.click();
}

/// Asynchronously loads an image object to extract its native width and height metrics on client.
Future<Map<String, int>> getImageDimensions(String objectUrl) {
  final completer = Completer<Map<String, int>>();
  final img = web.document.createElement('img') as web.HTMLImageElement;

  img.onload = (web.Event event) {
    completer.complete({
      'width': img.naturalWidth,
      'height': img.naturalHeight,
    });
  }.toJS;

  img.onerror = (web.Event event) {
    completer.complete({
      'width': 0,
      'height': 0,
    });
  }.toJS;

  img.src = objectUrl;
  return completer.future;
}

/// Client-side implementation of retrieving an input element value with type-safe inspection.
String getInputValue(dynamic event) {
  if (event == null) return '';

  // 1. Direct package:web Event checking
  try {
    if (event is web.Event) {
      final target = event.target;
      if (target is web.HTMLInputElement) {
        return target.value;
      }
      if (target is web.HTMLTextAreaElement) {
        return target.value;
      }
      if (target is web.HTMLSelectElement) {
        return target.value;
      }
    }
  } catch (e) {
    print('[getInputValue web.Event Error] $e');
  }

  // 2. dart:js_interop and dart:js_interop_unsafe inspection on JSObjects
  try {
    if (event is JSObject) {
      if (event.has('target')) {
        final target = event['target'];
        if (target != null && target is JSObject && target.has('value')) {
          final val = target['value'];
          if (val != null) {
            return val.dartify()?.toString() ?? '';
          }
        }
      }
    }
  } catch (e) {
    print('[getInputValue js_interop Error] $e');
  }

  // 3. Fallback to dynamic property invocation for legacy wrapped objects
  try {
    final target = (event as dynamic).target;
    if (target != null) {
      final val = target.value;
      if (val != null) {
        return val.toString();
      }
    }
  } catch (e) {
    print('[getInputValue dynamic Fallback Error] $e');
  }

  return '';
}

/// Client-side implementation of retrieving a checkbox/radio input's checked state
/// with type-safe `package:web` and `dart:js_interop` inspection.
bool getInputChecked(dynamic event, {bool fallback = false}) {
  if (event == null) return fallback;

  // 1. Direct package:web Event checking
  try {
    if (event is web.Event) {
      final target = event.target;
      if (target is web.HTMLInputElement) {
        return target.checked;
      }
    }
  } catch (e) {
    print('[getInputChecked web.Event Error] $e');
  }

  // 2. dart:js_interop and dart:js_interop_unsafe inspection on JSObjects
  try {
    if (event is JSObject && event.has('target')) {
      final target = event['target'];
      if (target != null && target is JSObject && target.has('checked')) {
        final val = target['checked'];
        if (val != null) {
          final dartVal = val.dartify();
          if (dartVal is bool) return dartVal;
        }
      }
    }
  } catch (e) {
    print('[getInputChecked js_interop Error] $e');
  }

  return fallback;
}

/// Client-side implementation of retrieving a keyboard event's `key` property safely.
String getEventKey(dynamic event) {
  if (event == null) return '';

  try {
    if (event is web.KeyboardEvent) {
      return event.key;
    }
  } catch (e) {
    print('[getEventKey web.KeyboardEvent Error] $e');
  }

  try {
    if (event is JSObject && event.has('key')) {
      final val = event['key'];
      if (val != null) {
        return val.dartify()?.toString() ?? '';
      }
    }
  } catch (e) {
    print('[getEventKey js_interop Error] $e');
  }

  return '';
}

/// Checks the current browser URL path and performs a client-side route replacement
/// to the vanity url if accessed via the legacy /reader/:fanzineId route.
void redirectFanzinePath(dynamic context, String shortCode) {
  try {
    final currentPath = web.window.location.pathname;
    if (currentPath.startsWith('/reader/') && context is BuildContext) {
      Router.of(context).replace('/$shortCode');
    }
  } catch (e) {
    print('[redirectFanzinePath Error] $e');
  }
}

/// Browser-specific preference saving using package:web.
void saveLocalPreference(String key, String value) {
  try {
    web.window.localStorage.setItem(key, value);
  } catch (_) {}
}

/// Browser-specific preference retrieval using package:web.
String? getLocalPreference(String key) {
  try {
    return web.window.localStorage.getItem(key);
  } catch (_) {
    return null;
  }
}

/// Browser-specific sessionStorage write (guarded for Safari Private Mode).
void setSessionPreference(String key, String value) {
  try {
    web.window.sessionStorage.setItem(key, value);
  } catch (_) {}
}

/// Browser-specific sessionStorage read (guarded for Safari Private Mode).
String? getSessionPreference(String key) {
  try {
    return web.window.sessionStorage.getItem(key);
  } catch (_) {
    return null;
  }
}

/// Browser-specific implementation for opening windows safely.
void openWindow(String url, String target) {
  web.window.open(url, target);
}

/// Dynamically binds Google Places Autocomplete to an input element.
/// Uses the central window.initAddressAutocomplete polyfill in firebase_init.js if present,
/// falling back to direct JS SDK instantiation.
void initAddressAutocomplete(String inputId, void Function(String) callback) {
  final input = web.document.getElementById(inputId) as web.HTMLInputElement?;
  if (input == null) return;

  final jsWindow = web.window as JSObject;

  // 1. Delegate to central window.initAddressAutocomplete in firebase_init.js
  if (jsWindow.has('initAddressAutocomplete')) {
    try {
      final fn = jsWindow['initAddressAutocomplete'] as JSFunction?;
      if (fn != null) {
        fn.callAsFunction(
          null,
          inputId.toJS,
          ((JSString address) => callback(address.toDart)).toJS,
        );
        return;
      }
    } catch (e) {
      print('[initAddressAutocomplete central call failed, falling back] $e');
    }
  }

  // 2. Direct Places SDK initialization (trigger lazy load if available)
  if (!jsWindow.has('google')) {
    if (jsWindow.has('ensureGoogleMapsPlaces')) {
      final ensureFn = jsWindow['ensureGoogleMapsPlaces'] as JSFunction?;
      ensureFn?.callAsFunction();
    }
    web.window.setTimeout((() {
      initAddressAutocomplete(inputId, callback);
    }).toJS, 150.toJS);
    return;
  }

  final google = jsWindow['google'];
  if (google == null || google is! JSObject || !google.has('maps')) {
    web.window.setTimeout((() {
      initAddressAutocomplete(inputId, callback);
    }).toJS, 150.toJS);
    return;
  }

  final maps = google['maps'];
  if (maps == null || maps is! JSObject || !maps.has('places')) {
    web.window.setTimeout((() {
      initAddressAutocomplete(inputId, callback);
    }).toJS, 150.toJS);
    return;
  }

  try {
    final options = _AutocompleteOptions(
      fields: ['formatted_address'.toJS].toJS,
    );
    final autocomplete = _GoogleAutocomplete(input, options);
    autocomplete.addListener('place_changed'.toJS, (() {
      final place = autocomplete.getPlace();
      if (place != null) {
        final formatted = place.formatted_address;
        if (formatted != null) {
          callback(formatted.toDart);
        }
      }
    }).toJS);
  } catch (e) {
    print('[initAddressAutocomplete Error] $e');
  }
}

/// Returns the current pathname from the browser's window location.
String getCurrentPath() {
  try {
    return web.window.location.pathname;
  } catch (_) {
    return '';
  }
}

/// Mounts the Smartphone WebAR Tabletop viewport (camera + Three.js `.glb` grid).
void mountTerminalWebAr({
  required String containerId,
  required String sceneJson,
  required void Function(String qrCode) onQrDetected,
  required void Function(int x, int y) onTileTapped,
}) {
  void attempt(int retriesLeft) {
    final el = web.document.getElementById(containerId);
    final jsWin = web.window as JSObject;
    if (el != null && jsWin.has('mountTerminalWebAr')) {
      final fn = jsWin['mountTerminalWebAr'] as JSFunction?;
      fn?.callAsFunction(
        null,
        containerId.toJS,
        sceneJson.toJS,
        ((JSString qr) => onQrDetected(qr.toDart)).toJS,
        ((JSNumber x, JSNumber y) =>
                onTileTapped(x.toDartInt, y.toDartInt))
            .toJS,
      );
      return;
    }
    if (retriesLeft > 0) {
      web.window.setTimeout((() => attempt(retriesLeft - 1)).toJS, 60.toJS);
    }
  }

  attempt(6);
}

/// Updates unit positions, dead/alive states, and props in the live WebAR scene.
void updateTerminalWebArScene(String containerId, String sceneJson) {
  final jsWin = web.window as JSObject;
  if (jsWin.has('updateTerminalWebArScene')) {
    final fn = jsWin['updateTerminalWebArScene'] as JSFunction?;
    fn?.callAsFunction(null, containerId.toJS, sceneJson.toJS);
  }
}

/// Toggles the camera's one-shot `"Scan-Once (+5 QR)"` participant scanner reticle.
void setTerminalWebArScanMode(String containerId, bool enabled) {
  final jsWin = web.window as JSObject;
  if (jsWin.has('setTerminalWebArScanMode')) {
    final fn = jsWin['setTerminalWebArScanMode'] as JSFunction?;
    fn?.callAsFunction(null, containerId.toJS, enabled.toJS);
  }
}

/// Releases camera tracks and WebGL contexts for [containerId].
void disposeTerminalWebAr(String containerId) {
  final jsWin = web.window as JSObject;
  if (jsWin.has('disposeTerminalWebAr')) {
    final fn = jsWin['disposeTerminalWebAr'] as JSFunction?;
    fn?.callAsFunction(null, containerId.toJS);
  }
}

/// Plays or stops the Web Audio synth-punk loop for Razor's mixtape.
void playTerminalMixtapeSynth(bool play) {
  final jsWin = web.window as JSObject;
  if (jsWin.has('playTerminalMixtapeSynth')) {
    final fn = jsWin['playTerminalMixtapeSynth'] as JSFunction?;
    fn?.callAsFunction(null, play.toJS);
  }
}

/// Sets up a scroll listener on [containerId] that reports whether scrollTop exceeds [threshold].
/// Returns a cleanup callback to remove the listener.
void Function()? listenScrollThreshold({
  required String containerId,
  required double threshold,
  required void Function(bool isExceeded) onScroll,
}) {
  final container = web.document.getElementById(containerId);
  if (container == null) return null;

  void check() {
    onScroll(container.scrollTop > threshold);
  }

  final handler = ((web.Event e) {
    check();
  }).toJS;

  container.addEventListener('scroll', handler);
  check();

  return () {
    container.removeEventListener('scroll', handler);
  };
}

/// Sets up a scroll listener for FanzineListStickyHeader where threshold is (headerElement.height - 50.0).
/// Returns a cleanup callback to remove the listener.
void Function()? listenStickyHeaderScroll({
  required String containerId,
  required String headerId,
  required void Function(bool isScrolled) onScroll,
}) {
  final container = web.document.getElementById(containerId);
  if (container == null) return null;

  void check() {
    final headerEl = web.document.getElementById(headerId);
    final double headerHeight = headerEl != null
        ? headerEl.getBoundingClientRect().height.toDouble()
        : 430.0;
    final double threshold = (headerHeight - 50.0).clamp(0.0, double.infinity);
    onScroll(container.scrollTop >= threshold);
  }

  final handler = ((web.Event e) {
    check();
  }).toJS;

  container.addEventListener('scroll', handler);
  check();

  return () {
    container.removeEventListener('scroll', handler);
  };
}

/// Focuses an HTML element by its DOM ID if present.
void focusElementById(String id) {
  final el = web.document.getElementById(id);
  if (el is web.HTMLElement) {
    el.focus();
  }
}

/// Focuses the first element in [ids] that is currently visible (`offsetParent != null`),
/// falling back to the first existing element if none have layout offsetParent.
void focusFirstVisibleElementByIds(List<String> ids) {
  web.HTMLElement? fallback;
  for (final id in ids) {
    final el = web.document.getElementById(id);
    if (el is web.HTMLElement) {
      fallback ??= el;
      if (el.offsetParent != null) {
        el.focus();
        return;
      }
    }
  }
  fallback?.focus();
}

/// Reads the live value of a textarea element by ID, or returns null if absent.
String? getTextareaValueById(String id) {
  final el = web.document.getElementById(id);
  if (el != null) {
    final jsEl = el as JSObject;
    if (jsEl.has('value')) {
      final raw = jsEl['value'];
      if (raw != null) {
        return (raw as JSString).toDart;
      }
    }
  }
  return null;
}

/// Returns the current cursor `selectionStart` offset for a textarea by ID (0 if unavailable).
int getTextareaSelectionStart(String id) {
  final el = web.document.getElementById(id);
  if (el != null) {
    final jsEl = el as JSObject;
    if (jsEl.has('selectionStart')) {
      final rawStart = jsEl['selectionStart'];
      final rawVal = jsEl['value'];
      if (rawStart != null) {
        final int start = (rawStart as JSNumber).toDartInt;
        final int len = rawVal != null ? (rawVal as JSString).toDart.length : start;
        return start.clamp(0, len);
      }
    }
  }
  return 0;
}

/// Updates a textarea's value and its `.grow-wrap` container's `data-replicated-value` if present.
void setTextareaValueById(String id, String value) {
  final el = web.document.getElementById(id);
  if (el is web.HTMLTextAreaElement) {
    el.value = value;
    final parent = el.parentElement;
    if (parent != null && parent.classList.contains('grow-wrap')) {
      parent.setAttribute('data-replicated-value', value);
    }
  }
}

/// Inserts [snippet] (or wraps the current selection with [wrapPrefix]/[wrapSuffix])
/// at the cursor position of the textarea with [textareaId], updating `.grow-wrap`
/// only when applicable and returning the resulting text value.
String insertTextAtCursor(
  String textareaId,
  String currentFallback,
  String snippet, {
  String? wrapPrefix,
  String? wrapSuffix,
  bool ensureNewlineBefore = false,
}) {
  final el = web.document.getElementById(textareaId);
  if (el is web.HTMLTextAreaElement) {
    final current = el.value;
    final int len = current.length;
    final int start = el.selectionStart.clamp(0, len);
    final int end = el.selectionEnd.clamp(start, len);
    final String selected = current.substring(start, end);

    final String inserted;
    final int nextSelStart;
    final int nextSelEnd;

    if (wrapPrefix != null && wrapSuffix != null) {
      final inner = selected.isNotEmpty ? selected : snippet;
      inserted = '$wrapPrefix$inner$wrapSuffix';
      if (selected.isEmpty) {
        nextSelStart = start + wrapPrefix.length;
        nextSelEnd = nextSelStart + inner.length;
      } else {
        nextSelStart = start + inserted.length;
        nextSelEnd = nextSelStart;
      }
    } else {
      final bool needsLeadingNewline = ensureNewlineBefore &&
          start > 0 &&
          current[start - 1] != '\n';
      inserted = needsLeadingNewline ? '\n$snippet' : snippet;
      nextSelStart = start + inserted.length;
      nextSelEnd = nextSelStart;
    }

    final String nextValue =
        current.substring(0, start) + inserted + current.substring(end);
    el.value = nextValue;
    final parent = el.parentElement;
    if (parent != null && parent.classList.contains('grow-wrap')) {
      parent.setAttribute('data-replicated-value', nextValue);
    }
    el.focus();
    el.setSelectionRange(nextSelStart, nextSelEnd);
    return nextValue;
  }

  if (wrapPrefix != null && wrapSuffix != null) {
    return '$currentFallback$wrapPrefix$snippet$wrapSuffix';
  }
  final bool needsLeadingNewline = ensureNewlineBefore &&
      currentFallback.isNotEmpty &&
      !currentFallback.endsWith('\n');
  return needsLeadingNewline
      ? '$currentFallback\n$snippet'
      : '$currentFallback$snippet';
}

void _ensurePageBreakBackdropScript() {
  final jsWin = web.window as JSObject;
  if (jsWin.has('__bqopdPageBreakBackdropV1')) {
    return;
  }

  final script = web.document.createElement('script') as web.HTMLScriptElement;
  script.id = 'dynamic-manuscript-page-break-backdrop';
  script.text = r'''
window.__bqopdPageBreakBackdropV1 = true;
window.__bqopdBackdropRegistry = window.__bqopdBackdropRegistry || new Map();

window.renderManuscriptPageBreakBackdrop = function(textareaId, backdropId, offsetsJson) {
  const ta = document.getElementById(textareaId);
  const backdrop = document.getElementById(backdropId);
  if (!ta || !backdrop) return;

  let offsets = [];
  try {
    offsets = typeof offsetsJson === 'string' ? JSON.parse(offsetsJson) : offsetsJson;
  } catch (_) {
    offsets = [];
  }
  if (!Array.isArray(offsets)) offsets = [];

  const prev = window.__bqopdBackdropRegistry.get(backdropId);
  if (prev) {
    if (prev.scrollHandler && prev.ta) {
      prev.ta.removeEventListener('scroll', prev.scrollHandler);
    }
    if (prev.resizeObserver) {
      prev.resizeObserver.disconnect();
    }
    if (prev.resizeTimer) {
      clearTimeout(prev.resizeTimer);
    }
  }

  function paint() {
    const liveTa = document.getElementById(textareaId);
    const liveBackdrop = document.getElementById(backdropId);
    if (!liveTa || !liveBackdrop) return;

    const text = liveTa.value || '';
    if (!offsets.length || !text.length) {
      liveBackdrop.innerHTML = '';
      liveBackdrop.style.opacity = '1';
      return;
    }

    const cs = window.getComputedStyle(liveTa);
    const width = liveTa.clientWidth;
    if (width <= 0) return;

    const padLeft = parseFloat(cs.paddingLeft) || 12;
    const padRight = parseFloat(cs.paddingRight) || 12;

    // Temporary offscreen mirror matching textarea.clientWidth & typography verbatim
    const mirror = document.createElement('div');
    mirror.style.position = 'fixed';
    mirror.style.left = '-99999px';
    mirror.style.top = '0px';
    mirror.style.visibility = 'hidden';
    mirror.style.pointerEvents = 'none';
    mirror.style.boxSizing = 'border-box';
    mirror.style.width = width + 'px';
    mirror.style.fontFamily = cs.fontFamily;
    mirror.style.fontSize = cs.fontSize;
    mirror.style.fontWeight = cs.fontWeight;
    mirror.style.fontStyle = cs.fontStyle;
    mirror.style.lineHeight = cs.lineHeight;
    mirror.style.letterSpacing = cs.letterSpacing;
    mirror.style.wordSpacing = cs.wordSpacing;
    mirror.style.tabSize = cs.tabSize || '4';
    mirror.style.paddingTop = cs.paddingTop;
    mirror.style.paddingRight = cs.paddingRight;
    mirror.style.paddingBottom = cs.paddingBottom;
    mirror.style.paddingLeft = cs.paddingLeft;
    mirror.style.whiteSpace = 'pre-wrap';
    mirror.style.wordWrap = 'break-word';
    mirror.style.overflowWrap = 'break-word';

    const textNode = document.createTextNode(text + '\n ');
    mirror.appendChild(textNode);
    document.body.appendChild(mirror);

    const mirrorRect = mirror.getBoundingClientRect();
    const totalHeight = Math.max(mirror.scrollHeight, liveTa.scrollHeight, liveTa.clientHeight);

    const breaks = [];
    const range = document.createRange();

    for (let i = 0; i < offsets.length; i++) {
      const rawOff = Number(offsets[i]);
      if (!Number.isFinite(rawOff)) continue;
      const clamped = Math.max(0, Math.min(Math.floor(rawOff), text.length));

      let rect = null;
      try {
        if (clamped < text.length) {
          range.setStart(textNode, clamped);
          range.setEnd(textNode, clamped + 1);
          const rects = range.getClientRects();
          for (let r = 0; r < rects.length; r++) {
            if (rects[r].height > 0) {
              rect = rects[r];
              break;
            }
          }
          if (!rect) rect = range.getBoundingClientRect();
        } else {
          range.setStart(textNode, text.length);
          range.setEnd(textNode, text.length);
          rect = range.getBoundingClientRect();
        }
      } catch (_) {}

      if (!rect || rect.height <= 0) continue;

      const relX = rect.left - mirrorRect.left;
      const lineTop = Math.max(0, rect.top - mirrorRect.top);
      const lineBottom = Math.max(lineTop + 1, rect.bottom - mirrorRect.top);
      const isMidLine = relX > padLeft + 3;
      const splitX = isMidLine ? Math.max(padLeft, Math.min(width - padRight, relX - 2)) : padLeft;

      breaks.push({
        isMidLine: isMidLine,
        splitX: splitX,
        lineTop: lineTop,
        lineBottom: lineBottom,
      });
    }

    // Discard temporary mirror immediately so zero duplicate text remains in DOM
    document.body.removeChild(mirror);

    if (!breaks.length) {
      liveBackdrop.innerHTML = '';
      liveBackdrop.style.opacity = '1';
      return;
    }

    const ns = 'http://www.w3.org/2000/svg';
    const svg = document.createElementNS(ns, 'svg');
    svg.setAttribute('width', String(width));
    svg.setAttribute('height', String(totalHeight));
    svg.setAttribute('viewBox', `0 0 ${width} ${totalHeight}`);
    svg.style.display = 'block';
    svg.style.position = 'absolute';
    svg.style.top = '0px';
    svg.style.left = '0px';
    svg.style.width = width + 'px';
    svg.style.height = totalHeight + 'px';
    svg.style.willChange = 'transform';
    svg.style.transform = `translate3d(0, ${-liveTa.scrollTop}px, 0)`;

    const totalPages = breaks.length + 1;

    // 1. Alternating light-grey (#e5e7eb) full-width bands for Pages 2, 4, 6, ...
    for (let p = 1; p < totalPages; p += 2) {
      const bTop = breaks[p - 1];
      const bBot = p < breaks.length ? breaks[p] : null;
      const pts = [];

      // Top boundary (left -> right)
      if (bTop.isMidLine) {
        pts.push(`M 0 ${bTop.lineBottom.toFixed(1)}`);
        pts.push(`L ${bTop.splitX.toFixed(1)} ${bTop.lineBottom.toFixed(1)}`);
        pts.push(`L ${bTop.splitX.toFixed(1)} ${bTop.lineTop.toFixed(1)}`);
        pts.push(`L ${width} ${bTop.lineTop.toFixed(1)}`);
      } else {
        pts.push(`M 0 ${bTop.lineTop.toFixed(1)}`);
        pts.push(`L ${width} ${bTop.lineTop.toFixed(1)}`);
      }

      // Bottom boundary (right -> left)
      if (bBot) {
        if (bBot.isMidLine) {
          pts.push(`L ${width} ${bBot.lineTop.toFixed(1)}`);
          pts.push(`L ${bBot.splitX.toFixed(1)} ${bBot.lineTop.toFixed(1)}`);
          pts.push(`L ${bBot.splitX.toFixed(1)} ${bBot.lineBottom.toFixed(1)}`);
          pts.push(`L 0 ${bBot.lineBottom.toFixed(1)}`);
        } else {
          pts.push(`L ${width} ${bBot.lineTop.toFixed(1)}`);
          pts.push(`L 0 ${bBot.lineTop.toFixed(1)}`);
        }
      } else {
        pts.push(`L ${width} ${totalHeight}`);
        pts.push(`L 0 ${totalHeight}`);
      }
      pts.push('Z');

      const fillPath = document.createElementNS(ns, 'path');
      fillPath.setAttribute('d', pts.join(' '));
      fillPath.setAttribute('fill', '#e5e7eb');
      svg.appendChild(fillPath);
    }

    // 2. Stepped dashed split lines tracing the exact word handoff at each page break
    const rightEdge = Math.max(padLeft + 10, width - padRight);
    for (let i = 0; i < breaks.length; i++) {
      const b = breaks[i];
      const d = b.isMidLine
        ? `M ${padLeft.toFixed(1)} ${b.lineBottom.toFixed(1)} L ${b.splitX.toFixed(1)} ${b.lineBottom.toFixed(1)} L ${b.splitX.toFixed(1)} ${b.lineTop.toFixed(1)} L ${rightEdge.toFixed(1)} ${b.lineTop.toFixed(1)}`
        : `M ${padLeft.toFixed(1)} ${b.lineTop.toFixed(1)} L ${rightEdge.toFixed(1)} ${b.lineTop.toFixed(1)}`;

      const linePath = document.createElementNS(ns, 'path');
      linePath.setAttribute('d', d);
      linePath.setAttribute('fill', 'none');
      linePath.setAttribute('stroke', '#64748b');
      linePath.setAttribute('stroke-width', '1.25');
      linePath.setAttribute('stroke-dasharray', '5 4');
      svg.appendChild(linePath);
    }

    liveBackdrop.innerHTML = '';
    liveBackdrop.appendChild(svg);
    liveBackdrop.style.opacity = '1';
  }

  paint();

  const scrollHandler = () => {
    const svgEl = backdrop.firstElementChild;
    if (svgEl) {
      svgEl.style.transform = `translate3d(0, ${-ta.scrollTop}px, 0)`;
    }
  };
  ta.addEventListener('scroll', scrollHandler, { passive: true });

  const stateObj = { ta: ta, scrollHandler: scrollHandler, resizeObserver: null, resizeTimer: null };
  if (typeof ResizeObserver !== 'undefined') {
    let lastWidth = ta.clientWidth;
    const ro = new ResizeObserver(() => {
      const nextW = ta.clientWidth;
      if (nextW === lastWidth) return;
      lastWidth = nextW;
      if (stateObj.resizeTimer) clearTimeout(stateObj.resizeTimer);
      stateObj.resizeTimer = setTimeout(() => paint(), 120);
    });
    ro.observe(ta);
    stateObj.resizeObserver = ro;
  }

  window.__bqopdBackdropRegistry.set(backdropId, stateObj);
};

window.dimManuscriptPageBreakBackdrop = function(backdropId) {
  const backdrop = document.getElementById(backdropId);
  if (backdrop && backdrop.firstElementChild && backdrop.style.opacity !== '0.35') {
    backdrop.style.opacity = '0.35';
  }
};

window.clearManuscriptPageBreakBackdrop = function(backdropId) {
  const prev = window.__bqopdBackdropRegistry && window.__bqopdBackdropRegistry.get(backdropId);
  if (prev) {
    if (prev.scrollHandler && prev.ta) {
      prev.ta.removeEventListener('scroll', prev.scrollHandler);
    }
    if (prev.resizeObserver) {
      prev.resizeObserver.disconnect();
    }
    if (prev.resizeTimer) {
      clearTimeout(prev.resizeTimer);
    }
    window.__bqopdBackdropRegistry.delete(backdropId);
  }
  const backdrop = document.getElementById(backdropId);
  if (backdrop) {
    backdrop.innerHTML = '';
    backdrop.style.opacity = '1';
  }
};
''';
  web.document.head?.appendChild(script);
}

@JS('renderManuscriptPageBreakBackdrop')
external void _renderManuscriptPageBreakBackdrop(
  JSString textareaId,
  JSString backdropId,
  JSString offsetsJson,
);

@JS('dimManuscriptPageBreakBackdrop')
external void _dimManuscriptPageBreakBackdrop(JSString backdropId);

@JS('clearManuscriptPageBreakBackdrop')
external void _clearManuscriptPageBreakBackdrop(JSString backdropId);

/// Renders full-width alternating light-grey page shading and stepped dashed
/// page-break split lines behind the transparent flat-text `<textarea>`.
void renderManuscriptPageBreakBackdrop(
  String textareaId,
  String backdropId,
  List<int> pageStartOffsets,
) {
  try {
    _ensurePageBreakBackdropScript();
    final jsonArr = '[${pageStartOffsets.join(",")}]';
    _renderManuscriptPageBreakBackdrop(
      textareaId.toJS,
      backdropId.toJS,
      jsonArr.toJS,
    );
  } catch (e) {
    print('[renderManuscriptPageBreakBackdrop Error] $e');
  }
}

/// Softly dims the page-break backdrop while typing (zero reflow/recompilation).
void dimManuscriptPageBreakBackdrop(String backdropId) {
  try {
    _ensurePageBreakBackdropScript();
    _dimManuscriptPageBreakBackdrop(backdropId.toJS);
  } catch (_) {}
}

/// Clears the page-break backdrop SVG and detaches its scroll/resize observers.
void clearManuscriptPageBreakBackdrop(String backdropId) {
  try {
    _ensurePageBreakBackdropScript();
    _clearManuscriptPageBreakBackdrop(backdropId.toJS);
  } catch (_) {}
}

/// Attaches a `keydown` listener on `window` that invokes [onEscape] when Escape
/// is pressed, returning a disposer callback.
void Function()? listenEscapeKey(void Function() onEscape) {
  try {
    late final JSFunction listener;
    listener = ((web.Event rawEvent) {
      if (getEventKey(rawEvent) == 'Escape') {
        onEscape();
      }
    }).toJS;
    web.window.addEventListener('keydown', listener);
    return () {
      try {
        web.window.removeEventListener('keydown', listener);
      } catch (_) {}
    };
  } catch (_) {
    return null;
  }
}

/// Attaches a listener for `bqopd:email-verified` events dispatched when
/// background tab focus/visibility reload detects email verification completion.
void Function()? listenEmailVerifiedEvent(void Function() onVerified) {
  try {
    late final JSFunction listener;
    listener = ((web.Event _) {
      onVerified();
    }).toJS;
    web.window.addEventListener('bqopd:email-verified', listener);
    return () {
      try {
        web.window.removeEventListener('bqopd:email-verified', listener);
      } catch (_) {}
    };
  } catch (_) {
    return null;
  }
}

/// Returns true when the scroll container is within [threshold] px of its bottom.
bool isContainerNearBottom(String containerId, {double threshold = 80.0}) {
  try {
    final el = web.document.getElementById(containerId);
    if (el == null) return true;
    final remaining = el.scrollHeight - (el.scrollTop + el.clientHeight);
    return remaining <= threshold;
  } catch (_) {
    return true;
  }
}

/// Locks or unlocks `document.body` background scrolling (e.g. fullscreen overlay).
void setBodyScrollLocked(bool locked) {
  try {
    final body = web.document.body;
    if (body == null) return;
    body.style.overflow = locked ? 'hidden' : '';
  } catch (_) {}
}

/// Imperatively updates an `<input>` element's `.value` so command history
/// navigation stays synchronized with the browser DOM even when unchanged keys fire.
void setInputValueById(String id, String value) {
  try {
    final el = web.document.getElementById(id);
    if (el != null && el.isA<web.HTMLInputElement>()) {
      (el as web.HTMLInputElement).value = value;
    }
  } catch (_) {}
}

/// Tracks mobile `window.visualViewport` resize/scroll so fullscreen overlays
/// stay pinned cleanly above the soft keyboard on browsers that do NOT resize
/// the layout viewport for the keyboard (notably iOS Safari).
/// Emits `(0, 0)` when the layout viewport already matches the visual viewport
/// (or differs by < 120px, e.g. Android Chrome toolbar/autofill transitions)
/// so callers stay on native `position: fixed; top: 0; bottom: 0` with zero gap.
void Function()? listenVisualViewportChange(
  void Function(double height, double offsetTop) onChange,
) {
  try {
    final vv = web.window.visualViewport;
    if (vv == null) return null;

    void emit() {
      final innerH = web.window.innerHeight.toDouble();
      final vvH = vv.height.toDouble();
      final vvTop = vv.offsetTop.toDouble();
      final keyboardDelta = innerH - vvH;
      if (keyboardDelta <= 120) {
        onChange(0, 0);
      } else {
        onChange(vvH, vvTop);
      }
    }

    final listener = ((web.Event _) => emit()).toJS;
    vv.addEventListener('resize', listener);
    vv.addEventListener('scroll', listener);
    web.window.addEventListener('resize', listener);
    emit();

    return () {
      try {
        vv.removeEventListener('resize', listener);
        vv.removeEventListener('scroll', listener);
        web.window.removeEventListener('resize', listener);
      } catch (_) {}
    };
  } catch (_) {
    return null;
  }
}

final Map<String, int> _activeAsciiFxTokens = <String, int>{};
final Map<String, int> _activeAsciiFxRafs = <String, int>{};
final Map<String, int> _activeAsciiFxTimers = <String, int>{};

/// Stops any active Bubble Tea-style ASCII FX loop running on [elementId].
void stopTerminalAsciiFx(String elementId) {
  final raf = _activeAsciiFxRafs.remove(elementId);
  if (raf != null) {
    try {
      web.window.cancelAnimationFrame(raf);
    } catch (_) {}
  }
  final timer = _activeAsciiFxTimers.remove(elementId);
  if (timer != null) {
    try {
      web.window.clearTimeout(timer);
    } catch (_) {}
  }
  _activeAsciiFxTokens[elementId] = (_activeAsciiFxTokens[elementId] ?? 0) + 1;
  try {
    final el = web.document.getElementById(elementId) as web.HTMLElement?;
    if (el != null) {
      el.textContent = '';
      el.style.display = 'none';
    }
  } catch (_) {}
}

/// Plays a 60fps, zero-`setState()` Bubble Tea-style ASCII / Braille animation
/// directly inside the `<pre>` node with [elementId], respecting
/// `prefers-reduced-motion`.
///
/// Supported [fxKind] values: `'boot'`, `'unlock'`, `'kill'`, `'buy'`, `'listen'`, `'denied'`.
void playTerminalAsciiFx(String elementId, String fxKind, String label) {
  try {
    final el = web.document.getElementById(elementId) as web.HTMLElement?;
    if (el == null) return;

    stopTerminalAsciiFx(elementId);
    final token = (_activeAsciiFxTokens[elementId] ?? 0) + 1;
    _activeAsciiFxTokens[elementId] = token;

    final reducedMotion =
        web.window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    const braille = ['⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏'];
    const scramble = '▓▒░#*%+=/\\<>0123456789ABCDEF';
    const bars = ['▁', '▂', '▃', '▄', '▅', '▆', '▇', '█'];

    String color = '#00FF41';
    String finalText = label;
    int durationMs = 1100;
    int holdMs = 1400;

    switch (fxKind) {
      case 'boot':
        color = '#00FF41';
        finalText = label.isEmpty ? 'SECTOR 7G // LINK ESTABLISHED' : label;
        durationMs = 900;
        holdMs = 1100;
      case 'unlock':
        color = '#00FF41';
        finalText =
            label.isEmpty ? '╔══ CLACK-HISS // ACCESS GRANTED ══╗' : label;
        durationMs = 950;
        holdMs = 1800;
      case 'kill':
        color = '#f87171';
        finalText = label.isEmpty ? '▓▓▓ TARGET DOWN ▓▓▓' : label;
        durationMs = 750;
        holdMs = 1800;
      case 'denied':
        color = '#f87171';
        finalText = label.isEmpty ? '!! ACCESS DENIED !!' : label;
        durationMs = 520;
        holdMs = 1200;
      case 'buy':
        color = '#38bdf8';
        finalText = label.isEmpty ? '── [ DISPENSED ] ──' : label;
        durationMs = 620;
        holdMs = 1200;
      case 'listen':
        color = '#f472b6';
        finalText = label.isEmpty ? 'CHROME RUST VOL. 4' : label;
        durationMs = 0; // looping equalizer until muted/stopped
        holdMs = 0;
      default:
        break;
    }

    el.style.display = 'block';
    el.style.color = color;

    if (reducedMotion && fxKind != 'listen') {
      el.textContent = finalText;
      _activeAsciiFxTimers[elementId] = web.window.setTimeout(
        (() {
          if (_activeAsciiFxTokens[elementId] != token) return;
          el.textContent = '';
          el.style.display = 'none';
        }).toJS,
        holdMs.toJS,
      );
      return;
    }

    final startMs = DateTime.now().millisecondsSinceEpoch;
    var seed = startMs & 0xFFFF;
    int nextRand(int max) {
      seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
      return seed % max;
    }

    late void Function(num) frame;
    frame = (num _) {
      if (_activeAsciiFxTokens[elementId] != token) return;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final elapsed = nowMs - startMs;

      if (fxKind == 'listen') {
        final tick = elapsed ~/ 90;
        final eqBuf = StringBuffer();
        for (int i = 0; i < 12; i++) {
          final wave = ((tick + i * 2) % bars.length);
          final idx = (wave + nextRand(2)) % bars.length;
          eqBuf.write(bars[idx]);
        }
        el.textContent = '${braille[tick % braille.length]} $eqBuf  $finalText';
        _activeAsciiFxRafs[elementId] =
            web.window.requestAnimationFrame(frame.toJS);
        return;
      }

      final progress = durationMs <= 0
          ? 1.0
          : (elapsed / durationMs).clamp(0.0, 1.0);

      if (fxKind == 'kill' && progress < 0.55) {
        final burstLen = finalText.length.clamp(12, 32);
        final buf = StringBuffer();
        for (int i = 0; i < burstLen; i++) {
          buf.write(scramble[nextRand(scramble.length)]);
        }
        el.textContent = buf.toString();
      } else if (fxKind == 'denied' && progress < 1.0) {
        final shift = ((elapsed ~/ 45) % 2 == 0) ? '  ' : '';
        el.textContent = '$shift$finalText';
      } else {
        // Decrypt left-to-right with Braille spinner prefix
        final revealed = (finalText.length * progress).floor();
        final buf = StringBuffer();
        if (progress < 1.0) {
          buf.write('${braille[(elapsed ~/ 65) % braille.length]} ');
        }
        for (int i = 0; i < finalText.length; i++) {
          final ch = finalText[i];
          if (i < revealed || ch == ' ') {
            buf.write(ch);
          } else {
            buf.write(scramble[nextRand(scramble.length)]);
          }
        }
        el.textContent = buf.toString();
      }

      if (progress < 1.0) {
        _activeAsciiFxRafs[elementId] =
            web.window.requestAnimationFrame(frame.toJS);
      } else {
        el.textContent = finalText;
        _activeAsciiFxRafs.remove(elementId);
        _activeAsciiFxTimers[elementId] = web.window.setTimeout(
          (() {
            if (_activeAsciiFxTokens[elementId] != token) return;
            el.textContent = '';
            el.style.display = 'none';
          }).toJS,
          holdMs.toJS,
        );
      }
    };

    _activeAsciiFxRafs[elementId] =
        web.window.requestAnimationFrame(frame.toJS);
  } catch (_) {}
}

/// Attaches a `pagehide` listener on `window` so disposable guest clones can
/// fire a best-effort abandon-to-NPC signal when the tab closes.
void Function()? listenPageHide(void Function() onPageHide) {
  try {
    final listener = ((web.Event _) {
      onPageHide();
    }).toJS;
    web.window.addEventListener('pagehide', listener);
    return () {
      try {
        web.window.removeEventListener('pagehide', listener);
      } catch (_) {}
    };
  } catch (_) {
    return null;
  }
}


