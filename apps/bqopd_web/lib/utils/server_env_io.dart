import 'dart:io';

/// Reads a runtime server environment variable on VM / Cloud Run targets.
String? getServerEnvVar(String name) {
  final value = Platform.environment[name];
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
