import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:quotalens/quota.dart';
import 'package:quotalens/sync/client.dart';
import 'package:quotalens/sync/controller.dart';
import 'package:quotalens/sync/model.dart';
import 'package:quotalens/sync/notices.dart';

void main() {
  final captured = DateTime.utc(2026, 12, 22);
  final reset = captured.add(const Duration(hours: 5));

  Map<String, Object?> payload() => {
    'id': 'capture-1',
    'providerId': 'chatgpt',
    'accountId': 'account-1',
    'bucketId': 'codex/primary',
    'label': 'Codex',
    'kind': 'subscription',
    'capturedAt': captured.toIso8601String(),
    'resetsAt': reset.toIso8601String(),
    'remainingPercent': 0,
    'windowSeconds': 18000,
  };

  test('zero is exhausted and then awaits confirmation at reset', () {
    final snapshot = QuotaSnapshot.fromJson(payload());
    expect(snapshot.remainingPercent, 0);
    expect(snapshot.availabilityAt(captured), QuotaAvailability.exhausted);
    expect(snapshot.availabilityAt(reset), QuotaAvailability.resetPending);
  });

  test('amount-only buckets preserve null ratios and provider units', () {
    final snapshot = QuotaSnapshot.fromJson(
      payload()
        ..remove('remainingPercent')
        ..['remainingAmount'] = 120
        ..['unit'] = 'credits',
    );
    expect(snapshot.remainingPercent, isNull);
    expect(snapshot.remainingAmount, 120);
    expect(snapshot.unit, 'credits');
  });

  test('malformed percentages are rejected instead of coerced to zero', () {
    expect(
      () => QuotaSnapshot.fromJson(payload()..['remainingPercent'] = 110),
      throwsFormatException,
    );
  });

  test(
    'unknown latest companion reading does not reuse an older percentage',
    () {
      final known = QuotaSnapshot.fromJson(payload()..['source'] = 'codex');
      final unknown = QuotaSnapshot.fromJson(
        payload()
          ..['id'] = 'capture-2'
          ..['capturedAt'] = captured
              .add(const Duration(minutes: 4))
              .toIso8601String()
          ..['source'] = 'codex'
          ..remove('remainingPercent'),
      );
      final state = TrackerState(
        companion: CompanionView(readings: [known, unknown]),
      );
      expect(
        state.latest(QuotaService.chatgpt, QuotaBucket.session, captured),
        isNull,
      );
      expect(
        state.newestBuckets(QuotaService.chatgpt).values.single.id,
        'capture-2',
      );
      expect(state.history(captured).single.remaining, 0);
    },
  );

  test('reset announcements require a measured new window', () {
    final before = QuotaSnapshot.fromJson(payload()..['source'] = 'codex');
    final after = QuotaSnapshot.fromJson(
      payload()
        ..['id'] = 'capture-2'
        ..['source'] = 'codex'
        ..['remainingPercent'] = 97
        ..['capturedAt'] = reset.toIso8601String()
        ..['resetsAt'] = reset.add(const Duration(hours: 5)).toIso8601String(),
    );
    expect(confirmsReset(before, after), isTrue);
    expect(quotaNotices([before], defaultRules, reset), isEmpty);
    final notices = quotaNotices([before, after], defaultRules, reset).toList();
    final replay = quotaNotices([before, after], defaultRules, reset).toList();
    expect(notices.single.title, 'Quota reset confirmed');
    expect(notices.single.id, replay.single.id);
  });

  test('legacy migration preserves zero, timestamps and window identity', () {
    final original = QuotaReading(
      QuotaService.claude,
      QuotaBucket.weekly,
      0,
      captured,
      reset,
    );
    final restored = manualReading(
      QuotaSnapshot.fromJson(manualSnapshot(original, 'legacy-0').toJson()),
    );
    expect(restored.toJson(), original.toJson());
  });

  test('companion reads quota pages at the supplied HTTPS origin', () async {
    final transport = MockClient((request) async {
      expect(request.method, 'GET');
      expect(
        request.url.toString(),
        'https://example.test/quotalens/api/v1/quotas?after=7',
      );
      expect(request.headers['authorization'], 'Bearer fixture');
      return http.Response(
        jsonEncode({
          'cursor': 13,
          'more': false,
          'snapshots': [payload()..['source'] = 'codex'],
        }),
        200,
      );
    });
    addTearDown(transport.close);
    final client = CompanionClient(transport);
    final session = CompanionSession(
      companionBase('https://example.test/quotalens'),
      'fixture',
      'account',
    );
    final page = await client.fetch(session, 7);
    expect(page.cursor, 13);
    expect(page.snapshots.single.remainingPercent, 0);
  });

  test(
    'rate limits retain Retry-After and insecure addresses are rejected',
    () async {
      final transport = MockClient(
        (_) async => http.Response('{}', 429, headers: {'retry-after': '75'}),
      );
      addTearDown(transport.close);
      final session = CompanionSession(
        companionBase('https://example.test'),
        'fixture',
        'account',
      );
      await expectLater(
        CompanionClient(transport).fetch(session, 0),
        throwsA(
          isA<SyncFailure>()
              .having(
                (failure) => failure.state,
                'status',
                IntegrationState.rateLimited,
              )
              .having(
                (failure) => failure.retryAfter,
                'delay',
                const Duration(seconds: 75),
              ),
        ),
      );
      expect(() => companionBase('http://example.test'), throwsFormatException);
      expect(
        () => companionBase('https://user:secret@example.test'),
        throwsFormatException,
      );
    },
  );
}
