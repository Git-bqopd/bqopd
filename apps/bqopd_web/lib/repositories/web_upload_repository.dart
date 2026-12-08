import 'dart:convert';
import 'dart:typed_data';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/web_shortcode_service.dart';

class WebUploadRepository implements IUploadRepository {
  @override
  Future<String> uploadBytes(Uint8List bytes, String path, String contentType) async {
    return await stUpload(path, bytes, contentType);
  }

  @override
  Future<void> saveImageMetadata(Map<String, dynamic> data) async {
    final imageId = 'img_${DateTime.now().millisecondsSinceEpoch}';
    final String? email = getCurrentUserEmail();
    final bool useVanity =
        email != null && email.trim().toLowerCase() == 'kevin@712liberty.com';
    final String shortCode = await WebShortcodeService.reserveUniqueCode(
          isVanity: useVanity,
        ) ??
        imageId.substring(imageId.length - 7).toUpperCase();

    final dataToSave = Map<String, dynamic>.from(data);
    dataToSave['shortCode'] = shortCode;
    dataToSave['originShortCode'] = shortCode;
    dataToSave['timestamp'] = WebFieldValue.serverTimestamp();
    await fsSetDoc('images/$imageId', jsonEncode(dataToSave), true);
    await WebShortcodeService.registerShortcode(
      displayCode: shortCode,
      contentType: 'image',
      contentId: imageId,
    );
  }

  @override
  Future<Map<String, dynamic>?> lookupUserByHandle(String handle) async {
    final cleanHandle = handle.toLowerCase().replaceAll('@', '');
    final resStr = await fsQuery('profiles', 'username', '==', jsonEncode(cleanHandle), '');
    final List docs = jsonDecode(resStr);

    if (docs.isNotEmpty) {
      final doc = docs.first;
      final data = doc['data'];
      return {
        'uid': doc['id'],
        'name': data['displayName'] ?? data['username'] ?? handle,
      };
    }
    return null;
  }
}