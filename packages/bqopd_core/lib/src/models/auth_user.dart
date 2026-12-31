import 'package:equatable/equatable.dart';

/// A pure Dart representation of a User, decoupled from firebase_auth.
class AuthUser extends Equatable {
  final String uid;
  final String? email;
  final bool isAnonymous;

  const AuthUser({
    required this.uid,
    this.email,
    this.isAnonymous = false,
  });

  @override
  List<Object?> get props => [uid, email, isAnonymous];
}