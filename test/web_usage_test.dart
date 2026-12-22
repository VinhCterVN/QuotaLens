import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quotalens/quota.dart';
import 'package:quotalens/sync/model.dart';
import 'package:quotalens/sync/server.dart';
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
    const account = (service: QuotaService.claude, id: 'org-1');
    final state = TrackerState(
      web: WebUsageView(
        accounts: {account.key: const WebAccount()},
        readings: rows,
      ),
    );
    expect(state.connected, isTrue);
    expect(state.latest(account, QuotaBucket.weekly, now)?.remaining, 80);
  });

  test('accounts of one provider keep separate quotas and names', () {
    List<QuotaSnapshot> usage(String id, int used) => parseWebUsage(
      QuotaService.claude,
      '{"account":"$id","label":"$id@example.com","usage":{"five_hour":{"utilization":$used}}}',
      now,
    );
    final state = TrackerState(
      services: const [QuotaService.claude, QuotaService.antigravity],
      web: WebUsageView(
        accounts: const {
          'claude/work': WebAccount(profile: 'a'),
          'claude/home': WebAccount(connected: false, profile: 'b'),
        },
        readings: [...usage('work', 10), ...usage('home', 95)],
      ),
    );
    expect(state.accounts.map((item) => item.key), [
      'claude/work',
      'claude/home',
      'antigravity/manual',
    ]);
    final [work, home, manual] = state.accounts;
    int? left(QuotaAccount account) =>
        state.latest(account, QuotaBucket.session, now)?.remaining;
    expect([left(work), left(home), left(manual)], [90, 5, null]);
    expect(state.accountTitle(home), 'Claude · home@example.com');
    expect(state.signInExpired(home), isTrue);
    expect(state.accountHistory(work, now).single.account, work);
    final chosen = state.copyWith(widgetAccounts: ['claude/home', 'gone']);
    expect(chosen.launcherAccounts, [home]);
  });

  test('a server reading keeps its own time and leads with Gemini', () {
    List<QuotaSnapshot> read(Object? usage) => parseWebUsage(
      QuotaService.antigravity,
      jsonEncode({'account': 'vps.test', 'label': 'vps.test', 'usage': usage}),
      now,
    );
    final rows = read({
      'capturedAt': '2026-12-22T09:30:00.5+00:00',
      'plan': 'Pro',
      'buckets': {
        '3p-5h': {'remaining': 0},
        '3p-weekly': {'remaining': 1},
        'gemini-5h': {'remaining': 0.5, 'resetsAt': '2026-12-22T18:29:34Z'},
        'gemini-weekly': {'remaining': 0.79},
        'mystery': {'remaining': 0.1},
      },
    });
    expect(rows, hasLength(4));
    expect(rows.first.capturedAt, DateTime.utc(2026, 12, 22, 9, 30, 0, 500));
    expect(rows.first.plan, 'Pro');
    const account = (service: QuotaService.antigravity, id: 'vps.test');
    final state = TrackerState(
      web: WebUsageView(
        accounts: {account.key: const WebAccount(server: 'https://vps.test')},
        readings: rows,
      ),
    );
    final session = state.latest(account, QuotaBucket.session, now);
    expect(session?.displayLabel, 'Gemini · 5-hour window');
    expect(session?.remaining, 50);
    expect(state.latest(account, QuotaBucket.weekly, now)?.remaining, 79);
    expect(() => read({'buckets': {}}), throwsA(isA<WebUsageFailure>()));
  });

  test('server links need HTTPS and a token', () {
    final token = 'a' * 43;
    expect(parseServerLink(' https://vps.test/q#$token\n')?.fragment, token);
    for (final bad in [
      'http://vps.test#$token',
      'https://vps.test',
      'https://me@vps.test#$token',
      'https://vps.test#short',
      token,
    ]) {
      expect(parseServerLink(bad), isNull, reason: bad);
    }
  });

  test('servers are separate accounts', () {
    final accounts = <String, WebAccount>{};
    const service = QuotaService.antigravity;
    linkAccount(accounts, service, 'antigravity/a', null, 'https://a#1');
    linkAccount(accounts, service, 'antigravity/b', null, 'https://b#1');
    linkAccount(accounts, service, 'antigravity/a', null, 'https://a#2');
    expect(accounts.keys, ['antigravity/a', 'antigravity/b']);
    expect(accounts['antigravity/a']?.server, 'https://a#2');
  });

  test('a session holds one account per provider', () {
    final accounts = <String, WebAccount>{
      'claude/one': const WebAccount(),
      'chatgpt/one': const WebAccount(),
      'claude/two': const WebAccount(profile: 'p2'),
    };
    // The shared session switched to another Claude account.
    linkAccount(accounts, QuotaService.claude, 'claude/three', null);
    expect(accounts.keys, ['chatgpt/one', 'claude/two', 'claude/three']);
    // Signing in again elsewhere moves the account to the new session.
    linkAccount(accounts, QuotaService.claude, 'claude/two', 'p4');
    expect(accounts['claude/two']?.profile, 'p4');
    expect(accounts, hasLength(3));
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
