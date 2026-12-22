import 'package:flutter_test/flutter_test.dart';
import 'package:quotalens/quota.dart';
import 'package:quotalens/sync/model.dart';
import 'package:quotalens/sync/notices.dart';
import 'package:quotalens/sync/web.dart';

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

  test('unknown latest reading does not reuse an older percentage', () {
    final known = QuotaSnapshot.fromJson(payload()..['source'] = 'web');
    final unknown = QuotaSnapshot.fromJson(
      payload()
        ..['id'] = 'capture-2'
        ..['capturedAt'] = captured
            .add(const Duration(minutes: 4))
            .toIso8601String()
        ..['source'] = 'web'
        ..remove('remainingPercent'),
    );
    const account = (service: QuotaService.chatgpt, id: 'account-1');
    final state = TrackerState(
      web: WebUsageView(
        accounts: {known.accountKey: const WebAccount()},
        readings: [known, unknown],
      ),
    );
    expect(state.latest(account, QuotaBucket.session, captured), isNull);
    expect(state.newestBuckets(account).values.single.id, 'capture-2');
    expect(state.history(captured).single.remaining, 0);
  });

  test('reset announcements require a measured new window', () {
    final before = QuotaSnapshot.fromJson(payload()..['source'] = 'web');
    final after = QuotaSnapshot.fromJson(
      payload()
        ..['id'] = 'capture-2'
        ..['source'] = 'web'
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
}
