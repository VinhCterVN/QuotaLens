enum QuotaKind { subscription, apiUsage, rateLimit, credits, billing }

enum QuotaAvailability { available, exhausted, resetPending, unknown, disabled }

enum QuotaSource { manual, codex, claudeStatus, antigravityStatus, web }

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

enum IntegrationState {
  unconfigured,
  connecting,
  syncing,
  connected,
  offline,
  expired,
  rateLimited,
  failed,
}

class ProviderCapability {
  const ProviderCapability(
    this.id,
    this.name,
    this.interface, {
    this.direct = false,
    this.oauth = false,
    this.multipleBuckets = true,
    this.eventDriven = false,
    this.manual = true,
    this.companion = true,
    this.creditBalance = false,
  });

  final String id, name, interface;
  final bool direct,
      oauth,
      multipleBuckets,
      eventDriven,
      manual,
      companion,
      creditBalance;
}

const quotaProviders = <String, ProviderCapability>{
  'chatgpt': ProviderCapability(
    'chatgpt',
    'OpenAI ChatGPT and Codex',
    'Codex App Server',
    creditBalance: true,
  ),
  'claude': ProviderCapability(
    'claude',
    'Anthropic Claude and Claude Code',
    'Claude Code Status Line',
    eventDriven: true,
  ),
  'antigravity': ProviderCapability(
    'antigravity',
    'Google Antigravity',
    'Antigravity Status Line',
    eventDriven: true,
  ),
};

class CompanionSession {
  const CompanionSession(this.base, this.token, this.dataset);
  final Uri base;
  final String token, dataset;
}

class SnapshotPage {
  const SnapshotPage(this.snapshots, this.cursor, this.more);
  final List<QuotaSnapshot> snapshots;
  final int cursor;
  final bool more;
}

class CompanionStatus {
  const CompanionStatus(this.lastHeartbeat, this.connections);
  final DateTime? lastHeartbeat;
  final Map<String, String> connections;

  factory CompanionStatus.fromJson(Map<String, dynamic> json) =>
      CompanionStatus(
        json['lastHeartbeat'] is String
            ? DateTime.tryParse(json['lastHeartbeat'] as String)
            : null,
        json['accounts'] is Map<String, dynamic>
            ? (json['accounts'] as Map<String, dynamic>).map(
                (key, value) =>
                    MapEntry(key, value is String ? value : 'unknown'),
              )
            : const {},
      );
}
