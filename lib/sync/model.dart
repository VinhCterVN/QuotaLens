enum QuotaKind { subscription, apiUsage, rateLimit, credits, billing }

enum QuotaAvailability { available, exhausted, resetPending, unknown, disabled }

enum QuotaSource { manual, web }

class QuotaSnapshot {
  const QuotaSnapshot({
    required this.id,
    required this.providerId,
    required this.accountId,
    required this.bucketId,
    required this.label,
    required this.kind,
    required this.capturedAt,
    this.source = QuotaSource.manual,
    this.accountLabel,
    this.subscriptionId,
    this.plan,
    this.model,
    this.sharedGroup,
    this.unit,
    this.usedPercent,
    this.remainingPercent,
    this.usedAmount,
    this.remainingAmount,
    this.totalAmount,
    this.windowSeconds,
    this.resetsAt,
    this.syncedAt,
    this.disabled = false,
    this.estimated = false,
  });

  final String id, providerId, accountId, bucketId, label;
  final QuotaKind kind;
  final QuotaSource source;
  final String? accountLabel, subscriptionId, plan, model, sharedGroup, unit;
  final num? usedPercent,
      remainingPercent,
      usedAmount,
      remainingAmount,
      totalAmount;
  final int? windowSeconds;
  final DateTime capturedAt;
  final DateTime? resetsAt, syncedAt;
  final bool disabled, estimated;

  String get accountKey => '$providerId/$accountId';
  (String, String, String) get series => (providerId, accountId, bucketId);

  QuotaAvailability availabilityAt(DateTime now) {
    if (disabled) return QuotaAvailability.disabled;
    if (resetsAt?.isAfter(now) == false) return QuotaAvailability.resetPending;
    if (remainingPercent == 0 || remainingAmount == 0) {
      return QuotaAvailability.exhausted;
    }
    if (remainingPercent == null &&
        remainingAmount == null &&
        usedPercent == null &&
        usedAmount == null &&
        totalAmount == null) {
      return QuotaAvailability.unknown;
    }
    return QuotaAvailability.available;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'providerId': providerId,
    'accountId': accountId,
    'bucketId': bucketId,
    'label': label,
    'kind': kind.name,
    'source': source.name,
    'accountLabel': accountLabel,
    'subscriptionId': subscriptionId,
    'plan': plan,
    'model': model,
    'sharedGroup': sharedGroup,
    'unit': unit,
    'usedPercent': usedPercent,
    'remainingPercent': remainingPercent,
    'usedAmount': usedAmount,
    'remainingAmount': remainingAmount,
    'totalAmount': totalAmount,
    'windowSeconds': windowSeconds,
    'capturedAt': capturedAt.toUtc().toIso8601String(),
    'resetsAt': resetsAt?.toUtc().toIso8601String(),
    'syncedAt': syncedAt?.toUtc().toIso8601String(),
    'disabled': disabled,
    'estimated': estimated,
  };

  factory QuotaSnapshot.fromJson(Map<String, dynamic> json) {
    String? string(String key, {bool required = false}) {
      final value = json[key];
      if (value == null && !required) return null;
      if (value is! String ||
          value.trim().isEmpty ||
          value.length > 200 ||
          value.codeUnits.any((unit) => unit < 32 || unit == 127)) {
        throw FormatException('Invalid $key');
      }
      return value;
    }

    num? number(String key, {int? maximum}) {
      final value = json[key];
      if (value == null) return null;
      if (value is! num ||
          !value.isFinite ||
          value < 0 ||
          (maximum != null && value > maximum)) {
        throw FormatException('Invalid $key');
      }
      return value;
    }

    DateTime? time(String key, {bool required = false}) {
      final value = string(key, required: required);
      if (value == null) return null;
      final date = DateTime.tryParse(value);
      if (date == null || !date.isUtc) throw FormatException('Invalid $key');
      return date;
    }

    bool flag(String key) {
      final value = json[key];
      if (value == null) return false;
      if (value is! bool) throw FormatException('Invalid $key');
      return value;
    }

    final source = string('source');
    final kind = string('kind', required: true);
    final seconds = number('windowSeconds');
    if (seconds != null && (seconds is! int || seconds == 0)) {
      throw const FormatException('Invalid windowSeconds');
    }
    return QuotaSnapshot(
      id: string('id', required: true)!,
      providerId: string('providerId', required: true)!,
      accountId: string('accountId', required: true)!,
      bucketId: string('bucketId', required: true)!,
      label: string('label', required: true)!,
      kind:
          QuotaKind.values.where((item) => item.name == kind).firstOrNull ??
          (throw const FormatException('Unknown measurement kind')),
      source: source == null
          ? QuotaSource.manual
          : QuotaSource.values
                    .where((item) => item.name == source)
                    .firstOrNull ??
                (throw const FormatException('Unknown measurement source')),
      accountLabel: string('accountLabel'),
      subscriptionId: string('subscriptionId'),
      plan: string('plan'),
      model: string('model'),
      sharedGroup: string('sharedGroup'),
      unit: string('unit'),
      usedPercent: number('usedPercent', maximum: 100),
      remainingPercent: number('remainingPercent', maximum: 100),
      usedAmount: number('usedAmount'),
      remainingAmount: number('remainingAmount'),
      totalAmount: number('totalAmount'),
      windowSeconds: seconds as int?,
      capturedAt: time('capturedAt', required: true)!,
      resetsAt: time('resetsAt'),
      syncedAt: time('syncedAt'),
      disabled: flag('disabled'),
      estimated: flag('estimated'),
    );
  }
}

/// A provider account signed in on this phone or read from a server.
class WebAccount {
  const WebAccount({this.connected = true, this.profile, this.server});
  final bool connected;

  /// WebView profile holding this account's session; null is the shared one.
  final String? profile;

  /// Link to the user's own server, including its token.
  final String? server;
}
