import 'dart:async';
import 'dart:convert';
import 'package:bqopd_core/bqopd_core.dart';
import '../utils/web_firebase_interop.dart';
import '../utils/firebase_mocks.dart';
import '../utils/unsaved_fanzine_registry.dart';
import '../utils/publisher_compiler.dart';

/// Concrete web implementation of IFanzineRepository using Firebase JS SDK Interop.
/// Integrates seamlessly with the in-memory UnsavedFanzineRegistry for draft folios.
class WebFanzineRepository implements IFanzineRepository {
  @override
  Stream<Fanzine> watchFanzineModel(String fanzineId) {
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      return UnsavedFanzineRegistry.watchFanzine(fanzineId);
    }
    final controller = StreamController<Fanzine>();
    final unsub = fsListenDoc('fanzines/$fanzineId', (String jsonStr) {
      try {
        final decoded = jsonDecode(jsonStr);
        if (decoded['exists'] == true && !controller.isClosed) {
          controller.add(
              Fanzine.fromMap(decoded['id'], restoreTimestamps(decoded['data'])));
        }
      } catch (e) {
        if (!controller.isClosed) {
          controller.addError(e);
        }
      }
    });
    controller.onCancel = () {
      unsub.callAsFunction();
    };
    return controller.stream;
  }

  @override
  Stream<List<FanzinePage>> watchPageModels(String fanzineId) {
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      return UnsavedFanzineRegistry.watchPages(fanzineId);
    }
    final controller = StreamController<List<FanzinePage>>();
    final unsub = fsListenQuery(
        'fanzines/$fanzineId/pages', '', '', '', 'pageNumber', false,
            (String jsonStr) {
          try {
            final List decoded = jsonDecode(jsonStr);
            final pages = decoded.map((d) {
              return FanzinePage.fromMap(d['id'], restoreTimestamps(d['data']));
            }).toList();
            if (!controller.isClosed) {
              controller.add(pages);
            }
          } catch (e) {
            if (!controller.isClosed) {
              controller.addError(e);
            }
          }
        });
    controller.onCancel = () {
      unsub.callAsFunction();
    };
    return controller.stream;
  }

  /// Synchronizes `images/{imageId}.status` across all pages and inline assets
  /// belonging to [fanzineId] whenever `isLive` changes (`true` -> `'published'`,
  /// `false` -> `'draft'`).
  Future<void> _syncFanzineImageStatuses({
    required String fanzineId,
    required bool isLive,
    List<FanzinePage>? knownPages,
  }) async {
    final String targetStatus = isLive ? 'published' : 'draft';
    final Set<String> imageIds = {};

    if (knownPages != null) {
      for (final p in knownPages) {
        if (p.imageId != null && p.imageId!.isNotEmpty) {
          imageIds.add(p.imageId!);
        }
      }
    } else {
      try {
        final pagesRes = await fsQuery(
          'fanzines/$fanzineId/pages',
          '',
          '',
          '',
          '',
        );
        final List decodedPages = jsonDecode(pagesRes) as List;
        for (final item in decodedPages) {
          final pData = item['data'] as Map<String, dynamic>? ?? {};
          final imgId = pData['imageId']?.toString() ?? '';
          if (imgId.isNotEmpty) {
            imageIds.add(imgId);
          }
        }
      } catch (e) {
        print('[WebFanzineRepository] Error querying pages for status sync: $e');
      }
    }

    // Also include inline assets whose folioContext matches this fanzine
    try {
      final contextRes = await fsQuery(
        'images',
        'folioContext',
        '==',
        jsonEncode(fanzineId),
        '',
      );
      final List decodedImgs = jsonDecode(contextRes) as List;
      for (final item in decodedImgs) {
        final id = item['id']?.toString() ?? '';
        if (id.isNotEmpty) {
          imageIds.add(id);
        }
      }
    } catch (_) {}

    if (imageIds.isEmpty) return;

    final statusPayload = jsonEncode({'status': targetStatus});
    await Future.wait(
      imageIds.map(
            (id) => fsUpdateDoc('images/$id', statusPayload).catchError((_) {}),
      ),
    );
  }

  /// Stamps permanent origin identity (`originFolioId`, `originShortCode`,
  /// `originFolioTitle`) onto `images/{imageId}` documents belonging to [fanzineId].
  Future<void> _stampOriginMetadata({
    required String fanzineId,
    required String? shortCode,
    required String title,
    List<FanzinePage>? knownPages,
    List<String>? imageIds,
  }) async {
    final Set<String> targetImageIds = {};

    if (imageIds != null) {
      for (final id in imageIds) {
        if (id.isNotEmpty) {
          targetImageIds.add(id);
        }
      }
    } else {
      if (knownPages != null) {
        for (final p in knownPages) {
          if (p.imageId != null && p.imageId!.isNotEmpty) {
            targetImageIds.add(p.imageId!);
          }
        }
      } else {
        try {
          final pagesRes = await fsQuery(
            'fanzines/$fanzineId/pages',
            '',
            '',
            '',
            '',
          );
          final List decodedPages = jsonDecode(pagesRes) as List;
          for (final item in decodedPages) {
            final pData = item['data'] as Map<String, dynamic>? ?? {};
            final imgId = pData['imageId']?.toString() ?? '';
            if (imgId.isNotEmpty) {
              targetImageIds.add(imgId);
            }
          }
        } catch (e) {
          print('[WebFanzineRepository] Error querying pages for origin stamp: $e');
        }
      }

      // Also include inline assets whose folioContext matches this fanzine
      try {
        final contextRes = await fsQuery(
          'images',
          'folioContext',
          '==',
          jsonEncode(fanzineId),
          '',
        );
        final List decodedImgs = jsonDecode(contextRes) as List;
        for (final item in decodedImgs) {
          final id = item['id']?.toString() ?? '';
          if (id.isNotEmpty) {
            targetImageIds.add(id);
          }
        }
      } catch (_) {}
    }

    if (targetImageIds.isEmpty) return;

    final Map<String, dynamic> originPayload = {
      'originFolioId': fanzineId,
      'originFolioTitle': title,
    };
    if (shortCode != null && shortCode.isNotEmpty) {
      originPayload['originShortCode'] = shortCode;
    }

    final payloadStr = jsonEncode(originPayload);
    await Future.wait(
      targetImageIds.map((id) async {
        try {
          final docRes = await fsGetDoc('images/$id');
          final decoded = jsonDecode(docRes);
          if (decoded['exists'] != true) return;
          final data = decoded['data'] as Map<String, dynamic>? ?? {};
          final existingOriginFolioId =
              (data['originFolioId'] ?? '').toString().trim();
          final existingOriginShortCode =
              (data['originShortCode'] ?? '').toString().trim();
          final existingFolioContext =
              (data['folioContext'] ?? '').toString().trim();

          // Never overwrite origin metadata if this image originated in another folio
          if (existingOriginFolioId.isNotEmpty &&
              existingOriginFolioId != fanzineId) {
            return;
          }
          // Preserve standalone single-image originShortCode when imported into another folio
          if (existingOriginFolioId.isEmpty &&
              existingOriginShortCode.isNotEmpty &&
              existingFolioContext != fanzineId) {
            return;
          }

          await fsUpdateDoc('images/$id', payloadStr);
        } catch (_) {}
      }),
    );
  }

  @override
  Future<void> updateFanzine(String fanzineId, Map<String, dynamic> data) async {
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId];
      if (fz != null) {
        final updatedFz = Fanzine(
          id: fz.id,
          title: data['title'] ?? fz.title,
          volume: data['volume'] ?? fz.volume,
          issue: data['issue'] ?? fz.issue,
          wholeNumber: data['wholeNumber'] ?? fz.wholeNumber,
          type: fz.type,
          isLive: data['isLive'] ?? fz.isLive,
          processingStatus: data['processingStatus'] ?? fz.processingStatus,
          ownerId: fz.ownerId,
          editors: fz.editors,
          curators: data['curators'] != null
              ? List<String>.from(data['curators'])
              : fz.curators,
          collections: data['collections'] != null
              ? List<String>.from(data['collections'])
              : fz.collections,
          twoPage: data['twoPage'] ?? fz.twoPage,
          hasCover: data['hasCover'] ?? fz.hasCover,
          shortCode: fz.shortCode,
          sourceFile: fz.sourceFile,
          draftEntities: fz.draftEntities,
          masterCreators: fz.masterCreators,
          masterIndicia: fz.masterIndicia,
          indiciaPageId: fz.indiciaPageId,
          startMonth: fz.startMonth,
          startYear: fz.startYear,
          isSoftPublished: fz.isSoftPublished,
          series: data['series'] ?? fz.series,
          publishedDate: data['publishedDate'] ?? fz.publishedDate,
          publishedDateMode: data['publishedDateMode'] ?? fz.publishedDateMode,
          publishedDateGuess: data['publishedDateGuess'] ?? fz.publishedDateGuess,
        );

        final pages = UnsavedFanzineRegistry.pages[fanzineId] ?? [];

        // Resolve cover thumbnail from Page 1 (e.g. map_cover)
        FanzinePage? coverPg;
        for (var p in pages) {
          if (p.pageNumber == 1) {
            coverPg = p;
            break;
          }
        }
        coverPg ??= pages.isNotEmpty ? pages.first : null;
        final String? coverGridUrl = data['gridCoverImage'] ?? coverPg?.gridUrl ?? coverPg?.imageUrl;
        final String? coverFullUrl = data['coverImage'] ?? coverPg?.imageUrl ?? coverPg?.gridUrl;

        final fzDataToSave = {
          'title': updatedFz.title,
          'volume': updatedFz.volume,
          'issue': updatedFz.issue,
          'wholeNumber': updatedFz.wholeNumber,
          'type': updatedFz.type.name,
          'isLive': updatedFz.isLive,
          'processingStatus': updatedFz.processingStatus,
          'ownerId': updatedFz.ownerId,
          'editorId': updatedFz.ownerId,
          'editors': updatedFz.editors,
          'curators': updatedFz.curators,
          'collections': updatedFz.collections,
          'twoPage': updatedFz.twoPage,
          'hasCover': updatedFz.hasCover,
          'shortCode': updatedFz.shortCode,
          'shortCodeKey': updatedFz.shortCode?.toUpperCase(),
          'creationDate': WebFieldValue.serverTimestamp(),
          'series': updatedFz.series,
          'publishedDate': updatedFz.publishedDate,
          'publishedDateMode': updatedFz.publishedDateMode,
          'publishedDateGuess': updatedFz.publishedDateGuess,
          if (coverGridUrl != null && coverGridUrl.isNotEmpty) 'gridCoverImage': coverGridUrl,
          if (coverFullUrl != null && coverFullUrl.isNotEmpty) 'coverImage': coverFullUrl,
        };

        await fsSetDoc('fanzines/$fanzineId', jsonEncode(fzDataToSave), true);

        if (updatedFz.shortCode != null) {
          final scData = {
            'type': 'fanzine',
            'contentId': fanzineId,
            'displayCode': updatedFz.shortCode,
            'createdAt': WebFieldValue.serverTimestamp(),
          };
          await fsSetDoc('shortcodes/${updatedFz.shortCode!.toUpperCase()}',
              jsonEncode(scData), true);
        }

        for (var p in pages) {
          final pageData = {
            'imageId': p.imageId,
            'imageUrl': p.imageUrl,
            'gridUrl': p.gridUrl,
            'listUrl': p.listUrl,
            'pageNumber': p.pageNumber,
            'status': p.status,
            'spreadPosition': p.spreadPosition,
            'sidePreference': p.sidePreference,
            'templateId': p.templateId,
            'width': p.width,
            'height': p.height,
            'is5x8': p.is5x8,
            if (p.text != null) 'text': p.text,
            if (p.textHtml != null) 'text_html': p.textHtml,
            'createdAt': WebFieldValue.serverTimestamp(),
          };
          await fsSetDoc(
              'fanzines/$fanzineId/pages/${p.id}', jsonEncode(pageData), true);
        }

        await _syncFanzineImageStatuses(
          fanzineId: fanzineId,
          isLive: updatedFz.isLive,
          knownPages: pages,
        );

        await _stampOriginMetadata(
          fanzineId: fanzineId,
          shortCode: updatedFz.shortCode,
          title: updatedFz.title,
          knownPages: pages,
        );

        UnsavedFanzineRegistry.remove(fanzineId);
        UnsavedFanzineRegistry.getOrCreateFanzineController(fanzineId).add(updatedFz);
        UnsavedFanzineRegistry.getOrCreatePagesController(fanzineId).add(pages);
      }
      return;
    }

    await fsUpdateDoc('fanzines/$fanzineId', jsonEncode(data));

    if (data.containsKey('isLive')) {
      await _syncFanzineImageStatuses(
        fanzineId: fanzineId,
        isLive: data['isLive'] == true,
      );
    }

    if (data.containsKey('title') ||
        data.containsKey('shortCode') ||
        data.containsKey('isLive')) {
      try {
        final fzRes = await fsGetDoc('fanzines/$fanzineId');
        final fzDoc = jsonDecode(fzRes);
        if (fzDoc['exists'] == true && fzDoc['data'] is Map) {
          final fzData = fzDoc['data'] as Map<String, dynamic>;
          final String? fzShortCode =
              (data['shortCode'] ?? fzData['shortCode'])?.toString();
          final String fzTitle =
              (data['title'] ?? fzData['title'] ?? '').toString();
          await _stampOriginMetadata(
            fanzineId: fanzineId,
            shortCode: fzShortCode,
            title: fzTitle,
          );
        }
      } catch (e) {
        print('[WebFanzineRepository] Error stamping origin metadata: $e');
      }
    }
  }

  @override
  Future<void> updatePageLayout(String fanzineId, FanzinePage page,
      String? spreadPosition, String sidePreference, List<FanzinePage> allPages) async {
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final pages = UnsavedFanzineRegistry.pages[fanzineId] ?? [];
      final idx = pages.indexWhere((p) => p.id == page.id);
      if (idx != -1) {
        final List<FanzinePage> updatedPages = List<FanzinePage>.from(pages);
        updatedPages[idx] = FanzinePage(
          id: page.id,
          pageNumber: page.pageNumber,
          imageId: page.imageId,
          imageUrl: page.imageUrl,
          gridUrl: page.gridUrl,
          listUrl: page.listUrl,
          storagePath: page.storagePath,
          status: page.status,
          templateId: page.templateId,
          spreadPosition: spreadPosition,
          sidePreference: sidePreference,
          width: page.width,
          height: page.height,
          is5x8: page.is5x8,
          text: page.text,
          textHtml: page.textHtml,
        );
        final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
        UnsavedFanzineRegistry.add(fz, updatedPages);
      }
      return;
    }
    await fsUpdateDoc('fanzines/$fanzineId/pages/${page.id}', jsonEncode({
      'spreadPosition': spreadPosition,
      'sidePreference': sidePreference,
    }));
  }

  /// Normalizes user-pasted shortcodes or full `bqopd.com/<code >` URLs
  /// down to the bare shortcode segment.
  static String normalizeShortcodeInput(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return '';

    final queryIdx = value.indexOf('?');
    if (queryIdx != -1) value = value.substring(0, queryIdx);
    final hashIdx = value.indexOf('#');
    if (hashIdx != -1) value = value.substring(0, hashIdx);
    value = value.trim();
    if (value.isEmpty) return '';

    if (value.contains('://')) {
      final uri = Uri.tryParse(value);
      if (uri != null) {
        final segments =
            uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
        if (segments.isNotEmpty) {
          return segments.first.trim();
        }
        return '';
      }
    }

    if (value.contains('/')) {
      final segments =
          value.split('/').where((s) => s.trim().isNotEmpty).toList();
      if (segments.isEmpty) return '';
      if (segments.first.contains('.') && segments.length > 1) {
        return segments[1].trim();
      }
      return segments.first.trim();
    }

    return value;
  }

  @override
  Future<void> addPageByShortcode(String fanzineId, String shortcode) async {
    final cleanCode = normalizeShortcodeInput(shortcode);
    if (cleanCode.isEmpty) {
      throw Exception('Please enter a valid shortcode or URL.');
    }
    final upperCode = cleanCode.toUpperCase();

    // 1. Primary lookup in master `shortcodes/{CODE}` registry
    try {
      final scRes = await fsGetDoc('shortcodes/$upperCode');
      final scDoc = jsonDecode(scRes) as Map<String, dynamic>;
      if (scDoc['exists'] == true && scDoc['data'] is Map) {
        final scData = scDoc['data'] as Map<String, dynamic>;
        final type = (scData['type'] ?? '').toString().toLowerCase();
        final contentId = (scData['contentId'] ?? '').toString();
        if (type == 'image' && contentId.isNotEmpty) {
          await _importSingleImageById(fanzineId, contentId);
          return;
        }
        if (type == 'fanzine' && contentId.isNotEmpty) {
          await _importFanzinePagesById(fanzineId, contentId, cleanCode);
          return;
        }
        if (type.isNotEmpty) {
          throw Exception(
              'Shortcode "$cleanCode" points to a $type, not an image or folio.');
        }
      }
    } catch (e) {
      if (e.toString().contains('points to a')) rethrow;
    }

    // 2. Check local unsaved draft folios by shortcode
    final localFanzine = UnsavedFanzineRegistry.getByCode(cleanCode);
    if (localFanzine != null) {
      await _importFanzinePagesById(fanzineId, localFanzine.id, cleanCode);
      return;
    }

    // 3. Fallback query on `images.shortCode`
    for (final candidate in {cleanCode, upperCode}) {
      final imgQuery = await fsQuery(
          'images', 'shortCode', '==', jsonEncode(candidate), '');
      final List imgDocs = jsonDecode(imgQuery) as List;
      if (imgDocs.isNotEmpty) {
        final doc = imgDocs.first as Map<String, dynamic>;
        final imgId = (doc['id'] ?? '').toString();
        final imgData = doc['data'] as Map<String, dynamic>?;
        if (imgId.isNotEmpty) {
          await _importSingleImageById(fanzineId, imgId, prefetchedData: imgData);
          return;
        }
      }
    }

    // 4. Fallback query on `fanzines.shortCode` and `fanzines.shortCodeKey`
    for (final candidate in {cleanCode, upperCode}) {
      final fzQuery = await fsQuery(
          'fanzines', 'shortCode', '==', jsonEncode(candidate), '');
      final List fzDocs = jsonDecode(fzQuery) as List;
      if (fzDocs.isNotEmpty) {
        final fzDoc = fzDocs.first as Map<String, dynamic>;
        final sourceFanzineId = (fzDoc['id'] ?? '').toString();
        if (sourceFanzineId.isNotEmpty) {
          await _importFanzinePagesById(fanzineId, sourceFanzineId, cleanCode);
          return;
        }
      }
    }

    final fzKeyQuery = await fsQuery(
        'fanzines', 'shortCodeKey', '==', jsonEncode(upperCode), '');
    final List fzKeyDocs = jsonDecode(fzKeyQuery) as List;
    if (fzKeyDocs.isNotEmpty) {
      final fzDoc = fzKeyDocs.first as Map<String, dynamic>;
      final sourceFanzineId = (fzDoc['id'] ?? '').toString();
      if (sourceFanzineId.isNotEmpty) {
        await _importFanzinePagesById(fanzineId, sourceFanzineId, cleanCode);
        return;
      }
    }

    throw Exception('Shortcode "$cleanCode" not found.');
  }

  Map<String, dynamic> _buildPageSpecFromImageData(
    String imageId,
    Map<String, dynamic> imgData,
  ) {
    final fileUrl = (imgData['fileUrl'] ??
            imgData['imageUrl'] ??
            imgData['listUrl'] ??
            imgData['gridUrl'] ??
            '')
        .toString();
    final gridUrl = imgData['gridUrl']?.toString();
    final listUrl = imgData['listUrl']?.toString();
    final width = (imgData['width'] as num?)?.toInt();
    final height = (imgData['height'] as num?)?.toInt();
    final templateId = imgData['templateId']?.toString();
    final text = (imgData['text_linked'] ??
            imgData['text_corrected'] ??
            imgData['text'])
        ?.toString();
    final textHtml = (imgData['text_html'] ?? imgData['textHtml'])?.toString();
    final is5x8 = imgData['is5x8'] as bool? ?? true;

    return {
      'imageId': imageId,
      'imageUrl': fileUrl,
      if (gridUrl != null && gridUrl.isNotEmpty) 'gridUrl': gridUrl,
      if (listUrl != null && listUrl.isNotEmpty) 'listUrl': listUrl,
      if (width != null) 'width': width,
      if (height != null) 'height': height,
      if (templateId != null && templateId.isNotEmpty) 'templateId': templateId,
      if (text != null) 'text': text,
      if (textHtml != null) 'textHtml': textHtml,
      'is5x8': is5x8,
    };
  }

  Future<void> _importSingleImageById(
    String fanzineId,
    String imageId, {
    Map<String, dynamic>? prefetchedData,
  }) async {
    Map<String, dynamic>? imgData = prefetchedData;
    if (imgData == null) {
      final imgRes = await fsGetDoc('images/$imageId');
      final decoded = jsonDecode(imgRes) as Map<String, dynamic>;
      if (decoded['exists'] != true || decoded['data'] is! Map) {
        throw Exception('Image "$imageId" not found.');
      }
      imgData = decoded['data'] as Map<String, dynamic>;
    }

    final spec = _buildPageSpecFromImageData(imageId, imgData);
    await _appendPageSpecsToFanzine(fanzineId, [spec]);

    await fsUpdateDoc(
      'images/$imageId',
      jsonEncode({
        'usedInFanzines': WebFieldValue.arrayUnion([fanzineId]),
      }),
    ).catchError((e) {
      print('[WebFanzineRepository] Error updating usedInFanzines on $imageId: $e');
    });
  }

  Future<void> _importFanzinePagesById(
    String fanzineId,
    String sourceFanzineId,
    String displayCode,
  ) async {
    if (sourceFanzineId == fanzineId) {
      throw Exception('Cannot import a folio into itself.');
    }

    List<FanzinePage> sourcePages;
    if (UnsavedFanzineRegistry.fanzines.containsKey(sourceFanzineId)) {
      sourcePages = List<FanzinePage>.from(
          UnsavedFanzineRegistry.pages[sourceFanzineId] ?? []);
    } else {
      final pagesRes = await fsQuery(
          'fanzines/$sourceFanzineId/pages', '', '', '', 'pageNumber');
      final List decoded = jsonDecode(pagesRes) as List;
      sourcePages = decoded
          .map((d) => FanzinePage.fromMap(
              d['id'].toString(), restoreTimestamps(d['data'])))
          .toList();
    }

    final orderedImagePages = sourcePages
        .where((p) =>
            p.pageNumber > 0 &&
            p.imageId != null &&
            p.imageId!.trim().isNotEmpty)
        .toList()
      ..sort((a, b) => a.pageNumber.compareTo(b.pageNumber));

    if (orderedImagePages.isEmpty) {
      throw Exception('No ordered image pages found in folio "$displayCode".');
    }

    final List<Map<String, dynamic>> specs = [];
    for (final p in orderedImagePages) {
      final imgId = p.imageId!.trim();
      String? imageUrl = p.imageUrl;
      String? gridUrl = p.gridUrl;
      String? listUrl = p.listUrl;
      int? width = p.width;
      int? height = p.height;
      String? templateId = p.templateId;
      String? text = p.text;
      String? textHtml = p.textHtml;
      bool is5x8 = p.is5x8 ?? true;

      if (imageUrl == null ||
          imageUrl.isEmpty ||
          gridUrl == null ||
          listUrl == null) {
        try {
          final imgRes = await fsGetDoc('images/$imgId');
          final decoded = jsonDecode(imgRes) as Map<String, dynamic>;
          if (decoded['exists'] == true && decoded['data'] is Map) {
            final imgData = decoded['data'] as Map<String, dynamic>;
            final enriched = _buildPageSpecFromImageData(imgId, imgData);
            if (imageUrl == null || imageUrl.isEmpty) {
              imageUrl = enriched['imageUrl']?.toString();
            }
            gridUrl ??= enriched['gridUrl']?.toString();
            listUrl ??= enriched['listUrl']?.toString();
            width ??= enriched['width'] as int?;
            height ??= enriched['height'] as int?;
            templateId ??= enriched['templateId']?.toString();
            text ??= enriched['text']?.toString();
            textHtml ??= enriched['textHtml']?.toString();
          }
        } catch (_) {}
      }

      specs.add({
        'imageId': imgId,
        'imageUrl': imageUrl ?? listUrl ?? gridUrl ?? '',
        if (gridUrl != null && gridUrl.isNotEmpty) 'gridUrl': gridUrl,
        if (listUrl != null && listUrl.isNotEmpty) 'listUrl': listUrl,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
        if (templateId != null && templateId.isNotEmpty)
          'templateId': templateId,
        if (text != null) 'text': text,
        if (textHtml != null) 'textHtml': textHtml,
        'is5x8': is5x8,
      });
    }

    await _appendPageSpecsToFanzine(fanzineId, specs);

    final distinctImageIds =
        specs.map((s) => s['imageId'].toString()).where((id) => id.isNotEmpty).toSet();
    await Future.wait(
      distinctImageIds.map(
        (imgId) => fsUpdateDoc(
          'images/$imgId',
          jsonEncode({
            'usedInFanzines': WebFieldValue.arrayUnion([fanzineId]),
          }),
        ).catchError((_) {}),
      ),
    );
  }

  Future<void> _appendPageSpecsToFanzine(
    String fanzineId,
    List<Map<String, dynamic>> specs,
  ) async {
    if (specs.isEmpty) return;
    final baseTs = DateTime.now().millisecondsSinceEpoch;

    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final existingPages =
          List<FanzinePage>.from(UnsavedFanzineRegistry.pages[fanzineId] ?? []);
      int nextNum = 1;
      for (final p in existingPages) {
        if (p.pageNumber >= nextNum) {
          nextNum = p.pageNumber + 1;
        }
      }
      for (int i = 0; i < specs.length; i++) {
        final s = specs[i];
        existingPages.add(FanzinePage(
          id: 'page_${baseTs}_${existingPages.length}_$i',
          pageNumber: nextNum++,
          imageId: s['imageId'] as String?,
          imageUrl: s['imageUrl'] as String?,
          gridUrl: s['gridUrl'] as String?,
          listUrl: s['listUrl'] as String?,
          status: 'ready',
          templateId: s['templateId'] as String?,
          width: s['width'] as int?,
          height: s['height'] as int?,
          is5x8: (s['is5x8'] as bool?) ?? true,
          text: s['text'] as String?,
          textHtml: s['textHtml'] as String?,
        ));
      }
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      UnsavedFanzineRegistry.add(fz, existingPages);
      return;
    }

    final resStr = await fsQuery('fanzines/$fanzineId/pages', '', '', '', '');
    final List existingDocs = jsonDecode(resStr) as List;
    int nextNum = 1;
    for (final doc in existingDocs) {
      final data = doc['data'] as Map<String, dynamic>? ?? {};
      final numVal = (data['pageNumber'] as num?)?.toInt() ?? 0;
      if (numVal >= nextNum) {
        nextNum = numVal + 1;
      }
    }

    for (int i = 0; i < specs.length; i++) {
      final s = specs[i];
      final pageId = 'page_${baseTs}_$i';
      final pagePayload = {
        'imageId': s['imageId'],
        'imageUrl': s['imageUrl'],
        if (s['gridUrl'] != null) 'gridUrl': s['gridUrl'],
        if (s['listUrl'] != null) 'listUrl': s['listUrl'],
        'pageNumber': nextNum++,
        'status': 'ready',
        if (s['templateId'] != null) 'templateId': s['templateId'],
        if (s['width'] != null) 'width': s['width'],
        if (s['height'] != null) 'height': s['height'],
        'is5x8': (s['is5x8'] as bool?) ?? true,
        if (s['text'] != null) 'text': s['text'],
        if (s['textHtml'] != null) 'text_html': s['textHtml'],
        'createdAt': WebFieldValue.serverTimestamp(),
      };
      await fsSetDoc(
        'fanzines/$fanzineId/pages/$pageId',
        jsonEncode(pagePayload),
        true,
      );
    }
  }

  @override
  Future<void> addExistingImageToFolio(String fanzineId, String imageId, String imageUrl,
      {int? width, int? height}) async {
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final pages = UnsavedFanzineRegistry.pages[fanzineId] ?? [];
      final nextNum = pages.length + 1;
      final newPage = FanzinePage(
        id: 'page_${DateTime.now().millisecondsSinceEpoch}_${pages.length}',
        pageNumber: nextNum,
        imageId: imageId,
        imageUrl: imageUrl,
        status: 'ready',
        width: width,
        height: height,
        is5x8: true,
      );
      final List<FanzinePage> updatedPages = List<FanzinePage>.from(pages)..add(newPage);
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      UnsavedFanzineRegistry.add(fz, updatedPages);
      await fsUpdateDoc('images/$imageId', jsonEncode({
        'usedInFanzines': WebFieldValue.arrayUnion([fanzineId]),
        if (fz.isLive) 'status': 'published',
      }));
      return;
    }
    final resStr = await fsQuery('fanzines/$fanzineId/pages', '', '', '', '');
    final int nextNum = jsonDecode(resStr).length + 1;
    await fsSetDoc(
        'fanzines/$fanzineId/pages/page_${DateTime.now().millisecondsSinceEpoch}',
        jsonEncode({
          'imageId': imageId,
          'imageUrl': imageUrl,
          'pageNumber': nextNum,
          'status': 'ready',
          'width': width,
          'height': height,
          'is5x8': true,
          'createdAt': WebFieldValue.serverTimestamp(),
        }),
        true);

    bool isParentLive = false;
    try {
      final fzRes = await fsGetDoc('fanzines/$fanzineId');
      final fzDoc = jsonDecode(fzRes);
      if (fzDoc['exists'] == true && fzDoc['data'] is Map) {
        isParentLive = (fzDoc['data'] as Map)['isLive'] == true;
      }
    } catch (_) {}

    await fsUpdateDoc('images/$imageId', jsonEncode({
      'usedInFanzines': WebFieldValue.arrayUnion([fanzineId]),
      if (isParentLive) 'status': 'published',
    }));
  }

  @override
  Future<void> removePageFromFolio(String fanzineId, FanzinePage page,
      List<FanzinePage> allPages) async {
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final pages = UnsavedFanzineRegistry.pages[fanzineId] ?? [];
      final List<FanzinePage> updatedPages = [];
      int currentNum = 1;
      for (var p in pages) {
        if (p.id != page.id) {
          updatedPages.add(FanzinePage(
            id: p.id,
            pageNumber: currentNum++,
            imageId: p.imageId,
            imageUrl: p.imageUrl,
            gridUrl: p.gridUrl,
            listUrl: p.listUrl,
            storagePath: p.storagePath,
            status: p.status,
            templateId: p.templateId,
            spreadPosition: p.spreadPosition,
            sidePreference: p.sidePreference,
            width: p.width,
            height: p.height,
            is5x8: p.is5x8,
            text: p.text,
            textHtml: p.textHtml,
          ));
        }
      }
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      UnsavedFanzineRegistry.add(fz, updatedPages);
      return;
    }
    await fsDeleteDoc('fanzines/$fanzineId/pages/${page.id}');
    final leftPages = allPages.where((p) => p.id != page.id).toList();
    for (int i = 0; i < leftPages.length; i++) {
      final item = leftPages[i];
      final int expectedNum = i + 1;
      if (item.pageNumber != expectedNum) {
        await fsUpdateDoc('fanzines/$fanzineId/pages/${item.id}',
            jsonEncode({'pageNumber': expectedNum}));
      }
    }
  }

  @override
  Future<void> togglePageOrdering(
      String fanzineId, FanzinePage page, bool shouldOrder) async {
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final pages = UnsavedFanzineRegistry.pages[fanzineId] ?? [];
      final idx = pages.indexWhere((p) => p.id == page.id);
      if (idx != -1) {
        final p = pages[idx];
        final List<FanzinePage> updatedPages = List<FanzinePage>.from(pages);
        updatedPages[idx] = FanzinePage(
          id: p.id,
          pageNumber: shouldOrder ? 1 : 0,
          imageId: p.imageId,
          imageUrl: p.imageUrl,
          gridUrl: p.gridUrl,
          listUrl: p.listUrl,
          storagePath: p.storagePath,
          status: p.status,
          templateId: p.templateId,
          spreadPosition: p.spreadPosition,
          sidePreference: p.sidePreference,
          width: p.width,
          height: p.height,
          is5x8: p.is5x8,
          text: p.text,
          textHtml: p.textHtml,
        );
        final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
        UnsavedFanzineRegistry.add(fz, updatedPages);
      }
      return;
    }
    await fsUpdateDoc('fanzines/$fanzineId/pages/${page.id}',
        jsonEncode({'pageNumber': shouldOrder ? 1 : 0}));
  }

  @override
  Future<void> reorderPageModel(String fanzineId, FanzinePage page, int delta,
      List<FanzinePage> allPages) async {
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final pages = UnsavedFanzineRegistry.pages[fanzineId] ?? [];
      final idx = pages.indexWhere((p) => p.id == page.id);
      if (idx == -1) return;
      final targetIdx = idx + delta;
      if (targetIdx < 0 || targetIdx >= pages.length) return;
      final List<FanzinePage> updatedPages = List<FanzinePage>.from(pages);
      final temp = updatedPages[idx];
      updatedPages[idx] = updatedPages[targetIdx];
      updatedPages[targetIdx] = temp;
      for (int i = 0; i < updatedPages.length; i++) {
        final p = updatedPages[i];
        updatedPages[i] = FanzinePage(
          id: p.id,
          pageNumber: i + 1,
          imageId: p.imageId,
          imageUrl: p.imageUrl,
          gridUrl: p.gridUrl,
          listUrl: p.listUrl,
          storagePath: p.storagePath,
          status: p.status,
          templateId: p.templateId,
          spreadPosition: p.spreadPosition,
          sidePreference: p.sidePreference,
          width: p.width,
          height: p.height,
          is5x8: p.is5x8,
          text: p.text,
          textHtml: p.textHtml,
        );
      }
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      UnsavedFanzineRegistry.add(fz, updatedPages);
      return;
    }
    await fsUpdateDoc('fanzines/$fanzineId/pages/${page.id}',
        jsonEncode({'pageNumber': page.pageNumber + delta}));
  }

  @override
  Future<void> deleteAssetCompletely(
      String fanzineId, String imageId, bool isDirectUpload) async {
    if (isDirectUpload) {
      await fsDeleteDoc('images/$imageId');
    }
  }

  @override
  Future<void> softPublish(String fanzineId) async {
    await fsUpdateDoc(
        'fanzines/$fanzineId', jsonEncode({'isSoftPublished': true}));
  }

  @override
  Future<String> insertPublisherPage(String fanzineId, int afterPageNumber,
      String initialText, List<FanzinePage> allPages,
      [String templateId = 'basic_text']) async {
    final uid = getCurrentUserId() ?? 'system_web';
    final templateDef = PageTemplateRegistry.getTemplate(templateId);
    final int templateWidth = templateDef?.width ?? 2000;
    final int templateHeight = templateDef?.height ?? 3200;
    final double templateAspectRatio = templateDef?.aspectRatio ?? 0.625;

    final imageId = 'temp_pub_page_${DateTime.now().millisecondsSinceEpoch}';
    final pageId = 'page_${DateTime.now().millisecondsSinceEpoch}';
    final shortCode = ShortcodeGenerator.generateStandardCode();

    String fileUrl = '';
    String listUrl = '';
    String gridUrl = '';

    // Primary: Offload layout compilation, WebP rendering, and Storage uploads to PublisherCompiler
    try {
      final compiledUrls = await PublisherCompiler.compileAndPublish(
        fanzineId: fanzineId,
        imageId: imageId,
        text: initialText,
        templateId: templateId,
      );
      fileUrl = compiledUrls['fileUrl']?.toString() ?? '';
      listUrl = compiledUrls['listUrl']?.toString() ?? '';
      gridUrl = compiledUrls['gridUrl']?.toString() ?? '';
    } catch (e) {
      print('[insertPublisherPage WebP Compile Error] $e');
    }

    // Determine initial status and parent folio identity
    bool isParentLive = false;
    String? parentShortCode;
    String parentTitle = '';
    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final parentFz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      isParentLive = parentFz.isLive;
      parentShortCode = parentFz.shortCode;
      parentTitle = parentFz.title;
    } else {
      try {
        final fzRes = await fsGetDoc('fanzines/$fanzineId');
        final fzDoc = jsonDecode(fzRes);
        if (fzDoc['exists'] == true && fzDoc['data'] is Map) {
          final fzData = fzDoc['data'] as Map<String, dynamic>;
          isParentLive = fzData['isLive'] == true;
          parentShortCode = fzData['shortCode']?.toString();
          parentTitle = (fzData['title'] ?? '').toString();
        }
      } catch (_) {}
    }

    final imageMetadata = {
      'uid': uid,
      'uploaderId': uid,
      'type': 'template',
      'templateId': templateId,
      'status': isParentLive ? 'published' : 'draft',
      'text': initialText,
      'text_corrected': initialText,
      'text_linked': initialText,
      'title': 'Generated Page',
      'isGenerated': true,
      'width': templateWidth,
      'height': templateHeight,
      'aspectRatio': templateAspectRatio,
      'is5x8': true,
      'shortCode': shortCode,
      'folioContext': fanzineId,
      'usedInFanzines': [fanzineId],
      if (fileUrl.isNotEmpty) 'fileUrl': fileUrl,
      if (listUrl.isNotEmpty) 'listUrl': listUrl,
      if (gridUrl.isNotEmpty) 'gridUrl': gridUrl,
    };

    if (UnsavedFanzineRegistry.fanzines.containsKey(fanzineId)) {
      final List<FanzinePage> currentPages =
      List.from(UnsavedFanzineRegistry.pages[fanzineId] ?? []);
      for (int i = 0; i < currentPages.length; i++) {
        final p = currentPages[i];
        if (p.pageNumber > afterPageNumber) {
          currentPages[i] = FanzinePage(
            id: p.id,
            pageNumber: p.pageNumber + 1,
            imageId: p.imageId,
            imageUrl: p.imageUrl,
            gridUrl: p.gridUrl,
            listUrl: p.listUrl,
            status: p.status,
            templateId: p.templateId,
            spreadPosition: p.spreadPosition,
            sidePreference: p.sidePreference,
            width: p.width,
            height: p.height,
            is5x8: p.is5x8,
            text: p.text,
            textHtml: p.textHtml,
          );
        }
      }
      final newPage = FanzinePage(
        id: pageId,
        pageNumber: afterPageNumber + 1,
        imageId: imageId,
        imageUrl: fileUrl,
        gridUrl: gridUrl,
        listUrl: listUrl,
        status: 'ready',
        templateId: templateId,
        width: templateWidth,
        height: templateHeight,
        is5x8: true,
      );
      currentPages.insert(afterPageNumber, newPage);
      final fz = UnsavedFanzineRegistry.fanzines[fanzineId]!;
      UnsavedFanzineRegistry.add(fz, currentPages);
      await fsSetDoc('images/$imageId', jsonEncode(imageMetadata), true);
      await _stampOriginMetadata(
        fanzineId: fanzineId,
        shortCode: parentShortCode,
        title: parentTitle,
        imageIds: [imageId],
      );
      return imageId;
    }

    await fsSetDoc('images/$imageId', jsonEncode(imageMetadata), true);
    await _stampOriginMetadata(
      fanzineId: fanzineId,
      shortCode: parentShortCode,
      title: parentTitle,
      imageIds: [imageId],
    );
    final List<Future<void>> updates = [];
    for (final p in allPages) {
      if (p.pageNumber > afterPageNumber) {
        updates.add(fsUpdateDoc('fanzines/$fanzineId/pages/${p.id}',
            jsonEncode({'pageNumber': p.pageNumber + 1})));
      }
    }
    if (updates.isNotEmpty) {
      await Future.wait(updates);
    }
    await fsSetDoc(
        'fanzines/$fanzineId/pages/$pageId',
        jsonEncode({
          'imageId': imageId,
          'imageUrl': fileUrl,
          'gridUrl': gridUrl,
          'listUrl': listUrl,
          'pageNumber': afterPageNumber + 1,
          'status': 'ready',
          'templateId': templateId,
          'width': templateWidth,
          'height': templateHeight,
          'is5x8': true,
          'createdAt': WebFieldValue.serverTimestamp(),
        }),
        true);
    return imageId;
  }
}