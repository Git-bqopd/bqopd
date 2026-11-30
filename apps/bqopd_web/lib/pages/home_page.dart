import 'dart:convert';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr/dom.dart';
import 'package:jaspr_router/jaspr_router.dart';
import 'package:bqopd_core/src/blocs/auth/auth_bloc.dart';
import '../components/fanzine_sticker.dart';
import '../utils/web_firebase_interop.dart';

/// Landing page for bqopd web application.
/// Manages initial authentication redirection and default routing for guests.
class HomePage extends StatefulComponent {
  final AuthState? authState;
  final AuthBloc authBloc;

  const HomePage({required this.authState, required this.authBloc, super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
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
        if (userDoc['exists'] == true && userDoc['data']['core_book_shortcode'] != null) {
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

  @override
  Component build(BuildContext context) {
    if (_loading) {
      return div(
        classes: 'flex-col items-center justify-center w-full',
        attributes: const {'style': 'min-height: 100vh;'},
        [
          p([Component.text('Redirecting...')])
        ],
      );
    }

    return div(
      classes: 'flex-col items-center justify-center w-full',
      attributes: const {'style': 'min-height: 100vh;'},
      [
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
      ],
    );
  }
}