import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quotalens/quota.dart';
import 'package:quotalens/sync/controller.dart';
import 'package:quotalens/sync/model.dart';
import 'package:quotalens/sync/web.dart';

void main() {
  final now = DateTime.utc(2026, 12, 22, 12);
  List<QuotaSnapshot> parse(QuotaService service, Object? usage) =>
      parseWebUsage(
        service,
        jsonEncode({
          'account': 'org-1',
          'label': 'Me',
          'plan': 'default_claude_max_5x',
          'usage': usage,
        }),
        now,
      );

  test('Claude windows become remaining percentages', () {
    final rows = parse(QuotaService.claude, {
      'five_hour': {
        'utilization': 42,
        'resets_at': '2026-12-22T15:00:00.123+00:00',
      },
      'seven_day': {'utilization': 107.5, 'resets_at': null},
      'seven_day_opus': null,
      'extra_usage': {'utilization': 3},
    });
    expect(rows.map((row) => row.bucketId), ['five_hour', 'seven_day']);
    expect(rows.map((row) => row.remainingPercent), [58, 0]);
    expect(rows.first.resetsAt?.hour, 15);
    expect(rows.first.plan, 'Max 5x');
    // Stored rows are read back through the strict decoder.
    for (final row in rows) {
      final json = jsonDecode(jsonEncode(row.toJson())) as Map<String, dynamic>;
      expect(QuotaSnapshot.fromJson(json).source, QuotaSource.web);
    }
  });

  test('newer Claude answers keep per-model limits separate', () {
    final rows = parse(QuotaService.claude, {
      'limits': [
        {'group': 'session', 'percent': 5},
        {'group': 'weekly', 'percent': 20},
        {
          'group': 'weekly',
          'percent': 80,
          'scope': {
            'model': {'display_name': 'Opus 5'},
          },
        },
      ],
    });
    expect(rows.map((row) => row.bucketId), [
      'five_hour',
      'seven_day',
      'seven_day_opus_5',
    ]);
    final state = TrackerState(
      companion: const CompanionView().merge(
        {rows.first.accountKey: 'connected'},
        rows,
        now,
      ),
      webAccounts: {rows.first.accountKey: 'connected'},
    );
    expect(state.connected, isTrue);
    expect(state.webStatus(QuotaService.claude), 'connected');
    expect(
      state.latest(QuotaService.claude, QuotaBucket.weekly, now)?.remaining,
      80,
    );
  });

  test('ChatGPT windows use their reported length and refusal flag', () {
    final rows = parse(QuotaService.chatgpt, {
      'rate_limit': {
        'limit_reached': true,
        'primary_window': {
          'used_percent': 90,
          'reset_after_seconds': 600,
          'limit_window_seconds': 18000,
        },
        'secondary_window': {
          'used_percent': 61,
          'reset_at': 1798000000,
          'limit_window_seconds': 604800,
        },
      },
    });
    expect(rows.map((row) => row.label), ['5-hour window', '7-day window']);
    expect(rows.map((row) => row.remainingPercent), [0, 39]);
    expect(rows.first.resetsAt, now.add(const Duration(minutes: 10)));
  });

  test('missing or changed data is an error, never zero percent', () {
    for (final service in webHosts.keys) {
      expect(() => parse(service, {}), throwsA(isA<WebUsageFailure>()));
      expect(
        () => parseWebUsage(service, '<html>', now),
        throwsA(isA<WebUsageFailure>()),
      );
      expect(
        () => parseWebUsage(service, '{"error":"auth"}', now),
        throwsA(
          isA<WebUsageFailure>().having((e) => e.signedOut, 'signedOut', true),
        ),
      );
    }
  });
}
