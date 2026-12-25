import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/src/blocs/auth/auth_bloc.dart';
import '../components/fanzine_sticker.dart';
import '../components/legal_footer_links.dart';
import '../utils/server_firestore_client.dart';
import '../utils/server_response.dart';
import '../utils/web_firebase_interop.dart';

/// Landing page for bqopd web application.
/// Preloads Book-of-the-Week metadata on SSR so `/` unfurls cleanly for search
/// crawlers and social link previews, while redirecting browser visitors cleanly.
class HomePage extends StatefulComponent {
  final AuthState? authState;
  final AuthBloc authBloc;

  const HomePage({required this.authState, required this.authBloc, super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage>
    with PreloadStateMixin, SyncStateMixin<HomePage, String> {
  static const String _defaultOgImage = 'https://bqopd.com/assets/og-default.png';

  bool _loading = true;
  String _preloadedJson = '{}';
  String? _featuredShortCode;
  String? _featuredTitle;
  String? _featuredImageUrl;

  @override
  Future<void> preloadState() async {
    if (kIsWeb) return;
    try {
      final settings =
          await ServerFirestoreClient.getDocument('app_settings/main_settings');
      final String featuredCode =
          (settings?['login_zine_shortcode'] ?? '').toString().trim();
      final Map<String, dynamic> stateMap = {};
      if (featuredCode.isNotEmpty) {
        stateMap['featuredShortCode'] = featuredCode;
        final payload =
            await ServerFirestoreClient.resolveFullPayload(featuredCode);
        final fzData = payload['fanzineData'];
        if (fzData is Map) {
          final bool isLive =
              fzData['isLive'] == true || fzData['status'] == 'live';
          if (isLive) {
            final String title = (fzData['title'] ?? '').toString().trim();
            final String cover =
                (fzData['gridCoverImage'] ?? fzData['coverImage'] ?? '')
                    .toString()
                    .trim();
            if (title.isNotEmpty) stateMap['featuredTitle'] = title;
            if (cover.startsWith('http')) stateMap['featuredImageUrl'] = cover;
          }
        }
      }
      _preloadedJson = jsonEncode(stateMap);
      _applyPreloaded(stateMap);
    } catch (_) {}
  }

  @override
  String getState() => _preloadedJson;

  @override
  void updateState(String value) {
    _preloadedJson = value;
  }

  void _applyPreloaded(Map<String, dynamic> data) {
    final sc = (data['featuredShortCode'] ?? '').toString().trim();
    final title = (data['featuredTitle'] ?? '').toString().trim();
    final img = (data['featuredImageUrl'] ?? '').toString().trim();
    _featuredShortCode = sc.isNotEmpty ? sc : null;
    _featuredTitle = title.isNotEmpty ? title : null;
    _featuredImageUrl = img.startsWith('http') ? img : null;
  }

  @override
  void initState() {
    super.initState();
    try {
      final decoded = jsonDecode(_preloadedJson);
      if (decoded is Map) {
        _applyPreloaded(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    if (kIsWeb) {
      _checkDefaultRoute();
    }
  }

  Future<void> _checkDefaultRoute() async {
    try {
      final uid = getCurrentUserId();

      // 1. DYNAMIC REDIRECTION FOR AUTHENTICATED USERS
      if (uid != null) {
        final userRes = await fsGetDoc('Users/$uid');
        final userDoc = jsonDecode(userRes);
        if (userDoc['exists'] == true &&
            userDoc['data']['core_book_shortcode'] != null) {
          final coreBook = userDoc['data']['core_book_shortcode'].toString();
          if (coreBook.isNotEmpty) {
            if (mounted) {
              Router.of(context).replace('/$coreBook');
              return;
            }
          }
        }
      }

      // 2. FALLBACK FOR GUESTS: Global "Book of the Week"
      if (_featuredShortCode != null && _featuredShortCode!.isNotEmpty) {
        if (mounted) {
          Router.of(context).replace('/$_featuredShortCode');
          return;
        }
      }
      final res = await fsGetDoc('app_settings/main_settings');
      final doc = jsonDecode(res);
      if (doc['exists'] == true) {
        final data = doc['data'];
        final loginZine = data['login_zine_shortcode'];
        if (loginZine != null && loginZine.toString().isNotEmpty) {
          if (mounted) {
            Router.of(context).replace('/$loginZine');
            return;
          }
        }
      }
    } catch (e) {
      print('Error executing default route redirection: $e');
    }

    if (mounted) {
      setState(() => _loading = false);
    }
  }

  Component _buildDocumentHead() {
    const String title = 'bqopd — Independent Zines, Folios & Archival Print';
    const String baseDescription =
        'Those who cannot remember the past are condemned to repeat it: read, curate, and share 5x8 zines and archival folios on bqopd.';
    final String description = (_featuredTitle != null && _featuredTitle!.isNotEmpty)
        ? 'Featured issue: $_featuredTitle — $baseDescription'
        : baseDescription;
    final String imageUrl = _featuredImageUrl ?? _defaultOgImage;
    const String canonicalUrl = 'https://bqopd.com/';

    return Document.head(
      title: title,
      meta: {
        'description': description,
        'og:site_name': 'bqopd',
        'og:type': 'website',
        'og:title': title,
        'og:description': description,
        'og:image': imageUrl,
        'og:url': canonicalUrl,
        'twitter:card': 'summary_large_image',
        'twitter:title': title,
        'twitter:description': description,
        'twitter:image': imageUrl,
      },
      children: [
        link(rel: 'canonical', href: canonicalUrl),
      ],
    );
  }

  @override
  Component build(BuildContext context) {
    if (!kIsWeb) {
      setServerHeader(
        context,
        'Cache-Control',
        'public, max-age=0, s-maxage=60, stale-while-revalidate=300',
      );
    }
    final headComponent = _buildDocumentHead();

    if (_loading) {
      final String targetHref =
          (_featuredShortCode != null && _featuredShortCode!.isNotEmpty)
              ? '/$_featuredShortCode'
              : '/login';
      final String ctaLabel =
          (_featuredTitle != null && _featuredTitle!.isNotEmpty)
              ? 'Read $_featuredTitle'
              : 'Open Featured Issue';

      return div(
        classes: 'flex-col items-center justify-center w-full px-4',
        attributes: const {
          'style': 'min-height: 100vh; background-color: #e5e5e5; box-sizing: border-box;'
        },
        [
          headComponent,
          div(
            classes: 'manila-envelope-flexible rounded-lg p-6 shadow-md',
            attributes: const {
              'style': 'max-width: 440px; width: 100%; border-radius: 12px; background-color: #F1B255; padding: 20px; box-sizing: border-box;'
            },
            [
              div(
                classes: 'white-sticker-flexible bg-white rounded-lg p-6',
                attributes: const {
                  'style': 'background: white; border-radius: 8px; padding: 28px 24px; text-align: center; display: flex; flex-direction: column; align-items: center; gap: 12px;'
                },
                [
                  img(
                    src: '/assets/logo200.gif',
                    alt: 'bqopd',
                    attributes: const {'style': 'width: 72px; height: 72px; object-fit: contain;'},
                  ),
                  h1(
                    [Component.text('bqopd')],
                    attributes: const {
                      'style': "margin: 0; font-family: 'Anton', sans-serif; font-size: 36px; letter-spacing: 0.02em; color: #111;"
                    },
                  ),
                  p(
                    [Component.text('Independent Zines, Folios & Archival Print')],
                    attributes: const {'style': 'margin: 0; font-size: 13px; color: #4b5563;'},
                  ),
                  if (_featuredShortCode != null && _featuredShortCode!.isNotEmpty)
                    a(
                      [Component.text(ctaLabel)],
                      href: targetHref,
                      attributes: const {
                        'style': 'margin-top: 4px; display: inline-flex; align-items: center; justify-content: center; padding: 9px 20px; border-radius: 999px; background: #111; color: white; font-size: 12px; font-weight: bold; text-decoration: none;'
                      },
                    )
                  else
                    p(
                      [Component.text('Loading current issue...')],
                      attributes: const {'style': 'margin: 0; font-size: 12px; color: #6b7280;'},
                    ),
                ],
              ),
            ],
          ),
          const LegalFooterLinks(marginTop: '16px'),
        ],
      );
    }

    return div(
      classes: 'flex-col items-center justify-center w-full',
      attributes: const {'style': 'min-height: 100vh;'},
      [
        headComponent,
        FanzineSticker(
          authState: component.authState,
          authBloc: component.authBloc,
        ),
        if (component.authState?.status == AuthStatus.authenticated)
          div(classes: 'mt-4', [
            button(
              classes: 'btn-logout',
              events: {'click': (e) => component.authBloc.add(LogoutRequested())},
              [Component.text('Logout')],
            ),
          ]),
        const LegalFooterLinks(marginTop: '16px'),
      ],
    );
  }
}
