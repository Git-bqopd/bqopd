import 'package:jaspr/server.dart';

/// Sets the HTTP response status code during Jaspr server-side rendering.
void setServerStatusCode(BuildContext context, int statusCode) {
  context.setStatusCode(statusCode);
}
