import '../quota.dart';
import 'model.dart';

bool confirmsReset(QuotaSnapshot previous, QuotaSnapshot next) {
  final reset = previous.resetsAt;
  return previous.series == next.series &&
      previous.kind == QuotaKind.subscription &&
      next.kind == QuotaKind.subscription &&
      next.capturedAt.isAfter(previous.capturedAt) &&
      next.source != QuotaSource.manual &&
      !next.estimated &&
      !next.disabled &&
      (next.remainingPercent != null || next.remainingAmount != null) &&
      reset != null &&
      !next.capturedAt.isBefore(reset) &&
      next.resetsAt?.isAfter(reset) == true;
}

class QuotaNotice {
  const QuotaNotice(this.id, this.title, this.body, [this.time]);
  final String id, title, body;
  final DateTime? time;
}

Iterable<QuotaNotice> quotaNotices(
  List<QuotaSnapshot> history,
  List<QuotaRule> rules,
  DateTime now,
) sync* {
  final series = <(String, String, String), List<QuotaSnapshot>>{};
  for (final item in history) {
    if (item.kind != QuotaKind.subscription ||
        item.estimated ||
        item.source == QuotaSource.manual) {
      continue;
    }
    series.putIfAbsent(item.series, () => []).add(item);
  }
  for (final points in series.values) {
    points.sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    final latest = points.last;
    if (latest.disabled) continue;
    final previous = points.length > 1 ? points[points.length - 2] : null;
    final provider = QuotaService.values
        .where((service) => service.name == latest.providerId)
        .firstOrNull;
    final label = [
      provider?.short ?? latest.providerId,
      ?latest.accountLabel,
      latest.label,
    ].join(' · ');
    final key = '${latest.accountKey}/${latest.bucketId}';
    final recent = now.difference(latest.capturedAt) < const Duration(hours: 1);
    final active = latest.availabilityAt(now);
    final available =
        active == QuotaAvailability.available ||
        active == QuotaAvailability.exhausted;
    for (final rule in rules.where(
      (rule) =>
          rule.enabled &&
          rule.appliesTo(latest.providerId, latest.accountId, latest.bucketId),
    )) {
      if (rule.id == 'reset') {
        if (recent && previous != null && confirmsReset(previous, latest)) {
          yield QuotaNotice(
            '$key/reset/${previous.resetsAt!.toUtc()}',
            'Quota reset confirmed',
            label,
            latest.capturedAt,
          );
        }
        final reset = latest.resetsAt;
        if (reset != null &&
            reset.isAfter(now) &&
            reset.difference(now) <= const Duration(minutes: 30)) {
          yield QuotaNotice(
            '$key/upcoming/${reset.toUtc()}',
            'Quota reset approaching',
            label,
            reset.subtract(const Duration(minutes: 30)),
          );
        }
      } else if (rule.id == 'stale') {
        if (now.difference(latest.capturedAt) >= const Duration(hours: 24)) {
          yield QuotaNotice(
            '$key/stale/${latest.id}',
            'Quota reading is stale',
            label,
            latest.capturedAt.add(const Duration(hours: 24)),
          );
        }
      } else {
        final current = latest.remainingPercent;
        if (recent &&
            available &&
            current != null &&
            current > 0 &&
            current <= rule.threshold &&
            (previous?.remainingPercent == null ||
                previous!.remainingPercent! > rule.threshold ||
                confirmsReset(previous, latest))) {
          yield QuotaNotice(
            '$key/${rule.id}/${latest.id}',
            rule.title,
            '$label · ${current.toStringAsFixed(0)}% left',
            latest.capturedAt,
          );
        }
      }
    }
    if (recent &&
        active == QuotaAvailability.exhausted &&
        (previous?.availabilityAt(previous.capturedAt) !=
                QuotaAvailability.exhausted ||
            (previous != null && confirmsReset(previous, latest)))) {
      yield QuotaNotice(
        '$key/exhausted/${latest.id}',
        'Quota exhausted',
        label,
        latest.capturedAt,
      );
    }
  }
}
