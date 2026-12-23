import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync/model.dart';
import 'sync/repository.dart';
import 'sync/web.dart';

enum QuotaService {
  claude('Anthropic Claude', 'Claude', 'https://claude.ai/settings/usage'),
  chatgpt('OpenAI ChatGPT', 'ChatGPT', 'https://chatgpt.com/settings/usage'),
  antigravity(
    'Google Antigravity',
    'Antigravity',
    'https://play.google.com/store/apps/details?id=com.google.android.apps.antigravity',
  );

  const QuotaService(this.label, this.short, this.usageUrl);
  final String label;
  final String short;
  final String usageUrl;
}

/// One tracked account; a null [id] means readings entered by hand.
typedef QuotaAccount = ({QuotaService service, String? id});

extension QuotaAccountKey on QuotaAccount {
  String get key => '${service.name}/${id ?? 'manual'}';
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
    this.accountId,
  });

  final QuotaService service;
  final QuotaBucket bucket;
  final int remaining;
  final DateTime recordedAt;
  final DateTime? resetsAt;
  final String? displayLabel, accountId;

  QuotaAccount get account => (service: service, id: accountId);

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

/// How the overview draws each account's session and weekly quota.
enum OverviewChart {
  bars('Bars'),
  rings('Progress rings'),
  doubleRing('Double ring'),
  pie('Pie charts'),
  line('Line chart');

  const OverviewChart(this.label);
  final String label;
}

String chartLineKey(QuotaAccount account, QuotaBucket bucket) =>
    '${account.key}:${bucket.name}';

class TrackerState {
  const TrackerState({
    this.onboarded = false,
    this.sample = false,
    this.sampleSince,
    this.theme = ThemeMode.system,
    this.widgetTheme = ThemeMode.system,
    this.accent = 0,
    this.compact = false,
    this.overviewChart = OverviewChart.bars,
    this.sessionColor = 0,
    this.weeklyColor = 1,
    this.showRingTrack = true,
    this.titleWeight = 800,
    this.showForecast = true,
    this.flippedLines = const [],
    this.lineColors = const {},
    this.services = QuotaService.values,
    this.readings = const [],
    this.rules = defaultRules,
    this.alertsClearedAt,
    this.web = const WebUsageView(),
    this.widgetAccounts = const [],
    this.backgroundMinutes = 30,
    this.pushNotifications = false,
    this.retentionDays = 180,
  });

  final bool onboarded;
  final bool sample;
  final DateTime? sampleSince;
  final ThemeMode theme;

  /// Widgets sit on the launcher, so by default they follow the phone.
  final ThemeMode widgetTheme;
  final int accent;
  final bool compact;
  final OverviewChart overviewChart;

  /// Double ring colours, as chart colour slots.
  final int sessionColor, weeklyColor;

  /// Whether overview rings draw their unfilled part.
  final bool showRingTrack;

  /// Font weight of page titles: 600, 700 or 800.
  final int titleWeight;

  /// Whether single line charts estimate when quota reaches 0%.
  final bool showForecast;

  /// Combined chart lines switched away from their default, which is session
  /// on and weekly off, so accounts added later still show up.
  final List<String> flippedLines;

  /// Chosen combined chart colours, as chart colour slots by line key.
  final Map<String, int> lineColors;
  final List<QuotaService> services;
  final List<QuotaReading> readings;
  final List<QuotaRule> rules;
  final DateTime? alertsClearedAt;
  final WebUsageView web;

  /// Account keys shown on home-screen widgets; empty shows all.
  final List<String> widgetAccounts;
  final int backgroundMinutes, retentionDays;
  final bool pushNotifications;

  TrackerState copyWith({
    bool? onboarded,
    bool? sample,
    DateTime? sampleSince,
    ThemeMode? theme,
    ThemeMode? widgetTheme,
    int? accent,
    bool? compact,
    OverviewChart? overviewChart,
    int? sessionColor,
    int? weeklyColor,
    bool? showRingTrack,
    int? titleWeight,
    bool? showForecast,
    List<String>? flippedLines,
    Map<String, int>? lineColors,
    List<QuotaService>? services,
    List<QuotaReading>? readings,
    List<QuotaRule>? rules,
    DateTime? alertsClearedAt,
    WebUsageView? web,
    List<String>? widgetAccounts,
    int? backgroundMinutes,
    int? retentionDays,
    bool? pushNotifications,
  }) => TrackerState(
    onboarded: onboarded ?? this.onboarded,
    sample: sample ?? this.sample,
    sampleSince: sampleSince ?? this.sampleSince,
    theme: theme ?? this.theme,
    widgetTheme: widgetTheme ?? this.widgetTheme,
    accent: accent ?? this.accent,
    compact: compact ?? this.compact,
    overviewChart: overviewChart ?? this.overviewChart,
    sessionColor: sessionColor ?? this.sessionColor,
    weeklyColor: weeklyColor ?? this.weeklyColor,
    showRingTrack: showRingTrack ?? this.showRingTrack,
    titleWeight: titleWeight ?? this.titleWeight,
    showForecast: showForecast ?? this.showForecast,
    flippedLines: flippedLines ?? this.flippedLines,
    lineColors: lineColors ?? this.lineColors,
    services: services ?? this.services,
    readings: readings ?? this.readings,
    rules: rules ?? this.rules,
    alertsClearedAt: alertsClearedAt ?? this.alertsClearedAt,
    web: web ?? this.web,
    widgetAccounts: widgetAccounts ?? this.widgetAccounts,
    backgroundMinutes: backgroundMinutes ?? this.backgroundMinutes,
    retentionDays: retentionDays ?? this.retentionDays,
    pushNotifications: pushNotifications ?? this.pushNotifications,
  );

  List<QuotaAccount> accountsFor(QuotaService service) {
    final prefix = '${service.name}/';
    final signedIn = [
      if (!sample)
        for (final key in web.accounts.keys)
          if (key.startsWith(prefix))
            (service: service, id: key.substring(prefix.length)),
    ];
    return signedIn.isEmpty ? [(service: service, id: null)] : signedIn;
  }

  List<QuotaAccount> get accounts => [
    for (final service in services) ...accountsFor(service),
  ];

  bool showsLine(QuotaAccount account, QuotaBucket bucket) =>
      (bucket == QuotaBucket.session) !=
      flippedLines.contains(chartLineKey(account, bucket));

  List<QuotaAccount> get launcherAccounts {
    final chosen = accounts
        .where((account) => widgetAccounts.contains(account.key))
        .toList();
    return chosen.isEmpty ? accounts : chosen;
  }

  /// Email or organization of a signed-in account.
  String? accountLabel(QuotaAccount account) => account.id == null
      ? null
      : web
                .latest(account.key)
                .map((item) => item.accountLabel)
                .nonNulls
                .firstOrNull ??
            account.id;

  /// Provider name, with the account when there is more than one.
  String accountTitle(QuotaAccount account) =>
      accountsFor(account.service).length < 2
      ? account.service.short
      : '${account.service.short} · ${accountLabel(account)}';

  /// Whether quotas can be refreshed without typing them in.
  bool get connected => web.accounts.isNotEmpty;

  bool signInExpired(QuotaAccount account) =>
      web.accounts[account.key]?.connected == false;

  Iterable<QuotaSnapshot> accountSnapshots(QuotaAccount account) =>
      sample || account.id == null
      ? const []
      : web.readings.where((item) => item.accountKey == account.key);

  Map<String, QuotaSnapshot> newestBuckets(QuotaAccount account) =>
      sample || account.id == null
      ? const {}
      : {
          for (final snapshot in web.latest(account.key))
            snapshot.bucketId: snapshot,
        };

  Map<QuotaBucket, QuotaSnapshot> _summaryBuckets(QuotaAccount account) {
    final buckets =
        newestBuckets(account).values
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
    QuotaAccount account,
    QuotaBucket bucket,
    QuotaSnapshot snapshot,
  ) {
    final remaining = snapshot.remainingPercent;
    if (remaining == null || snapshot.disabled) return null;
    return QuotaReading(
      account.service,
      bucket,
      remaining == 0 ? 0 : remaining.round().clamp(1, 100),
      snapshot.capturedAt,
      snapshot.resetsAt,
      displayLabel: snapshot.label,
      accountId: account.id,
    );
  }

  Iterable<QuotaReading> history(DateTime now) sync* {
    if (sample) {
      yield* sampleReadings(sampleSince ?? now);
      return;
    }
    for (final account in QuotaService.values.expand(accountsFor)) {
      yield* accountHistory(account, now);
    }
  }

  Iterable<QuotaReading> accountHistory(
    QuotaAccount account,
    DateTime now,
  ) sync* {
    if (sample || account.id == null) {
      yield* (sample ? sampleReadings(sampleSince ?? now) : readings).where(
        (reading) => reading.service == account.service,
      );
      return;
    }
    final buckets = {
      for (final entry in _summaryBuckets(account).entries)
        entry.value.bucketId: entry.key,
    };
    for (final snapshot in accountSnapshots(account)) {
      if (buckets[snapshot.bucketId] case final bucket?) {
        if (_project(account, bucket, snapshot) case final reading?) {
          yield reading;
        }
      }
    }
  }

  QuotaReading? latest(QuotaAccount account, QuotaBucket bucket, DateTime now) {
    if (!sample && account.id != null) {
      final snapshot = _summaryBuckets(account)[bucket];
      return snapshot == null ? null : _project(account, bucket, snapshot);
    }
    QuotaReading? result;
    for (final reading in accountHistory(account, now)) {
      if (reading.bucket == bucket &&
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
    'widgetTheme': widgetTheme.name,
    'accent': accent,
    'compact': compact,
    'overviewChart': overviewChart.name,
    'sessionColor': sessionColor,
    'weeklyColor': weeklyColor,
    'showRingTrack': showRingTrack,
    'titleWeight': titleWeight,
    'showForecast': showForecast,
    'flippedLines': flippedLines,
    'lineColors': lineColors,
    'services': services.map((service) => service.name).toList(),
    if (includeReadings)
      'readings': readings.map((reading) => reading.toJson()).toList(),
    'rules': rules.map((rule) => rule.toJson()).toList(),
    'alertsClearedAt': alertsClearedAt?.toIso8601String(),
    'widgetAccounts': widgetAccounts,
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
      widgetTheme: ThemeMode.values.byName(
        json['widgetTheme'] as String? ?? 'system',
      ),
      accent: (json['accent'] as int? ?? 0).clamp(0, 2),
      compact: json['compact'] == true,
      overviewChart: OverviewChart.values.byName(
        json['overviewChart'] as String? ?? 'bars',
      ),
      sessionColor: (json['sessionColor'] as int? ?? 0).clamp(0, 7),
      weeklyColor: (json['weeklyColor'] as int? ?? 1).clamp(0, 7),
      showRingTrack: json['showRingTrack'] != false,
      titleWeight: (json['titleWeight'] as int? ?? 800).clamp(600, 800),
      showForecast: json['showForecast'] != false,
      flippedLines: (json['flippedLines'] as List?)?.cast<String>() ?? const [],
      lineColors: {
        for (final MapEntry(:key, :value)
            in (json['lineColors'] as Map<String, dynamic>? ?? {}).entries)
          key: (value as int).clamp(0, 7),
      },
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
      widgetAccounts:
          (json['widgetAccounts'] as List?)?.cast<String>() ?? const [],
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
final trackerViewProvider = Provider<TrackerState>(
  (ref) =>
      ref.watch(trackerProvider).copyWith(web: ref.watch(webUsageProvider)),
);

Future<void> refreshQuotas(WidgetRef ref) =>
    ref.read(webUsageProvider.notifier).refresh(force: true);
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
    final base = next.copyWith(web: const WebUsageView());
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
      state.copyWith(sample: false, readings: [...state.readings, reading]),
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
