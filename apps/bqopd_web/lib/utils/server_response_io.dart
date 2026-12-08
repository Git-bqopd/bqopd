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
