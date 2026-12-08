import 'package:jaspr/server.dart';

/// Sets the HTTP response status code during Jaspr server-side rendering.
void setServerStatusCode(BuildContext context, int statusCode) {
  try {
    context.setStatusCode(statusCode);
  } catch (_) {}
}

/// Sets an HTTP response header during Jaspr server-side rendering.
void setServerHeader(BuildContext context, String name, String value) {
  try {
    context.setHeader(name, value);
  } catch (_) {}
}

/// Sends a raw non-HTML HTTP response (e.g. XML sitemap) during Jaspr SSR.
void sendServerRawResponse(
  BuildContext context, {
  int statusCode = 200,
  required String contentType,
  required String body,
  String? cacheControl,
}) {
  try {
    context.setHeader('Content-Type', contentType);
    if (cacheControl != null) {
      context.setHeader('Cache-Control', cacheControl);
    }
    context.setStatusCode(statusCode, responseBody: body);
  } catch (_) {}
}
