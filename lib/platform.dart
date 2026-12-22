import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quota.dart';
import 'sync/client.dart';
import 'sync/controller.dart';
import 'sync/model.dart';
import 'sync/notices.dart';
import 'sync/repository.dart';
import 'sync/web.dart';

const launcherChannel = MethodChannel('dev.quotalens/launcher');

Future<bool> openAntigravity() async {
  try {
    return await launcherChannel.invokeMethod<bool>('openAntigravity') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

Future<void> syncLauncher(TrackerState state) async {
  try {
    final now = DateTime.now();
    await launcherChannel.invokeMethod<void>('update', {
      'sample': state.sample,
      'theme': state.theme.name,
      'accent': state.accent,
      'paired': state.connected,
      'lastSync': state.sample
          ? null
          : state.companion.lastSync?.toUtc().toIso8601String(),
      'readings': [
        for (final service in state.launcherServices)
          for (final bucket in QuotaBucket.values)
            if (state.latest(service, bucket, now) case final reading?)
              {
                ...reading.toJson(),
                'label': service.short,
                'bucketLabel': reading.displayLabel ?? bucket.label,
                'source': state.activeAccount(service) == null || state.sample
                    ? 'manual'
                    : 'companion',
              },
      ],
      'trend': state.launcherServices.isEmpty
          ? <int>[]
          : (state
                    .history(now)
                    .where(
                      (reading) =>
                          reading.service == state.launcherServices.first &&
                          reading.bucket == QuotaBucket.session,
                    )
                    .toList()
                  ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt)))
                .reversed
                .take(12)
                .map((reading) => reading.remaining)
                .toList()
                .reversed
                .toList(),
    });
  } on MissingPluginException {
    // Launcher widgets are Android-only.
  } on PlatformException {
    // A launcher refresh must not prevent saving a reading.
  }
}

Future<void> configureBackgroundSync(TrackerState state) async {
  try {
    await launcherChannel.invokeMethod<void>('schedule', {
      'enabled':
          (state.companion.address != null &&
              state.companion.status != IntegrationState.expired) ||
          state.webAccounts.containsValue('connected'),
      'minutes': state.backgroundMinutes,
    });
  } on MissingPluginException {
    // Android background work is unavailable on other platforms.
  } on PlatformException {
    // Foreground synchronization remains available.
  }
}

Future<void> requestQuotaNotifications() async {
  try {
    await launcherChannel.invokeMethod<void>('requestNotifications');
  } on MissingPluginException {
    // Notifications are Android-only.
  } on PlatformException {
    // In-app alerts remain available.
  }
}

Future<void> publishQuotaNotifications(
  TrackerState state,
  QuotaRepository repository,
) async {
  if (!state.pushNotifications || state.sample || !state.connected) {
    return;
  }
  try {
    if (await launcherChannel.invokeMethod<bool>('notificationsAllowed') !=
        true) {
      return;
    }
    final now = DateTime.now();
    final companion = state.companion;
    final heartbeat = companion.lastHeartbeat;
    final hour =
        now.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerHour;
    final notices = [
      ...quotaNotices(companion.readings, state.rules, now),
      if (heartbeat != null &&
          now.difference(heartbeat) > const Duration(minutes: 5))
        QuotaNotice(
          'collector/${heartbeat.toUtc()}',
          'QuotaLens collector is offline',
          'Check that your desktop collector is running.',
        ),
      if (companion.status == IntegrationState.expired)
        const QuotaNotice(
          'auth',
          'QuotaLens pairing expired',
          'Pair your phone again in Settings.',
        ),
      if (companion.status == IntegrationState.failed)
        QuotaNotice(
          'sync/$hour',
          'Quota synchronization failed',
          'Open QuotaLens for connection details.',
        ),
      for (final account in companion.accounts.entries.where(
        (entry) => entry.value == 'authExpired',
      ))
        state.webAccounts.containsKey(account.key)
            ? QuotaNotice(
                'web-auth/${account.key}/${hour ~/ 24}',
                'Sign-in expired',
                'Open QuotaLens to sign in again.',
              )
            : QuotaNotice(
                'provider-auth/${account.key}/$hour',
                'Provider sign-in required',
                'Sign in again on the collector.',
              ),
    ];
    final scope = '${companion.address ?? 'phone'}:${companion.dataset ?? ''}';
    for (final notice in notices.take(15)) {
      final id = '$scope/${notice.id}';
      if (await repository.claimNotification(id, now)) {
        await launcherChannel.invokeMethod<void>('notify', {
          'id': id,
          'title': notice.title,
          'body': notice.body,
        });
      }
    }
  } on Exception {
    // Native notification failures must not affect quota storage.
  }
}

Future<CompanionView> _syncCompanion(
  http.Client transport,
  QuotaRepository repository,
  int retentionDays,
) async {
  const vault = CompanionVault();
  final session = await vault.load();
  if (session == null) return const CompanionView();
  final client = CompanionClient(transport);
  final dataset = datasetFor(session);
  var connection = IntegrationState.connected;
  CompanionStatus? status;
  try {
    await synchronizeSnapshots(
      client,
      repository,
      session,
      retentionDays: retentionDays,
    );
    status = await client.status(session);
    await repository.saveCompanionStatus(dataset, status);
  } on SyncFailure catch (failure) {
    connection = failure.state;
    if (failure.state == IntegrationState.rateLimited) {
      await repository.savePause(
        dataset,
        DateTime.now().add(failure.retryAfter ?? const Duration(minutes: 15)),
      );
    }
    status = await repository.cachedCompanionStatus(dataset);
  }
  final current = await vault.load();
  if (current == null || current.token != session.token) {
    return const CompanionView();
  }
  final (_, lastSync) = await repository.progress(dataset);
  return CompanionView(
    address: session.base,
    dataset: session.dataset,
    status: connection,
    lastSync: lastSync,
    lastHeartbeat: status?.lastHeartbeat,
    accounts: status?.connections ?? const {},
    readings: await repository.history(dataset),
  );
}

Future<void> runQuotaBackgroundJob() async {
  const jobChannel = MethodChannel('dev.quotalens/job');
  final transport = http.Client();
  var retry = false;
  try {
    final preferences = await SharedPreferences.getInstance();
    final saved = TrackerState.decode(
      preferences.getString(Tracker.storageKey),
    );
    final repository = await QuotaRepository.open();
    await refreshWebUsage(
      repository,
      readUsageHeadless,
      retentionDays: saved.retentionDays,
    );
    final companion = await _syncCompanion(
      transport,
      repository,
      saved.retentionDays,
    );
    final web = await loadWebUsage(repository);
    final state = saved.copyWith(
      readings: (await repository.history(QuotaRepository.manualDataset))
          .map(manualReading)
          .toList(),
      companion: companion.merge(web.accounts, web.readings, web.lastSync),
      webAccounts: web.accounts,
    );
    if (!state.connected) return;
    await syncLauncher(state);
    await publishQuotaNotifications(state, repository);
  } on Exception {
    retry = true;
  } finally {
    transport.close();
    await jobChannel.invokeMethod<void>('complete', retry);
  }
}

Future<bool> pinWidget(String size) async {
  try {
    return await launcherChannel.invokeMethod<bool>('pin', size) ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

Future<void> exportReadings(TrackerState state, bool csv) async {
  final readings = state.sample
      ? [
          for (final (index, value) in state.history(DateTime.now()).indexed)
            manualSnapshot(value, 'sample-$index'),
        ]
      : [
          for (final (index, value) in state.readings.indexed)
            manualSnapshot(value, 'manual-$index'),
          ...state.companion.readings,
        ];
  const columns = [
    'providerId',
    'accountId',
    'bucketId',
    'label',
    'kind',
    'source',
    'usedPercent',
    'remainingPercent',
    'usedAmount',
    'remainingAmount',
    'totalAmount',
    'unit',
    'windowSeconds',
    'capturedAt',
    'resetsAt',
    'syncedAt',
    'estimated',
  ];
  final suffix = csv ? 'csv' : 'json';
  final name = state.sample
      ? 'quotalens-sample.$suffix'
      : 'quotalens-readings.$suffix';
  final data = csv
      ? [
          columns.join(','),
          for (final reading in readings)
            [
              for (final column in columns)
                _csv(
                  column == 'source' && state.sample
                      ? 'sample'
                      : reading.toJson()[column],
                ),
            ].join(','),
        ].join('\n')
      : const JsonEncoder.withIndent('  ').convert({
          'source': state.sample ? 'sample' : 'recorded',
          'readings': readings
              .map(
                (reading) => {
                  ...reading.toJson(),
                  if (state.sample) 'source': 'sample',
                },
              )
              .toList(),
        });
  await SharePlus.instance.share(
    ShareParams(
      title: 'QuotaLens readings',
      files: [
        XFile.fromData(
          utf8.encode(data),
          mimeType: csv ? 'text/csv' : 'application/json',
        ),
      ],
      fileNameOverrides: [name],
    ),
  );
}

String _csv(Object? value) {
  if (value == null) return '';
  if (value is! String) return value.toString();
  final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(value) ? "'$value" : value;
  return '"${safe.replaceAll('"', '""')}"';
}
