/// Shared image upload validation and sanitization rules matching `storage.rules`.
class ImageUploadValidator {
  /// Matches `request.resource.size < 20 * 1024 * 1024` in `storage.rules`.
  static const int maxBytes = 20 * 1024 * 1024;

  /// Upper bound per side when re-encoding non-GIF images via `<canvas>`.
  static const int maxDimensionPx = 4096;

  /// Browser `<input type="file" accept="...">` filter.
  static const String acceptAttribute =
      'image/jpeg,image/png,image/webp,image/gif';

  static const Set<String> allowedMimeTypes = {
    'image/jpeg',
    'image/jpg',
    'image/png',
    'image/webp',
    'image/gif',
  };

  static const Map<String, String> _extensionToMime = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'gif': 'image/gif',
  };

  static String _extensionOf(String fileName) {
    final trimmed = fileName.trim().toLowerCase();
    final dot = trimmed.lastIndexOf('.');
    if (dot < 0 || dot == trimmed.length - 1) return '';
    return trimmed.substring(dot + 1);
  }

  /// Resolves a canonical MIME type (`image/jpeg`, `image/png`, `image/webp`,
  /// `image/gif`), or returns `''` if unsupported.
  static String resolveMimeType({
    required String fileName,
    String? mimeType,
  }) {
    final normalizedMime = (mimeType ?? '').trim().toLowerCase();
    if (normalizedMime.isNotEmpty) {
      if (normalizedMime == 'image/jpg') return 'image/jpeg';
      if (allowedMimeTypes.contains(normalizedMime)) return normalizedMime;
      return '';
    }
    return _extensionToMime[_extensionOf(fileName)] ?? '';
  }

  /// Returns `true` when [resolvedMime] is GIF (preserve animation frames).
  static bool isGifMime(String resolvedMime) =>
      resolvedMime.trim().toLowerCase() == 'image/gif';

  /// Chooses the `<canvas>` export MIME type for non-GIF images.
  static String sanitizeOutputMimeType(String resolvedMime) {
    switch (resolvedMime.trim().toLowerCase()) {
      case 'image/png':
        return 'image/png';
      case 'image/webp':
        return 'image/webp';
      case 'image/gif':
        return 'image/gif';
      default:
        return 'image/jpeg';
    }
  }

  /// Validates an image upload against `storage.rules` type and `< 20 MB` limits.
  /// Returns a user-facing error message if invalid, or `null` when valid.
  static String? validate({
    required String fileName,
    String? mimeType,
    required int sizeBytes,
  }) {
    final resolvedMime = resolveMimeType(
      fileName: fileName,
      mimeType: mimeType,
    );
    if (resolvedMime.isEmpty) {
      return 'Unsupported image format. Please choose a JPEG, PNG, WebP, or GIF image.';
    }
    if (sizeBytes <= 0) {
      return 'Selected image file is empty.';
    }
    if (sizeBytes >= maxBytes) {
      final sizeMb = (sizeBytes / (1024 * 1024)).toStringAsFixed(1);
      return 'Image "$fileName" is $sizeMb MB, which exceeds the 20 MB limit.';
    }
    return null;
  }

  /// Proportionally scales `(width, height)` so neither side exceeds [maxSide].
  static ({int width, int height}) computeScaledDimensions(
    int width,
    int height, {
    int maxSide = maxDimensionPx,
  }) {
    if (width <= 0 || height <= 0) {
      return (width: 0, height: 0);
    }
    if (width <= maxSide && height <= maxSide) {
      return (width: width, height: height);
    }
    if (width >= height) {
      final scaledH = ((height * maxSide) / width).round().clamp(1, maxSide);
      return (width: maxSide, height: scaledH);
    } else {
      final scaledW = ((width * maxSide) / height).round().clamp(1, maxSide);
      return (width: scaledW, height: maxSide);
    }
  }
}
