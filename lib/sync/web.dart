import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../platform.dart';
import '../quota.dart';
import 'model.dart';
import 'repository.dart';
import 'server.dart';

const webDataset = 'web:phone';

/// Services whose usage can be read after signing in on their own website.
const webHosts = {
  QuotaService.claude: 'claude.ai',
  QuotaService.chatgpt: 'chatgpt.com',
};

/// The two endpoints are the ones the sites use themselves. They are
/// undocumented, so any shape change must surface as an error, not as 0%.
const _scripts = {
  QuotaService.claude: r'''
    const orgs = await get('/api/organizations');
    const org = orgs.find(o => (o.capabilities || []).includes('chat')) || orgs[0];
    if (!org) throw new Error('auth');
    let me = {};
    try { me = await get('/api/account'); } catch (_) {}
    return {
      account: org.uuid, label: me.email_address || org.name, plan: org.rate_limit_tier,
      usage: await get('/api/organizations/' + org.uuid + '/usage'),
    };
  ''',
  QuotaService.chatgpt: r'''
    const session = await get('/api/auth/session');
    if (!session.accessToken) throw new Error('auth');
    const usage = await get('/backend-api/wham/usage',
      {Authorization: 'Bearer ' + session.accessToken});
    return {
      account: (session.account || {}).id, label: (session.user || {}).email,
      plan: usage.plan_type, usage: {rate_limit: usage.rate_limit},
    };
  ''',
};

class WebUsageFailure implements Exception {
  const WebUsageFailure(this.message, {this.signedOut = false});
  final String message;
  final bool signedOut;
}

/// Runs the usage request inside the provider's page. The session stays in the
/// WebView: only the usage numbers and an account label come back.
Future<String> readUsagePage(
  WebViewController controller,
  QuotaService service,
) async {
  final origin = 'https://${webHosts[service]}';
  await controller.runJavaScript('''
    if (location.origin === '$origin') {
      window.__quotalens = null;
      (async () => {
        const get = async (path, headers) => {
          const r = await fetch(path, {credentials: 'include', headers: headers || {}, signal: AbortSignal.timeout(15000)});
          if (r.status === 403 && r.headers.get('cf-mitigated')) throw new Error('blocked');
          if (r.status === 401 || r.status === 403) throw new Error('auth');
          if (!r.ok) throw new Error('HTTP ' + r.status);
          return r.json();
        };
        ${_scripts[service]}
      })().then(
        value => { window.__quotalens = JSON.stringify(value); },
        error => { window.__quotalens = JSON.stringify({error: String(error && error.message || error)}); });
    }
  ''');
  final deadline = DateTime.now().add(const Duration(seconds: 50));
  while (DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    // Polling a variable avoids a native bridge that every frame could call.
    final result = await controller.runJavaScriptReturningResult(
      "location.origin === '$origin' ? (window.__quotalens || '') : '{\"error\":\"auth\"}'",
    );
    final value = jsonDecode(result as String);
    if (value is String && value.isNotEmpty) return value;
  }
  throw const WebUsageFailure('The site did not respond in time.');
}

/// Opens a WebView on one account's own cookies and storage.
Future<WebViewController> openWebProfile(String? profile) async {
  final controller = WebViewController();
  if (profile != null) {
    final view =
        (controller.platform as AndroidWebViewController).webViewIdentifier;
    // Reading another account's session would record the wrong quota.
    if (await launcherChannel.invokeMethod<bool>('useProfile', {
          'view': view,
          'profile': profile,
        }) !=
        true) {
      throw const WebUsageFailure('This account could not be opened.');
    }
  }
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
  return controller;
}

/// Null when the device's WebView supports only one shared session.
Future<String?> newWebProfile() async {
  try {
    return await launcherChannel.invokeMethod<bool>('profilesSupported') == true
        ? 'account-${DateTime.now().microsecondsSinceEpoch}'
        : null;
  } on MissingPluginException {
    return null;
  }
}

Future<String> readUsageHeadless(QuotaService service, String? profile) async {
  final loaded = Completer<void>();
  final controller = await openWebProfile(profile);
  await controller.setNavigationDelegate(
    NavigationDelegate(
      onPageFinished: (_) {
        if (!loaded.isCompleted) loaded.complete();
      },
      onWebResourceError: (error) {
        if (error.isForMainFrame == true && !loaded.isCompleted) {
          loaded.completeError(
            const WebUsageFailure('The site could not be reached.'),
          );
        }
      },
    ),
  );
  try {
    await controller.loadRequest(Uri.https(webHosts[service]!));
    await loaded.future.timeout(
      const Duration(seconds: 25),
      onTimeout: () =>
          throw const WebUsageFailure('The site did not respond in time.'),
    );
    return await readUsagePage(controller, service);
  } finally {
    // Stops the site's own scripts; WebViewController has no dispose().
    await controller.loadRequest(Uri.parse('about:blank'));
  }
}

typedef UsageReader = Future<String> Function(QuotaService, WebAccount account);

Future<String> readUsage(QuotaService service, WebAccount account) =>
    account.server == null
    ? readUsageHeadless(service, account.profile)
    : readServer(Uri.parse(account.server!));

final webReaderProvider = Provider<UsageReader>((ref) => readUsage);

List<QuotaSnapshot> parseWebUsage(
  QuotaService service,
  String raw,
  DateTime now,
) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw const WebUsageFailure('The site sent an unexpected answer.');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const WebUsageFailure('The site sent an unexpected answer.');
  }
  final Map<String, dynamic> root = decoded;
  switch (root['error']) {
    case null:
      break;
    case 'auth':
      throw const WebUsageFailure('Sign in to continue.', signedOut: true);
    case 'blocked':
      throw const WebUsageFailure(
        'The site wants to check that you are human. Sign in again to complete the check.',
      );
    default:
      throw const WebUsageFailure('The site returned an error. Try again.');
  }
  String? text(Object? value) {
    if (value is! String) return null;
    final clean = value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '').trim();
    return clean.isEmpty || clean.length > 200 ? null : clean;
  }

  final usage = root['usage'];
  final captured = service == QuotaService.antigravity
      ? _savedAt(usage, now)
      : now.toUtc();
  final account = (text(root['account']) ?? text(root['label']) ?? 'phone')
      .replaceAll('/', '-');
  final rows = <QuotaSnapshot>[];
  void add(
    String bucket,
    String label,
    num used,
    int seconds,
    DateTime? reset,
  ) {
    final spent = used.clamp(0, 100);
    rows.add(
      QuotaSnapshot(
        id: 'web-${service.name}-$account-$bucket-${captured.microsecondsSinceEpoch}',
        providerId: service.name,
        accountId: account,
        accountLabel: text(root['label']),
        bucketId: bucket,
        label: label,
        kind: QuotaKind.subscription,
        source: QuotaSource.web,
        plan: _planName(
          text(
            root['plan'] ??
                (usage is Map<String, dynamic> ? usage['plan'] : null),
          ),
        ),
        usedPercent: spent,
        remainingPercent: 100 - spent,
        windowSeconds: seconds,
        capturedAt: captured,
        resetsAt: reset?.toUtc(),
      ),
    );
  }

  if (usage is Map<String, dynamic>) {
    switch (service) {
      case QuotaService.claude:
        _claude(usage, add);
      case QuotaService.chatgpt:
        _chatgpt(usage, captured, add);
      case QuotaService.antigravity:
        _antigravity(usage, add);
    }
  }
  if (rows.isEmpty) {
    throw const WebUsageFailure(
      'The site sent no quota data. This plan may not have usage limits.',
    );
  }
  return rows;
}

typedef _Add = void Function(String, String, num, int, DateTime?);

const _claudeWindows = {
  'five_hour': ('5-hour window', 18000),
  'seven_day': ('7-day window', 604800),
};

void _claude(Map<String, dynamic> usage, _Add add) {
  DateTime? reset(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
  var found = false;
  // Newer answers list every limit, including per-model ones.
  if (usage['limits'] case final List<dynamic> limits) {
    for (final item in limits.whereType<Map<String, dynamic>>()) {
      final base = switch (item['group'] ?? item['kind']) {
        'session' => 'five_hour',
        'weekly' => 'seven_day',
        _ => null,
      };
      final used = item['percent'];
      if (base == null || used is! num) continue;
      final (label, seconds) = _claudeWindows[base]!;
      final model = switch (item['scope']) {
        {'model': {'display_name': final String name}} => name,
        {'surface': {'display_name': final String name}} => name,
        _ => null,
      };
      final suffix = model?.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_');
      add(
        suffix == null ? base : '${base}_$suffix',
        model == null ? label : '$model · $label',
        used,
        seconds,
        reset(item['resets_at']),
      );
      found = true;
    }
  }
  if (found) return;
  for (final MapEntry(:key, :value) in usage.entries) {
    if (value is! Map<String, dynamic>) continue;
    final used = value['utilization'];
    final base = _claudeWindows.keys
        .where((name) => key == name || key.startsWith('${name}_'))
        .firstOrNull;
    if (used is! num || base == null) continue;
    final (label, seconds) = _claudeWindows[base]!;
    final model = key
        .substring(base.length)
        .split('_')
        .where((word) => word.isNotEmpty)
        .map((word) => word[0].toUpperCase() + word.substring(1))
        .join(' ');
    add(
      key,
      model.isEmpty ? label : '$model · $label',
      used,
      seconds,
      reset(value['resets_at']),
    );
  }
}

void _chatgpt(Map<String, dynamic> usage, DateTime now, _Add add) {
  final limits = usage['rate_limit'];
  if (limits is! Map<String, dynamic>) return;
  final windows = [
    for (final (key, fallback) in [
      ('primary_window', 18000),
      ('secondary_window', 604800),
    ])
      if (limits[key] case {'used_percent': final num used} && final Map window)
        (
          used,
          switch (window['limit_window_seconds']) {
            final num seconds when seconds >= 1 => seconds.toInt(),
            _ => fallback,
          },
          switch (window) {
            {'reset_at': final num at} => DateTime.fromMillisecondsSinceEpoch(
              (at * 1000).round(),
              isUtc: true,
            ),
            {'reset_after_seconds': final num after} => now.add(
              Duration(seconds: after.round()),
            ),
            _ => null,
          },
        ),
  ];
  if (windows.isEmpty) return;
  // The site can report less than 100% used while access is already refused.
  final refused = limits['limit_reached'] == true || limits['allowed'] == false;
  final highest = windows.reduce((a, b) => b.$1 > a.$1 ? b : a);
  for (final window in windows) {
    final (used, seconds, reset) = window;
    final label = seconds % 86400 == 0
        ? '${seconds ~/ 86400}-day window'
        : seconds >= 3600
        ? '${seconds ~/ 3600}-hour window'
        : '${seconds ~/ 60}-minute window';
    add(
      'window_$seconds',
      label,
      refused && identical(window, highest) ? 100 : used,
      seconds,
      reset,
    );
  }
}

/// A server repeats its last reading, so the reading keeps its own time.
DateTime _savedAt(Object? usage, DateTime now) {
  final saved = usage is Map<String, dynamic> && usage['capturedAt'] is String
      ? DateTime.tryParse(usage['capturedAt'] as String)
      : null;
  if (saved == null) {
    throw const WebUsageFailure('The server sent an unexpected answer.');
  }
  return (saved.isAfter(now) ? now : saved).toUtc();
}

void _antigravity(Map<String, dynamic> usage, _Add add) {
  final buckets = usage['buckets'];
  if (buckets is! Map<String, dynamic>) return;
  for (final MapEntry(:key, :value) in buckets.entries) {
    if (value is! Map<String, dynamic>) continue;
    final left = value['remaining'];
    final (label, seconds) = switch (key.split('-').last) {
      '5h' => _claudeWindows['five_hour']!,
      'weekly' => _claudeWindows['seven_day']!,
      _ => ('', 0),
    };
    if (left is! num || seconds == 0) continue;
    final gemini = key.startsWith('gemini-');
    add(
      // The summary shows the first bucket of each window: Gemini, not "3p".
      gemini ? key : 'other-$key',
      '${gemini
          ? 'Gemini'
          : key.startsWith('3p-')
          ? 'Claude and GPT'
          : key.substring(0, key.lastIndexOf('-'))} · $label',
      100 - left * 100,
      seconds,
      DateTime.tryParse('${value['resetsAt']}'),
    );
  }
}

String? _planName(String? raw) {
  if (raw == null) return null;
  final value = raw.toLowerCase();
  if (value.contains('max')) {
    return value.contains('20x')
        ? 'Max 20x'
        : value.contains('5x')
        ? 'Max 5x'
        : 'Max';
  }
  for (final name in ['Pro', 'Plus', 'Team', 'Enterprise', 'Free']) {
    if (value.contains(name.toLowerCase())) return name;
  }
  return null;
}

class WebUsageView {
  const WebUsageView({
    this.accounts = const {},
    this.readings = const [],
    this.lastSync,
    this.messages = const {},
  });

  /// Signed-in accounts by `provider/account`.
  final Map<String, WebAccount> accounts;
  final List<QuotaSnapshot> readings;
  final DateTime? lastSync;

  /// Last read problem by `provider/account`.
  final Map<String, String> messages;

  Iterable<QuotaSnapshot> latest([String? accountKey]) {
    final bySeries = <(String, String, String), QuotaSnapshot>{};
    for (final reading in readings) {
      if (accountKey != null && reading.accountKey != accountKey) continue;
      if (bySeries[reading.series]?.capturedAt.isAfter(reading.capturedAt) ==
          true) {
        continue;
      }
      bySeries[reading.series] = reading;
    }
    return bySeries.values;
  }
}

Future<WebUsageView> loadWebUsage(
  QuotaRepository repository, [
  Map<String, String> messages = const {},
]) async {
  final accounts = await repository.accounts(webDataset);
  return WebUsageView(
    accounts: accounts,
    // History of a signed-out account stays stored but is not shown.
    readings: (await repository.history(webDataset))
        .where((item) => accounts.containsKey(item.accountKey))
        .toList(),
    lastSync: await repository.lastSync(webDataset),
    messages: messages,
  );
}

/// Records which account [profile] is signed in to. A session holds one
/// account per service, and an account keeps only its newest session.
void linkAccount(
  Map<String, WebAccount> accounts,
  QuotaService service,
  String key,
  String? profile, [
  String? server,
]) {
  accounts
    ..removeWhere(
      (other, value) =>
          other != key &&
          other.startsWith('${service.name}/') &&
          value.profile == profile &&
          value.server == server,
    )
    ..[key] = WebAccount(profile: profile, server: server);
}

Future<void> saveWebUsage(
  QuotaRepository repository,
  QuotaService service,
  List<QuotaSnapshot> snapshots,
  int retentionDays,
  String? profile, [
  String? server,
]) async {
  final now = DateTime.now();
  await repository.saveReadings(webDataset, snapshots, now);
  await repository.updateAccounts(
    webDataset,
    (accounts) => linkAccount(
      accounts,
      service,
      snapshots.first.accountKey,
      profile,
      server,
    ),
  );
  await repository.prune(
    webDataset,
    now.subtract(Duration(days: retentionDays)),
  );
}

/// Reads every signed-in account. Expired sign-ins are retried only by [force].
Future<Map<String, String>> refreshWebUsage(
  QuotaRepository repository,
  UsageReader read, {
  required int retentionDays,
  bool force = false,
}) async {
  final messages = <String, String>{};
  final saved = await repository.accounts(webDataset);
  for (final MapEntry(:key, value: account) in saved.entries) {
    final service = QuotaService.values
        .where((item) => key.startsWith('${item.name}/'))
        .firstOrNull;
    if (service == null || (!account.connected && !force)) continue;
    // A sign-out or new sign-in during a slow read must win.
    Future<bool> current() async {
      final now = (await repository.accounts(webDataset))[key];
      return now != null &&
          now.profile == account.profile &&
          now.server == account.server;
    }

    try {
      final snapshots = parseWebUsage(
        service,
        await read(service, account),
        DateTime.now(),
      );
      if (await current()) {
        await saveWebUsage(
          repository,
          service,
          snapshots,
          retentionDays,
          account.profile,
          account.server,
        );
      }
    } on WebUsageFailure catch (failure) {
      messages[key] = failure.message;
      if (failure.signedOut && await current()) {
        await repository.updateAccounts(
          webDataset,
          (accounts) => accounts[key] = WebAccount(
            connected: false,
            profile: account.profile,
            server: account.server,
          ),
        );
      }
    } on Exception catch (error) {
      debugPrint('Usage read failed: ${error.runtimeType}');
      messages[key] = 'Could not read the usage page.';
    }
  }
  return messages;
}

final webUsageProvider = NotifierProvider<WebUsageController, WebUsageView>(
  WebUsageController.new,
);

class WebUsageController extends Notifier<WebUsageView> {
  Future<void>? _flight;
  DateTime? _lastAttempt;

  @override
  WebUsageView build() => const WebUsageView();

  Future<void> start() async {
    final repository = ref.read(quotaRepositoryProvider);
    if (repository == null) return;
    state = await loadWebUsage(repository);
    try {
      // Android cannot delete a session that was open since the last launch.
      await launcherChannel.invokeMethod<void>('pruneProfiles', [
        for (final account in state.accounts.values) ?account.profile,
      ]);
    } on Exception {
      // Unused sessions are already empty; retried at the next launch.
    }
    await refresh();
  }

  Future<void> refresh({bool force = false}) {
    final recent =
        _lastAttempt != null &&
        DateTime.now().difference(_lastAttempt!) < const Duration(minutes: 5);
    if (!force && recent) return Future.value();
    return _flight ??= _refresh(force).whenComplete(() => _flight = null);
  }

  Future<void> _refresh(bool force) async {
    final repository = ref.read(quotaRepositoryProvider);
    if (repository == null || state.accounts.isEmpty) return;
    _lastAttempt = DateTime.now();
    final messages = await refreshWebUsage(
      repository,
      ref.read(webReaderProvider),
      retentionDays: ref.read(retentionProvider),
      force: force,
    );
    if (ref.mounted) state = await loadWebUsage(repository, messages);
  }

  /// Stores the first reading after sign-in and starts tracking the account.
  Future<void> connect(
    QuotaService service,
    String raw,
    String? profile, [
    String? server,
  ]) async {
    final repository = ref.read(quotaRepositoryProvider);
    if (repository == null) {
      throw const WebUsageFailure('Quota storage is unavailable.');
    }
    final snapshots = parseWebUsage(service, raw, DateTime.now());
    final previous = state.accounts[snapshots.first.accountKey];
    await saveWebUsage(
      repository,
      service,
      snapshots,
      ref.read(retentionProvider),
      profile,
      server,
    );
    if (previous?.profile case final old? when old != profile) {
      await _clearSession(old);
    }
    state = await loadWebUsage(repository);
    final tracker = ref.read(trackerProvider);
    await ref
        .read(trackerProvider.notifier)
        .update(
          tracker.copyWith(
            sample: false,
            services: {...tracker.services, service}.toList(),
          ),
        );
  }

  /// Accounts that [signOut] of [key] ends: all that share its session.
  Set<String> sharing(String key) {
    final account = state.accounts[key];
    return account?.profile != null || account?.server != null
        ? {key}
        : {
            for (final MapEntry(:key, :value) in state.accounts.entries)
              if (value.profile == null && value.server == null) key,
          };
  }

  Future<void> signOut(String key) async {
    final repository = ref.read(quotaRepositoryProvider);
    if (repository == null) return;
    final ended = sharing(key);
    final account = state.accounts[key];
    if (account?.server == null) await _clearSession(account?.profile);
    await repository.updateAccounts(
      webDataset,
      (accounts) => accounts.removeWhere((key, _) => ended.contains(key)),
    );
    state = await loadWebUsage(repository);
  }

  Future<void> _clearSession(String? profile) =>
      launcherChannel.invokeMethod<void>('clearProfile', profile);
}
