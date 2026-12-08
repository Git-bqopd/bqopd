import 'package:bqopd_core/bqopd_core.dart';
import 'package:test/test.dart';

void main() {
  group('ImageUploadValidator', () {
    test('accepts JPEG, PNG, WebP, and GIF under 20 MB', () {
      expect(
        ImageUploadValidator.validate(
          fileName: 'photo.jpg',
          mimeType: 'image/jpeg',
          sizeBytes: 1024 * 1024,
        ),
        isNull,
      );
      expect(
        ImageUploadValidator.validate(
          fileName: 'scan.png',
          mimeType: 'image/png',
          sizeBytes: 5 * 1024 * 1024,
        ),
        isNull,
      );
      expect(
        ImageUploadValidator.validate(
          fileName: 'plate.webp',
          mimeType: 'image/webp',
          sizeBytes: 2 * 1024 * 1024,
        ),
        isNull,
      );
      expect(
        ImageUploadValidator.validate(
          fileName: 'anim.gif',
          mimeType: 'image/gif',
          sizeBytes: 512 * 1024,
        ),
        isNull,
      );
    });

    test('falls back to filename extension when browser omits MIME type', () {
      expect(
        ImageUploadValidator.validate(
          fileName: 'cover.WEBP',
          mimeType: '',
          sizeBytes: 1024,
        ),
        isNull,
      );
      expect(
        ImageUploadValidator.resolveMimeType(fileName: 'art.jpg', mimeType: ''),
        equals('image/jpeg'),
      );
    });

    test('rejects SVG, HEIC, PDF, and unknown formats', () {
      for (final bad in [
        ('vector.svg', 'image/svg+xml'),
        ('iphone.heic', 'image/heic'),
        ('doc.pdf', 'application/pdf'),
        ('script.html', 'text/html'),
        ('unknown.bin', ''),
      ]) {
        final err = ImageUploadValidator.validate(
          fileName: bad.$1,
          mimeType: bad.$2,
          sizeBytes: 1000,
        );
        expect(err, isNotNull);
        expect(err, contains('Unsupported image format'));
      }
    });

    test('rejects empty files and files >= 20 MB', () {
      expect(
        ImageUploadValidator.validate(
          fileName: 'empty.png',
          mimeType: 'image/png',
          sizeBytes: 0,
        ),
        contains('empty'),
      );
      expect(
        ImageUploadValidator.validate(
          fileName: 'huge.png',
          mimeType: 'image/png',
          sizeBytes: 20 * 1024 * 1024,
        ),
        contains('20 MB'),
      );
    });

    test('computeScaledDimensions preserves aspect ratio within maxSide', () {
      expect(
        ImageUploadValidator.computeScaledDimensions(2000, 3200),
        equals((width: 2000, height: 3200)),
      );
      expect(
        ImageUploadValidator.computeScaledDimensions(8000, 4000),
        equals((width: 4096, height: 2048)),
      );
      expect(
        ImageUploadValidator.computeScaledDimensions(5000, 10000),
        equals((width: 2048, height: 4096)),
      );
    });
  });
}
