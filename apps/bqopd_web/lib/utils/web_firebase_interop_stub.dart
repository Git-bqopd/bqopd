import 'dart:async';
import 'web_firebase_interop.dart';

/// Stub implementation for non-web environments (Server SSR / AOT VM).
/// Pure Dart signatures with zero browser/JS dependencies, matching the
/// exact public API surface of [web_firebase_interop_web.dart].

/// Non-web fallback subscription implementing [FirebaseSubscription] to safely
/// absorb cancellation callbacks without runtime null-check exceptions.
class StubSubscription implements FirebaseSubscription {
  @override
  void callAsFunction() {}
}

/// Stub for generating 2000x3200 map cover page on non-web environments.
Future<String> renderMapCoverPage(String configJson) async {
  return '{}';
}

/// Stub for generating multi-page publisher layouts on non-web environments.
Future<String> renderPublisherPages(String text) async {
  return '[]';
}

/// Stub for rendering a single publisher layout on non-web environments.
Future<String> renderPublisherPage(String text) async {
  return '{}';
}

/// Stub for rendering a single PageLayoutSheet onto a preview canvas on non-web environments.
Future<void> renderSheetPreviewToCanvas(
  String canvasId,
  String sheetJson,
) async {}

/// Zero-pixel dry-run measurement stub returning 0 pages on non-web targets.
Future<int> measurePublisherPages(String text) async {
  return 0;
}

/// Stub for server-side verified address geocoding on non-web environments.
Future<String?> geocodeAddress(String address) async {
  return null;
}

/// Generic Cloud Function callable bridge stub.
Future<String> fnCall(String name, String dataStr) async {
  return '{}';
}

Future<void> loginWithFirebase(String email, String password) async {}

Future<void> registerWithFirebase(
    String email,
    String password,
    String username,
    ) async {}

Future<void> sendPasswordResetEmail(String email) async {}

Future<void> sendPasswordResetWithFirebase(String email) async {}

Future<Map<String, dynamic>> signInWithGoogleFirebase() async => const {};

Future<Map<String, dynamic>> checkGoogleAuthStatusFirebase({
  bool consumeError = true,
}) async =>
    const {};

Future<String> claimHandleWithFirebase(
    String username, {
      String? displayName,
      String? photoUrl,
    }) async =>
    '';

Future<void> logoutFromFirebase() async {}

String? getCurrentUserId() => null;

String? getCurrentUserEmail() => null;

bool isCurrentUserAnonymous() => false;

Future<String> signInAsGuestClone() async => '';

bool isCurrentUserEmailVerified() => false;

Future<bool> reloadAndCheckEmailVerified() async => false;

Future<String> sendEmailVerificationFirebase() async => '';

Future<String> applyEmailActionCodeFirebase(String oobCode) async => '';

Future<String> verifyPasswordResetCodeFirebase(String oobCode) async => '';

Future<String> confirmPasswordResetFirebase(String oobCode, String newPassword) async => '';

Future<String> checkAndApplyRecoverEmailFirebase(String oobCode) async => '';

List<String> getCurrentUserProviderIds() => const [];

Future<void> reauthenticateWithPasswordFirebase(String currentPassword) async {}

Future<void> reauthenticateWithGoogleFirebase() async {}

Future<void> changePasswordWithFirebase(
    String currentPassword, String newPassword) async {}

Future<String> deleteMyAccountWithFirebase() async => '{"status":"success"}';

void logAnalyticsEvent(String eventName, {Map<String, dynamic>? params}) {}

Future<Map<String, dynamic>> getAuthClaims({bool forceRefresh = false}) async => const {};

void onAuthStateChangedListener(void Function(String?, String?) callback) {}

Future<String> fsGetDoc(String path) async => '{"exists": false}';

FirebaseSubscription fsListenDoc(
    String path,
    void Function(String) dartCallback, {
    void Function(String)? onError,
    }) =>
    StubSubscription();

FirebaseSubscription fsListenQuery(
    String path,
    String? field,
    String? op,
    String? valueJson,
    String? orderBy,
    bool? desc,
    void Function(String) dartCallback, {
    void Function(String)? onError,
    }) =>
    StubSubscription();

FirebaseSubscription fsListenQueryMulti(
    String path,
    List<Map<String, dynamic>> filters,
    void Function(String) dartCallback, {
    String? orderBy,
    bool desc = false,
    void Function(String)? onError,
    }) =>
    StubSubscription();

FirebaseSubscription fsListenQueryLimit(
    String path,
    void Function(String) dartCallback, {
    String? orderBy,
    bool desc = false,
    int limit = 50,
    void Function(String)? onError,
    }) =>
    StubSubscription();

FirebaseSubscription fsListenPublishedFanzineImages(
    String fanzineId,
    void Function(String) dartCallback, {
    void Function(String)? onError,
    }) =>
    StubSubscription();

FirebaseSubscription fsListenCommentsForImage(
    String imageId,
    String currentUid,
    void Function(String) dartCallback,
    ) =>
    StubSubscription();

Future<String> fsQuery(
    String path,
    String field,
    String op,
    String valueJson,
    String orderBy,
    ) async =>
    '[]';

Future<String> fsQueryMulti(
    String path,
    List<Map<String, dynamic>> filters, {
    String? orderBy,
    bool desc = false,
    int? limit,
    }) async =>
    '[]';

Future<String> fsQueryLimit(
    String path,
    String? field,
    String? op,
    String? valueJson,
    String? orderBy,
    bool? desc,
    int limitCount,
    ) async =>
    '[]';

Future<String> fsQueryPrefix(
    String path,
    String field,
    String prefix, {
      int limit = 20,
    }) async =>
    '[]';

Future<String> fsQueryPaged(
    String path, {
      String? field,
      String? op,
      String? valueJson,
      String? orderBy,
      bool desc = false,
      String? startAfterJson,
      int limit = 20,
    }) async =>
    '[]';

Future<void> fsUpdateDoc(String path, String dataStr) async {}

Future<void> fsSetDoc(String path, String dataStr, bool merge) async {}

Future<void> fsDeleteDoc(String path) async {}

Future<String> fsAddDoc(String path, String dataStr) async => '';

Future<void> fsBatchCommit(String opsStr) async {}

Future<String> stUpload(
    String path,
    List<int> bytes,
    String contentType,
    ) async =>
    '';

void pickAndReadFile(
    String inputId,
    void Function(String base64, String fileName, String objectUrl) callback,
    ) {}

void readInputFile(
    String inputId,
    void Function(String base64, String fileName, String objectUrl) callback,
    ) {}

Future<String> getPlacePredictions(String input) async => '[]';

void renderEntityMap(String containerId, String markersJson) {}

Future<Map<String, dynamic>?> callSetUserRoles(String uid, Map<String, bool> roles) async => null;

Future<Map<String, dynamic>?> callSetUserDisabledStatus(
  String uid,
  bool disabled, {
  String? reason,
}) async =>
    null;

class WebFieldValue {
  static Map<String, dynamic> serverTimestamp() => {'__op': 'serverTimestamp'};
  static Map<String, dynamic> increment(num val) => {
    '__op': 'increment',
    'value': val,
  };
  static Map<String, dynamic> arrayUnion(List<dynamic> elements) => {
    '__op': 'arrayUnion',
    'values': elements,
  };
  static Map<String, dynamic> arrayRemove(List<dynamic> elements) => {
    '__op': 'arrayRemove',
    'values': elements,
  };
  static Map<String, dynamic> delete() => {'__op': 'delete'};
}