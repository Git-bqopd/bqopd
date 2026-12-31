import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:bqopd_core/bqopd_core.dart';
import '../services/user_bootstrap.dart';

class FirebaseAuthRepository implements IAuthRepository {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  @override
  Stream<AuthUser?> get authStateChanges => _auth.authStateChanges().map((u) {
    return u != null
        ? AuthUser(uid: u.uid, email: u.email, isAnonymous: u.isAnonymous)
        : null;
  });

  @override
  Future<void> login(String email, String password) async {
    await _auth.signInWithEmailAndPassword(email: email, password: password);
    // ensureUserDocument stays in core as it uses pure Firestore/Auth if available
    await ensureUserDocument();
  }

  @override
  Future<void> register({
    required String email,
    required String password,
    required String username,
  }) async {
    final cleanHandle = HandleValidator.normalize(username);
    final handleError = HandleValidator.validate(cleanHandle);
    if (handleError != null) {
      throw Exception(handleError);
    }

    final shortcodeKey = cleanHandle.toUpperCase();
    final checks = await Future.wait([
      _db.collection('usernames').doc(cleanHandle).get(),
      _db.collection('shortcodes').doc(shortcodeKey).get(),
      _db.collection('shortcodes').doc(cleanHandle).get(),
    ]);
    if (checks.any((snap) => snap.exists)) {
      throw Exception('Username @$cleanHandle is already taken.');
    }

    final cred = await _auth.createUserWithEmailAndPassword(email: email, password: password);
    if (cred.user != null) {
      final batch = _db.batch();
      batch.set(_db.collection('Users').doc(cred.user!.uid), {
        'uid': cred.user!.uid,
        'email': email,
        'username': cleanHandle,
        'createdAt': FieldValue.serverTimestamp(),
        'Editor': false,
        'bio': '',
        'firstName': '',
        'lastName': '',
      });
      batch.set(_db.collection('usernames').doc(cleanHandle), {
        'uid': cred.user!.uid,
        'isManaged': false,
        'updatedAt': FieldValue.serverTimestamp(),
      });
      batch.set(_db.collection('shortcodes').doc(shortcodeKey), {
        'type': 'user',
        'contentId': cred.user!.uid,
        'displayCode': cleanHandle,
        'createdAt': FieldValue.serverTimestamp(),
      });
      try {
        await batch.commit();
      } catch (e) {
        await cred.user!.delete().catchError((_) {});
        rethrow;
      }
      if (!cred.user!.emailVerified) {
        await cred.user!.sendEmailVerification().catchError((_) {});
      }
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  /// Reloads the signed-in Firebase Auth user and forces an ID token refresh
  /// when [User.emailVerified] becomes `true` so Firestore rules and Cloud
  /// Functions immediately receive `email_verified: true`.
  Future<bool> reloadAndCheckEmailVerified() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    await user.reload();
    final updated = _auth.currentUser;
    if (updated == null || !updated.emailVerified) return false;
    await updated.getIdToken(true);
    return true;
  }

  @override
  Future<void> logout() async => await _auth.signOut();

  @override
  AuthUser? get currentUser {
    final u = _auth.currentUser;
    return u != null
        ? AuthUser(uid: u.uid, email: u.email, isAnonymous: u.isAnonymous)
        : null;
  }
}