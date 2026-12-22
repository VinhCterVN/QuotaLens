import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'model.dart';

class SyncFailure implements Exception {
  const SyncFailure(this.state, this.message, {this.retryAfter});
  final IntegrationState state;
  final String message;
  final Duration? retryAfter;
}

Uri companionBase(String address) {
  final uri = Uri.tryParse(address.trim());
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.pathSegments.any((segment) => segment == '.' || segment == '..')) {
    throw const FormatException('Enter the companion server HTTPS address');
  }
  return uri.replace(path: uri.path.endsWith('/') ? uri.path : '${uri.path}/');
}

class CompanionClient {
  CompanionClient(
    this.httpClient, {
    this.timeout = const Duration(seconds: 12),
  });
  final http.Client httpClient;
  final Duration timeout;

  Future<CompanionSession> pair(Uri base, String code) async {
    final value = await _send(
      base,
      'POST',
      'companions/pair',
      body: {'code': code, 'role': 'mobile'},
    );
    final token = value['token'];
    final dataset = value['dataset'];
    if (token is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{32,150}$').hasMatch(token) ||
        dataset is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,100}$').hasMatch(dataset)) {
      throw const FormatException('Invalid pairing response');
    }
    return CompanionSession(base, token, dataset);
  }

  Future<SnapshotPage> fetch(CompanionSession session, int cursor) async {
    final value = await _send(
      session.base,
      'GET',
      'quotas?after=$cursor',
      token: session.token,
    );
    final raw = value['snapshots'];
    final next = value['cursor'];
    final more = value['more'];
    if (raw is! List ||
        raw.length > 500 ||
        next is! int ||
        next < cursor ||
        more is! bool ||
        (more && next <= cursor)) {
      throw const FormatException('Invalid snapshot page');
    }
    return SnapshotPage(
      raw.map((data) {
        if (data is! Map<String, dynamic>) {
          throw const FormatException('Invalid snapshot');
        }
        final snapshot = QuotaSnapshot.fromJson(data);
        if (snapshot.source == QuotaSource.manual) {
          throw const FormatException('Invalid companion source');
        }
        return snapshot;
      }).toList(),
      next,
      more,
    );
  }

  Future<CompanionStatus> status(CompanionSession session) async =>
      CompanionStatus.fromJson(
        await _send(session.base, 'GET', 'sync/status', token: session.token),
      );

  Future<void> requestRefresh(
    CompanionSession session, {
    String? providerId,
    String? accountId,
  }) async {
    await _send(
      session.base,
      'POST',
      'sync',
      body: {
        'providerId': ?providerId,
        if (accountId != null && providerId != null) 'accountId': accountId,
      },
      token: session.token,
    );
  }

  Future<void> revoke(CompanionSession session) async {
    await _send(
      session.base,
      'POST',
      'companions/revoke',
      body: const {},
      token: session.token,
    );
  }

  Future<Map<String, dynamic>> _send(
    Uri base,
    String method,
    String path, {
    String? token,
    Map<String, Object?>? body,
  }) async {
    final abort = Completer<void>();
    final request =
        http.AbortableRequest(
            method,
            base.resolve('api/v1/$path'),
            abortTrigger: abort.future,
          )
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    Future<Map<String, dynamic>> exchange() async {
      final response = await httpClient.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final code = response.statusCode;
        throw switch (code) {
          401 || 403 => const SyncFailure(
            IntegrationState.expired,
            'The pairing expired or was revoked.',
          ),
          429 => SyncFailure(
            IntegrationState.rateLimited,
            'The companion requested a pause.',
            retryAfter: retryDelay(
              response.headers['retry-after'],
              DateTime.now(),
            ),
          ),
          >= 500 => const SyncFailure(
            IntegrationState.failed,
            'The companion service is temporarily unavailable.',
          ),
          _ => SyncFailure(
            IntegrationState.failed,
            'The companion rejected the request ($code).',
          ),
        };
      }
      final data = <int>[];
      await for (final chunk in response.stream) {
        if (data.length + chunk.length > 2 * 1024 * 1024) {
          throw const FormatException(
            'Companion response exceeds the supported size',
          );
        }
        data.addAll(chunk);
      }
      final decoded = jsonDecode(utf8.decode(data));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid companion response');
      }
      return decoded;
    }

    try {
      return await exchange().timeout(timeout);
    } on TimeoutException {
      throw const SyncFailure(
        IntegrationState.offline,
        'The companion did not respond in time.',
      );
    } on SocketException {
      throw const SyncFailure(
        IntegrationState.offline,
        'The companion cannot be reached.',
      );
    } on http.ClientException {
      throw const SyncFailure(
        IntegrationState.offline,
        'The companion cannot be reached.',
      );
    } on HandshakeException {
      throw const SyncFailure(
        IntegrationState.failed,
        'The companion TLS connection could not be verified.',
      );
    } finally {
      abort.complete();
    }
  }
}

Duration? retryDelay(String? header, DateTime now) {
  if (header == null) return null;
  final seconds = int.tryParse(header);
  if (seconds != null && seconds >= 0) {
    return Duration(seconds: seconds.clamp(0, 86400));
  }
  try {
    final wait = HttpDate.parse(header).difference(now);
    if (wait.isNegative) return Duration.zero;
    return wait > const Duration(days: 1) ? const Duration(days: 1) : wait;
  } on FormatException {
    return null;
  } on HttpException {
    return null;
  }
}
