import 'dart:convert';

import 'package:flutter/services.dart';

import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quota.dart';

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
  final now = DateTime.now();
  Map<String, Object?>? window(QuotaAccount account, QuotaBucket bucket) {
    final reading = state.latest(account, bucket, now);
    return reading == null
        ? null
        : {
            'remaining': reading.remaining,
            'recordedAt': reading.recordedAt.millisecondsSinceEpoch,
            'resetsAt': ?reading.resetsAt?.millisecondsSinceEpoch,
          };
  }

  try {
    await launcherChannel.invokeMethod<void>('update', {
      'sample': state.sample,
      'theme': state.theme.name,
      'accent': state.accent,
      'connected': state.connected && !state.sample,
      'checkedAt': ?(state.sample
          ? null
          : state.web.lastSync?.millisecondsSinceEpoch),
      'accounts': [
        for (final account in state.launcherAccounts)
          {
            'service': account.service.name,
            'name': account.service.short,
            'label': ?state.accountLabel(account),
            'expired': state.signInExpired(account),
            'session': ?window(account, QuotaBucket.session),
            'weekly': ?window(account, QuotaBucket.weekly),
            'trend': _trend(state, account, now),
          },
      ],
    });
  } on MissingPluginException {
    // Launcher widgets are Android-only.
  } on PlatformException {
    // A launcher refresh must not prevent saving a reading.
  }
}

List<int> _trend(TrackerState state, QuotaAccount account, DateTime now) {
  final points =
      state
          .accountHistory(account, now)
          .where((reading) => reading.bucket == QuotaBucket.session)
          .toList()
        ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
  return [
    for (final point in points.skip(
      points.length > 24 ? points.length - 24 : 0,
    ))
      point.remaining,
  ];
}

Future<void> configureBackgroundSync(TrackerState state) async {
  try {
    await launcherChannel.invokeMethod<void>('schedule', {
      'enabled': state.web.accounts.values.any((account) => account.connected),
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

    final day =
        now.toUtc().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    final notices = [
      ...quotaNotices(state.web.readings, state.rules, now),
      for (final service in state.services)
        for (final account in state.accountsFor(service))
          if (state.signInExpired(account))
            QuotaNotice(
              'web-auth/${account.key}/$day',
              '${service.short} sign-in expired',
              'Open QuotaLens to sign in to ${state.accountLabel(account)} again.',
            ),
    ];

    for (final notice in notices.take(15)) {
      // Prefix kept from earlier versions so sent alerts are not repeated.
      final id = 'phone:/${notice.id}';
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

Future<void> runQuotaBackgroundJob() async {
  const jobChannel = MethodChannel('dev.quotalens/job');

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

    final state = saved.copyWith(
      readings: (await repository.history(QuotaRepository.manualDataset))
          .map(manualReading)
          .toList(),
      web: await loadWebUsage(repository),
    );
    if (!state.connected) return;
    await syncLauncher(state);
    await publishQuotaNotifications(state, repository);
  } on Exception {
    retry = true;
  } finally {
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
          ...state.web.readings,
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
