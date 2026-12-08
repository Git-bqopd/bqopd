import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../utils/server_firestore_client.dart';
import '../utils/server_response.dart';

/// Serves dynamic XML `/sitemap.xml` during Jaspr SSR with a 1-hour edge cache.
class SitemapPage extends StatefulComponent {
  const SitemapPage({super.key});

  @override
  State<SitemapPage> createState() => _SitemapPageState();
}

class _SitemapPageState extends State<SitemapPage>
    with PreloadStateMixin, SyncStateMixin<SitemapPage, String> {
  String _xml =
      '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"></urlset>\n';

  @override
  Future<void> preloadState() async {
    if (kIsWeb) return;
    try {
      _xml = await ServerFirestoreClient.buildSitemapXml();
    } catch (e) {
      print('[SitemapPage] Error building sitemap XML: $e');
    }
  }

  @override
  String getState() => _xml;

  @override
  void updateState(String value) {
    _xml = value;
  }

  @override
  Component build(BuildContext context) {
    if (!kIsWeb) {
      sendServerRawResponse(
        context,
        statusCode: 200,
        contentType: 'application/xml; charset=utf-8',
        cacheControl: 'public, max-age=3600, s-maxage=3600',
        body: _xml,
      );
    }
    return pre([Component.text(_xml)]);
  }
}
