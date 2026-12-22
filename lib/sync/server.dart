import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'web.dart';

/// Reads the link that `antigravity.py link` prints: `https://address#token`.
Uri? parseServerLink(String text) {
  final uri = Uri.tryParse(text.trim());
  return uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          !RegExp(r'^[A-Za-z0-9_-]{32,150}$').hasMatch(uri.fragment)
      ? null
      : uri;
}

/// Quota saved on the user's own server, shaped for [parseWebUsage].
Future<String> readServer(Uri link) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  Future<String> read() async {
    final path = link.path.replaceFirst(RegExp(r'/+$'), '');
    final request = await client.getUrl(
      Uri(
        scheme: link.scheme,
        host: link.host,
        port: link.port,
        path: '$path/quota',
      ),
    );
    // A redirect could carry the token to another host.
    request.followRedirects = false;
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer ${link.fragment}',
    );
    final response = await request.close();
    switch (response.statusCode) {
      case HttpStatus.ok:
        break;
      case HttpStatus.noContent:
        throw const WebUsageFailure(
          'Connected, but nothing is saved yet. Use agy on the server once, then try again.',
        );
      case HttpStatus.unauthorized:
        throw const WebUsageFailure(
          'The server refused this link. Paste a new one.',
          signedOut: true,
        );
      default:
        throw WebUsageFailure(
          'The server answered with an error (${response.statusCode}).',
        );
    }
    final data = <int>[];
    await for (final chunk in response) {
      data.addAll(chunk);
      if (data.length > 64 * 1024) {
        throw const WebUsageFailure('The server sent an unexpected answer.');
      }
    }
    return jsonEncode({
      'account': link.authority,
      'label': link.host,
      'usage': jsonDecode(utf8.decode(data)),
    });
  }

  try {
    return await read().timeout(const Duration(seconds: 20));
  } on FormatException {
    throw const WebUsageFailure('The server sent an unexpected answer.');
  } on HandshakeException {
    throw const WebUsageFailure('The server has no valid HTTPS certificate.');
  } on IOException {
    throw const WebUsageFailure('The server could not be reached.');
  } on TimeoutException {
    throw const WebUsageFailure('The server did not respond in time.');
  } finally {
    client.close(force: true);
  }
}
