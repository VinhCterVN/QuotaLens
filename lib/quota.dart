import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync/controller.dart';
import 'sync/model.dart';
import 'sync/repository.dart';
import 'sync/web.dart';

enum QuotaService {
  claude(
    'Anthropic Claude',
    'Claude',
    'https://claude.ai/settings/usage',
    Icons.auto_awesome_outlined,
  ),
  chatgpt(
    'OpenAI ChatGPT',
    'ChatGPT',
    'https://chatgpt.com/settings/usage',
    Icons.center_focus_weak,
  ),
  antigravity(
    'Google Antigravity',
    'Antigravity',
    'https://play.google.com/store/apps/details?id=com.google.android.apps.antigravity',
    Icons.auto_awesome,
  );

  const QuotaService(this.label, this.short, this.usageUrl, this.icon);
  final String label;
  final String short;
  final String usageUrl;
  final IconData icon;
}

enum QuotaBucket {
  session('Session'),
  weekly('Weekly');

  const QuotaBucket(this.label);
  final String label;
}

class QuotaReading {
  const QuotaReading(
    this.service,
    this.bucket,
    this.remaining,
    this.recordedAt,
    this.resetsAt, {
    this.displayLabel,
  });

  final QuotaService service;
  final QuotaBucket bucket;
  final int remaining;
  final DateTime recordedAt;
  final DateTime? resetsAt;
  final String? displayLabel;

  bool expiredAt(DateTime time) => resetsAt?.isAfter(time) == false;

  Map<String, Object?> toJson() => {
    'service': service.name,
    'bucket': bucket.name,
    'remaining': remaining,
    'recordedAt': recordedAt.toUtc().toIso8601String(),
    'resetsAt': resetsAt?.toUtc().toIso8601String(),
  };

  factory QuotaReading.fromJson(Map<String, dynamic> json) => QuotaReading(
    QuotaService.values.byName(json['service'] as String),
    QuotaBucket.values.byName(json['bucket'] as String),
    json['remaining'] as int,
    DateTime.parse(json['recordedAt'] as String),
    DateTime.tryParse(json['resetsAt'] as String? ?? ''),
  );
}

class QuotaRule {
  const QuotaRule(
    this.id,
    this.title,
    this.threshold,
    this.enabled, {
    this.providerId,
    this.accountId,
    this.bucketId,
  });
  final String id;
  final String title;
  final int threshold;
  final bool enabled;
  final String? providerId, accountId, bucketId;

  Map<String, Object> toJson() => {
    'id': id,
    'title': title,
    'threshold': threshold,
    'enabled': enabled,
    'providerId': ?providerId,
    'accountId': ?accountId,
    'bucketId': ?bucketId,
  };

  factory QuotaRule.fromJson(Map<String, dynamic> json) => QuotaRule(
    json['id'] as String,
    json['title'] as String,
    json['threshold'] as int,
    json['enabled'] as bool,
    providerId: json['providerId'] as String?,
    accountId: json['accountId'] as String?,
    bucketId: json['bucketId'] as String?,
  );

  bool appliesTo(String provider, String account, String bucket) =>
      (providerId == null || providerId == provider) &&
      (accountId == null || accountId == account) &&
      (bucketId == null || bucketId == bucket);

  QuotaRule enable(bool value) => QuotaRule(
    id,
    title,
    threshold,
    value,
    providerId: providerId,
    accountId: accountId,
    bucketId: bucketId,
  );
}

const defaultRules = [
  QuotaRule('critical', 'Critical low quota', 15, true),
  QuotaRule('moderate', 'Moderate usage', 35, true),
  QuotaRule('reset', 'Quota reset ready', 0, true),
  QuotaRule('stale', 'Stale readings', 0, true),
];

class TrackerState {
  const TrackerState({
    this.onboarded = false,
    this.sample = false,
    this.sampleSince,
    this.theme = ThemeMode.system,
    this.accent = 0,
    this.compact = false,
    this.services = QuotaService.values,
    this.readings = const [],
    this.rules = defaultRules,
    this.alertsClearedAt,
    this.selectedAccounts = const {},
    this.companion = const CompanionView(),
    this.webAccounts = const {},
    this.widgetServices = const [],
    this.backgroundMinutes = 30,
    this.pushNotifications = false,
    this.retentionDays = 180,
  });

  final bool onboarded;
  final bool sample;
  final DateTime? sampleSince;
  final ThemeMode theme;
  final int accent;
  final bool compact;
  final List<QuotaService> services;
  final List<QuotaReading> readings;
  final List<QuotaRule> rules;
  final DateTime? alertsClearedAt;
  final Map<String, String> selectedAccounts;
  final CompanionView companion;

  /// Accounts signed in on this phone; also merged into [companion].
  final Map<String, String> webAccounts;
  final List<QuotaService> widgetServices;
  final int backgroundMinutes, retentionDays;
  final bool pushNotifications;

  TrackerState copyWith({
    bool? onboarded,
    bool? sample,
    DateTime? sampleSince,
    ThemeMode? theme,
    int? accent,
    bool? compact,
    List<QuotaService>? services,
    List<QuotaReading>? readings,
    List<QuotaRule>? rules,
    DateTime? alertsClearedAt,
    Map<String, String>? selectedAccounts,
    CompanionView? companion,
    Map<String, String>? webAccounts,
    List<QuotaService>? widgetServices,
    int? backgroundMinutes,
    int? retentionDays,
    bool? pushNotifications,
  }) => TrackerState(
    onboarded: onboarded ?? this.onboarded,
    sample: sample ?? this.sample,
    sampleSince: sampleSince ?? this.sampleSince,
    theme: theme ?? this.theme,
    accent: accent ?? this.accent,
    compact: compact ?? this.compact,
    services: services ?? this.services,
    readings: readings ?? this.readings,
    rules: rules ?? this.rules,
    alertsClearedAt: alertsClearedAt ?? this.alertsClearedAt,
    selectedAccounts: selectedAccounts ?? this.selectedAccounts,
    companion: companion ?? this.companion,
    webAccounts: webAccounts ?? this.webAccounts,
    widgetServices: widgetServices ?? this.widgetServices,
    backgroundMinutes: backgroundMinutes ?? this.backgroundMinutes,
    retentionDays: retentionDays ?? this.retentionDays,
    pushNotifications: pushNotifications ?? this.pushNotifications,
  );

  List<QuotaService> get launcherServices => widgetServices.isEmpty
      ? services
      : widgetServices.where(services.contains).toList();

  /// Whether quotas can be refreshed without typing them in.
  bool get connected => companion.address != null || webAccounts.isNotEmpty;

  /// Sign-in status when [service] is shown from an account on this phone.
  String? webStatus(QuotaService service) =>
      webAccounts['${service.name}/${activeAccount(service)}'];

  String? activeAccount(QuotaService service) {
    final selection = selectedAccounts[service.name];
    if (selection == QuotaRepository.manualDataset) return null;
    final accounts = companion
        .latest(provider: service.name)
        .where((snapshot) => snapshot.kind == QuotaKind.subscription)
        .map((snapshot) => snapshot.accountId)
        .toSet();
    accounts.addAll(
      companion.accounts.keys
          .where((key) => key.startsWith('${service.name}/'))
          .map((key) => key.split('/').last),
    );
    return accounts.contains(selection) ? selection : accounts.firstOrNull;
  }

  Iterable<QuotaSnapshot> providerSnapshots(QuotaService service) {
    final account = activeAccount(service);
    if (sample || account == null) return const [];
    return companion.readings.where(
      (snapshot) =>
          snapshot.providerId == service.name && snapshot.accountId == account,
    );
  }

  Map<String, QuotaSnapshot> newestBuckets(QuotaService service) {
    final account = activeAccount(service);
    if (sample || account == null) return const {};
    return {
      for (final snapshot in companion.latest(
        provider: service.name,
        account: account,
      ))
        snapshot.bucketId: snapshot,
    };
  }

  Map<QuotaBucket, QuotaSnapshot> _summaryBuckets(QuotaService service) {
    final buckets =
        newestBuckets(service).values
            .where(
              (snapshot) =>
                  snapshot.kind == QuotaKind.subscription && !snapshot.disabled,
            )
            .toList()
          ..sort((a, b) {
            final duration = (a.windowSeconds ?? (1 << 30)).compareTo(
              b.windowSeconds ?? (1 << 30),
            );
            return duration == 0 ? a.bucketId.compareTo(b.bucketId) : duration;
          });
    return {
      QuotaBucket.session: ?buckets
          .where((snapshot) => snapshot.windowSeconds != 604800)
          .firstOrNull,
      QuotaBucket.weekly: ?buckets
          .where((snapshot) => snapshot.windowSeconds == 604800)
          .firstOrNull,
    };
  }

  QuotaReading? _project(
    QuotaService service,
    QuotaBucket bucket,
    QuotaSnapshot snapshot,
  ) {
    final remaining = snapshot.remainingPercent;
    if (remaining == null || snapshot.disabled) return null;
    return QuotaReading(
      service,
      bucket,
      remaining == 0 ? 0 : remaining.round().clamp(1, 100),
      snapshot.capturedAt,
      snapshot.resetsAt,
      displayLabel: snapshot.label,
    );
  }

  Iterable<QuotaReading> history(DateTime now) sync* {
    if (sample) {
      yield* sampleReadings(sampleSince ?? now);
      return;
    }
    final manualServices = QuotaService.values
        .where((service) => activeAccount(service) == null)
        .toSet();
    yield* readings.where(
      (reading) => manualServices.contains(reading.service),
    );
    for (final service in QuotaService.values) {
      if (manualServices.contains(service)) continue;
      final buckets = {
        for (final entry in _summaryBuckets(service).entries)
          entry.value.bucketId: entry.key,
      };
      for (final snapshot in providerSnapshots(service)) {
        if (buckets[snapshot.bucketId] case final bucket?) {
          if (_project(service, bucket, snapshot) case final reading?) {
            yield reading;
          }
        }
      }
    }
  }

  QuotaReading? latest(QuotaService service, QuotaBucket bucket, DateTime now) {
    if (!sample && activeAccount(service) != null) {
      final snapshot = _summaryBuckets(service)[bucket];
      return snapshot == null ? null : _project(service, bucket, snapshot);
    }
    QuotaReading? result;
    for (final reading
        in sample ? sampleReadings(sampleSince ?? now) : readings) {
      if (reading.service == service &&
          reading.bucket == bucket &&
          (result == null || !reading.recordedAt.isBefore(result.recordedAt))) {
        result = reading;
      }
    }
    return result;
  }

  String encode({bool includeReadings = true}) => jsonEncode({
    'onboarded': onboarded,
    'sample': sample,
    'theme': theme.name,
    'accent': accent,
    'compact': compact,
    'services': services.map((service) => service.name).toList(),
    if (includeReadings)
      'readings': readings.map((reading) => reading.toJson()).toList(),
    'rules': rules.map((rule) => rule.toJson()).toList(),
    'alertsClearedAt': alertsClearedAt?.toIso8601String(),
    'selectedAccounts': selectedAccounts,
    'widgetServices': widgetServices.map((service) => service.name).toList(),
    'backgroundMinutes': backgroundMinutes,
    'retentionDays': retentionDays,
    'pushNotifications': pushNotifications,
  });

  factory TrackerState.decode(String? raw) {
    if (raw == null) return const TrackerState();
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return TrackerState(
      onboarded: json['onboarded'] == true,
      sample: json['sample'] == true,
      theme: ThemeMode.values.byName(json['theme'] as String? ?? 'system'),
      accent: (json['accent'] as int? ?? 0).clamp(0, 2),
      compact: json['compact'] == true,
      services:
          (json['services'] as List?)
              ?.cast<String>()
              .map(QuotaService.values.byName)
              .toList() ??
          QuotaService.values,
      readings: (json['readings'] as List? ?? [])
          .cast<Map<String, dynamic>>()
          .map(QuotaReading.fromJson)
          .toList(),
      rules:
          (json['rules'] as List?)
              ?.cast<Map<String, dynamic>>()
              .map(QuotaRule.fromJson)
              .toList() ??
          defaultRules,
      alertsClearedAt: DateTime.tryParse(
        json['alertsClearedAt'] as String? ?? '',
      ),
      selectedAccounts:
          (json['selectedAccounts'] as Map?)?.cast<String, String>() ??
          const {},
      widgetServices:
          (json['widgetServices'] as List?)
              ?.cast<String>()
              .map(QuotaService.values.byName)
              .toList() ??
          const [],
      backgroundMinutes: (json['backgroundMinutes'] as int? ?? 30).clamp(
        15,
        240,
      ),
      retentionDays: (json['retentionDays'] as int? ?? 180).clamp(90, 730),
      pushNotifications: json['pushNotifications'] == true,
    );
  }
}

final preferencesProvider = Provider<SharedPreferences>(
  (ref) => throw StateError('Preferences are required'),
);
final trackerProvider = NotifierProvider<Tracker, TrackerState>(Tracker.new);
final trackerViewProvider = Provider<TrackerState>((ref) {
  final web = ref.watch(webUsageProvider);
  return ref
      .watch(trackerProvider)
      .copyWith(
        companion: ref
            .watch(companionProvider)
            .merge(web.accounts, web.readings, web.lastSync),
        webAccounts: web.accounts,
      );
});

Future<void> refreshQuotas(WidgetRef ref) => Future.wait([
  ref.read(companionProvider.notifier).refresh(requestNew: true),
  ref.read(webUsageProvider.notifier).refresh(force: true),
]);
final initialManualReadingsProvider = Provider<List<QuotaReading>?>(
  (ref) => null,
);
final clockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(seconds: 30), (_) => DateTime.now());
});

class Tracker extends Notifier<TrackerState> {
  static const storageKey = 'quotalens.tracker.v1';
  Future<void> _writes = Future.value();

  @override
  TrackerState build() {
    final saved = ref.watch(preferencesProvider).getString(storageKey);
    try {
      final manual = ref.watch(initialManualReadingsProvider);
      final restored = TrackerState.decode(saved).copyWith(readings: manual);
      return restored.sample
          ? restored.copyWith(sampleSince: DateTime.now())
          : restored;
    } on FormatException {
      return const TrackerState();
    } on ArgumentError {
      return const TrackerState();
    } on TypeError {
      return const TrackerState();
    }
  }

  Future<void> update(TrackerState next) {
    final preferences = ref.read(preferencesProvider);
    final base = next.copyWith(
      companion: const CompanionView(),
      webAccounts: const {},
    );
    final updated = base.sample && !state.sample
        ? base.copyWith(sampleSince: DateTime.now())
        : base;
    state = updated;
    final write = _writes.then((_) async {
      if (!await preferences.setString(
        storageKey,
        updated.encode(
          includeReadings: ref.read(quotaRepositoryProvider) == null,
        ),
      )) {
        throw StateError('Could not save quota data.');
      }
    });
    _writes = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  Future<void> record(QuotaReading reading) async {
    if (reading.remaining < 0 || reading.remaining > 100) {
      throw RangeError.range(reading.remaining, 0, 100);
    }
    final repository = ref.read(quotaRepositoryProvider);
    if (repository != null) {
      await repository.saveManual(
        manualSnapshot(
          reading,
          'manual-${reading.service.name}-${reading.bucket.name}-${reading.recordedAt.microsecondsSinceEpoch}',
        ),
      );
    }
    await update(
      state.copyWith(
        sample: false,
        readings: [...state.readings, reading],
        selectedAccounts: {
          ...state.selectedAccounts,
          reading.service.name: QuotaRepository.manualDataset,
        },
      ),
    );
  }
}

QuotaSnapshot manualSnapshot(QuotaReading reading, String id) => QuotaSnapshot(
  id: id,
  providerId: reading.service.name,
  accountId: QuotaRepository.manualDataset,
  bucketId: reading.bucket.name,
  label: reading.bucket.label,
  kind: QuotaKind.subscription,
  capturedAt: reading.recordedAt,
  remainingPercent: reading.remaining,
  resetsAt: reading.resetsAt,
);

QuotaReading manualReading(QuotaSnapshot snapshot) => QuotaReading(
  QuotaService.values.byName(snapshot.providerId),
  QuotaBucket.values.byName(snapshot.bucketId),
  snapshot.remainingPercent!.toInt(),
  snapshot.capturedAt,
  snapshot.resetsAt,
);

List<QuotaReading> sampleReadings(DateTime now) {
  const samples = [
    ([96, 74, 96, 56, 65, 12], 41, 102),
    ([90, 77, 69, 56, 48, 35], 62, 135),
    ([94, 81, 97, 92, 83, 72], 48, 248),
  ];
  return [
    for (final (index, service) in QuotaService.values.indexed) ...[
      for (final (point, remaining) in samples[index].$1.indexed)
        QuotaReading(
          service,
          QuotaBucket.session,
          remaining,
          now.subtract(Duration(minutes: (5 - point) * 32 + 2)),
          now.add(Duration(minutes: samples[index].$3)),
        ),
      QuotaReading(
        service,
        QuotaBucket.weekly,
        samples[index].$2,
        now.subtract(const Duration(minutes: 2)),
        now.add(const Duration(days: 2)),
      ),
    ],
  ];
}

String countdown(DateTime reset, DateTime now) {
  final remaining = reset.difference(now);
  if (remaining <= Duration.zero) return 'Reset window passed';
  if (remaining.inDays > 0) {
    return '${remaining.inDays}d ${remaining.inHours % 24}h';
  }
  if (remaining.inHours > 0) {
    return '${remaining.inHours}h ${remaining.inMinutes % 60}m';
  }
  return remaining.inMinutes == 0 ? '<1m' : '${remaining.inMinutes}m';
}

String age(DateTime recorded, DateTime now) {
  final duration = now.difference(recorded);
  if (duration.inDays > 0) return '${duration.inDays}d ago';
  if (duration.inHours > 0) return '${duration.inHours}h ago';
  if (duration.inMinutes > 0) return '${duration.inMinutes}m ago';
  return 'Just now';
}
