import 'dart:convert';
import 'web_firebase_interop.dart';
import 'unsaved_fanzine_registry.dart';
import 'package:bqopd_core/bqopd_core.dart';

/// Maps the serialized ISO string back into a pure Dart DateTime object.
/// This completely eliminates the need for cloud_firestore's Timestamp class in the Jaspr Web app.
Map<String, dynamic> restoreTimestamps(Map<String, dynamic>? data) {
  if (data == null) return {};
  final res = <String, dynamic>{};
  data.forEach((k, v) {
    res[k] = _processValue(v);
  });
  return res;
}

dynamic _processValue(dynamic v) {
  if (v is Map) {
    // Intercept our custom JS interop timestamp format
    if (v['__type'] == 'timestamp') {
      return DateTime.parse(v['iso']);
    }
    // Recursively process nested maps
    return restoreTimestamps(Map<String, dynamic>.from(v));
  } else if (v is List) {
    // Recursively process arrays
    return v.map((e) => _processValue(e)).toList();
  }
  return v;
}

/// Builds an optional dimension suffix (` | WxH` or ` | ratio=R`) from an image or page metadata map
/// so [PublisherLayoutEngine] preserves the image's natural aspect ratio without stretching.
String _buildDimensionSuffix(Map<String, dynamic>? meta) {
  if (meta == null) return '';
  final num? w = meta['width'] as num?;
  final num? h = meta['height'] as num?;
  if (w != null && h != null && w > 0 && h > 0) {
    return ' | ${w.toInt()}x${h.toInt()}';
  }
  final num? ratio = meta['aspectRatio'] as num?;
  if (ratio != null && ratio > 0) {
    return ' | ratio=${ratio.toDouble().toStringAsFixed(4)}';
  }
  return '';
}

/// Resolves the mapping of "img01", "img02" etc. to their actual URLs and natural dimensions
/// for a given fanzine and replaces any occurrences of [[imgXX]] or {{imgXX}} in the text
/// with {{IMAGE: url | WxH}}.
///
/// EXTENDED: Also scans for potential fanzine shortcodes (e.g. {{NCbqopdQ}} or [[NCbqopdQ]]),
/// resolves their cover images and dimensions from Firestore or the local temporary memory registry,
/// and swaps them with the appropriate {{IMAGE: coverUrl | WxH}} layout tag in-place.
Future<String> resolveAndReplaceShortcodes(String fanzineId, String text) async {
  if (fanzineId.isEmpty || text.isEmpty) return text;
  try {
    // 1. Fetch fanzine page document models (check unsaved memory registry first)
    List<Map<String, dynamic>> pagesList = [];
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final pgs = UnsavedFanzineRegistry.pages[fanzineId] ?? [];
      pagesList = pgs.map((p) => {
        'id': p.id,
        'imageId': p.imageId,
        'imageUrl': p.imageUrl,
        'gridUrl': p.gridUrl,
        'listUrl': p.listUrl,
        'pageNumber': p.pageNumber,
        'width': p.width,
        'height': p.height,
      }).toList();
    } else {
      final pagesRes = await fsQuery('fanzines/$fanzineId/pages', '', '', '', 'pageNumber');
      final List decoded = jsonDecode(pagesRes) as List;
      pagesList = decoded.map((d) {
        final Map<String, dynamic> data = Map<String, dynamic>.from(d['data'] as Map);
        data['id'] = d['id'];
        return data;
      }).toList();
    }

    // 2. Extract image IDs from pages AND query top-level images for inline/folio assets
    final Set<String> pageImageIds = pagesList
        .map((p) => p['imageId'] as String?)
        .where((id) => id != null && id.isNotEmpty)
        .cast<String>()
        .toSet();

    final Map<String, Map<String, dynamic>> allImagesMap = {};

    // Fetch inline and folio-associated assets from the images collection
    try {
      final List<Future<String>> folioQueries = [
        fsQuery('images', 'folioContext', '==', jsonEncode(fanzineId), ''),
        fsQuery('images', 'usedInFanzines', 'array-contains', jsonEncode(fanzineId), ''),
      ];

      final currentUid = getCurrentUserId();
      if (currentUid != null && currentUid.isNotEmpty) {
        folioQueries.add(fsQuery('images', 'uploaderId', '==', jsonEncode(currentUid), ''));
      }

      final queryResults = await Future.wait(folioQueries);
      for (final resStr in queryResults) {
        try {
          final List decoded = jsonDecode(resStr) as List;
          for (final item in decoded) {
            final data = Map<String, dynamic>.from(item['data'] as Map);
            final String id = item['id'] as String? ?? '';
            if (id.isEmpty) continue;
            data['id'] = id;
            final List usedIn = data['usedInFanzines'] ?? [];
            final String? contextId = data['folioContext'];
            if (contextId == fanzineId || usedIn.contains(fanzineId)) {
              allImagesMap[id] = data;
            }
          }
        } catch (_) {}
      }
    } catch (e) {
      print('[resolveAndReplaceShortcodes] Error querying folio images: $e');
    }

    // Fetch details of any remaining page images not captured above
    final List<Future<void>> missingFetches = [];
    for (final imageId in pageImageIds) {
      if (!allImagesMap.containsKey(imageId)) {
        if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
          missingFetches.add(
            fsGetDoc('images/$imageId').then((imgRes) {
              final imgDoc = jsonDecode(imgRes);
              if (imgDoc['exists'] == true) {
                final data = Map<String, dynamic>.from(imgDoc['data'] as Map);
                data['id'] = imgDoc['id'];
                allImagesMap[imageId] = data;
              } else {
                final matchedPage = pagesList.firstWhere(
                      (p) => p['imageId'] == imageId,
                  orElse: () => {},
                );
                allImagesMap[imageId] = {
                  'id': imageId,
                  'fileUrl': matchedPage['imageUrl'] ?? '',
                  if (matchedPage['width'] != null) 'width': matchedPage['width'],
                  if (matchedPage['height'] != null) 'height': matchedPage['height'],
                  'timestamp': DateTime.now().millisecondsSinceEpoch,
                };
              }
            }),
          );
        } else {
          missingFetches.add(
            fsGetDoc('images/$imageId').then((imgRes) {
              final imgDoc = jsonDecode(imgRes);
              if (imgDoc['exists'] == true) {
                final data = Map<String, dynamic>.from(imgDoc['data'] as Map);
                data['id'] = imgDoc['id'];
                allImagesMap[imageId] = data;
              }
            }),
          );
        }
      }
    }
    if (missingFetches.isNotEmpty) {
      await Future.wait(missingFetches);
    }

    // Sort images in ascending order of upload timestamp to match the exact same shortname indexing logic
    final List<Map<String, dynamic>> images = allImagesMap.values.toList();
    images.sort((a, b) {
      final aT = a['timestamp'] ?? a['createdAt'] ?? '';
      final bT = b['timestamp'] ?? b['createdAt'] ?? '';
      final cmp = aT.toString().compareTo(bT.toString());
      if (cmp != 0) return cmp;
      return (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString());
    });

    // 3. Replace each local imgXX shortname with the correct IMAGE tag format + natural dimensions
    String processedText = text;
    for (int i = 0; i < images.length; i++) {
      final img = images[i];
      final String? fileUrl = img['fileUrl'] ?? img['gridUrl'] ?? img['imageUrl'];
      if (fileUrl != null && fileUrl.isNotEmpty) {
        final String shortName = "img${(i + 1).toString().padLeft(2, '0')}";
        final String dimSuffix = _buildDimensionSuffix(img);

        // Robust case-insensitive replace supporting both [[img01]] and {{img01}} with optional spaces
        final regexShort = RegExp(
          r'(?:\{\{|\[\[)\s*' + RegExp.escape(shortName) + r'\s*(?:\}\}|\]\])',
          caseSensitive: false,
        );
        processedText = processedText.replaceAll(regexShort, "{{IMAGE: $fileUrl$dimSuffix}}");
      }
    }

    // --- 4. DYNAMIC FANZINE SHORTCODE RESOLUTION ---
    // Extract candidates of potentially custom Base36 shortcodes in double brackets or braces
    final regexBraces = RegExp(r'\{\{([a-zA-Z0-9]{5,12})\}\}');
    final regexBrackets = RegExp(r'\[\[([a-zA-Z0-9]{5,12})\]\]');

    final Set<String> candidates = {};
    for (final match in regexBraces.allMatches(processedText)) {
      final code = match.group(1);
      if (code != null && !code.toLowerCase().startsWith('img')) {
        candidates.add(code);
      }
    }
    for (final match in regexBrackets.allMatches(processedText)) {
      final code = match.group(1);
      if (code != null && !code.toLowerCase().startsWith('img')) {
        candidates.add(code);
      }
    }

    if (candidates.isNotEmpty) {
      final Map<String, String> resolvedCoverTags = {};
      final List<Future<void>> fzFetches = [];

      for (final code in candidates) {
        final codeUpper = code.toUpperCase();

        fzFetches.add(
          fsGetDoc('shortcodes/$codeUpper').then((scRes) async {
            final scDoc = jsonDecode(scRes);
            if (scDoc['exists'] == true) {
              final scData = scDoc['data'] as Map<String, dynamic>? ?? {};
              if (scData['type'] == 'fanzine') {
                final targetFanzineId = scData['contentId'] as String?;
                if (targetFanzineId != null && targetFanzineId.isNotEmpty) {
                  // Attempt to load the fanzine's cover image and natural dimensions
                  if (UnsavedFanzineRegistry.fanzines.containsKey(targetFanzineId)) {
                    final pgs = UnsavedFanzineRegistry.pages[targetFanzineId] ?? [];
                    if (pgs.isNotEmpty) {
                      final sortedPgs = List<FanzinePage>.from(pgs)
                        ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));
                      final firstPage = sortedPgs.firstWhere(
                            (p) => (p.gridUrl != null && p.gridUrl!.isNotEmpty) || (p.imageUrl != null && p.imageUrl!.isNotEmpty),
                        orElse: () => sortedPgs.first,
                      );
                      final coverUrl = firstPage.gridUrl ?? firstPage.imageUrl;
                      if (coverUrl != null && coverUrl.isNotEmpty) {
                        final dimSuffix = _buildDimensionSuffix({
                          'width': firstPage.width,
                          'height': firstPage.height,
                        });
                        resolvedCoverTags[code] = '{{IMAGE: $coverUrl$dimSuffix}}';
                      }
                    }
                  } else {
                    final fzRes = await fsGetDoc('fanzines/$targetFanzineId');
                    final fzDoc = jsonDecode(fzRes);
                    if (fzDoc['exists'] == true) {
                      final fzData = fzDoc['data'] as Map<String, dynamic>? ?? {};
                      final gridCoverImage = fzData['gridCoverImage'] as String?;
                      final pagesRes = await fsQuery('fanzines/$targetFanzineId/pages', '', '', '', 'pageNumber');
                      final List targetPagesList = jsonDecode(pagesRes) as List;
                      Map<String, dynamic>? firstPageData;
                      if (targetPagesList.isNotEmpty) {
                        firstPageData = targetPagesList.first['data'] as Map<String, dynamic>?;
                      }
                      final url = (gridCoverImage != null && gridCoverImage.isNotEmpty)
                          ? gridCoverImage
                          : (firstPageData?['gridUrl'] ?? firstPageData?['thumbnailUrl'] ?? firstPageData?['imageUrl'])?.toString();
                      if (url != null && url.isNotEmpty) {
                        final dimSuffix = _buildDimensionSuffix(firstPageData);
                        resolvedCoverTags[code] = '{{IMAGE: $url$dimSuffix}}';
                      }
                    }
                  }
                }
              }
            } else {
              // Direct fallback query for older fanzines unindexed in shortcodes lookup collection
              final fzQueryRes = await fsQuery('fanzines', 'shortCode', '==', jsonEncode(code), '');
              final fzDocs = jsonDecode(fzQueryRes) as List;
              if (fzDocs.isNotEmpty) {
                final firstFz = fzDocs.first;
                final fzId = firstFz['id'] as String;
                final fzData = firstFz['data'] as Map<String, dynamic>? ?? {};
                final gridCoverImage = fzData['gridCoverImage'] as String?;
                final pagesRes = await fsQuery('fanzines/$fzId/pages', '', '', '', 'pageNumber');
                final List targetPagesList = jsonDecode(pagesRes) as List;
                Map<String, dynamic>? firstPageData;
                if (targetPagesList.isNotEmpty) {
                  firstPageData = targetPagesList.first['data'] as Map<String, dynamic>?;
                }
                final url = (gridCoverImage != null && gridCoverImage.isNotEmpty)
                    ? gridCoverImage
                    : (firstPageData?['gridUrl'] ?? firstPageData?['thumbnailUrl'] ?? firstPageData?['imageUrl'])?.toString();
                if (url != null && url.isNotEmpty) {
                  final dimSuffix = _buildDimensionSuffix(firstPageData);
                  resolvedCoverTags[code] = '{{IMAGE: $url$dimSuffix}}';
                }
              }
            }
          }),
        );
      }

      await Future.wait(fzFetches);

      // Perform clean inline replacements for all successfully resolved fanzine cover images
      resolvedCoverTags.forEach((code, imageTag) {
        processedText = processedText
            .replaceAll("[[$code]]", imageTag)
            .replaceAll("{{$code}}", imageTag);
      });
    }

    return processedText;
  } catch (e) {
    print('[resolveAndReplaceShortcodes Error] $e');
    return text;
  }
}