import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../quota.dart';
import 'controller.dart';
import 'model.dart';
import 'repository.dart';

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
    return {
      account: org.uuid, label: org.name, plan: org.rate_limit_tier,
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

Future<String> readUsageHeadless(QuotaService service) async {
  final loaded = Completer<void>();
  final controller = WebViewController();
  await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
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

final webReaderProvider = Provider<Future<String> Function(QuotaService)>(
  (ref) => readUsageHeadless,
);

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

  final captured = now.toUtc();
  final account = text(root['account'])?.replaceAll('/', '-') ?? 'phone';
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
        plan: _planName(text(root['plan'])),
        usedPercent: spent,
        remainingPercent: 100 - spent,
        windowSeconds: seconds,
        capturedAt: captured,
        resetsAt: reset?.toUtc(),
      ),
    );
  }

  final usage = root['usage'];
  if (usage is Map<String, dynamic>) {
    service == QuotaService.claude
        ? _claude(usage, add)
        : _chatgpt(usage, captured, add);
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

  /// `provider/account` to `connected` or `authExpired`, as for the companion.
  final Map<String, String> accounts;
  final List<QuotaSnapshot> readings;
  final DateTime? lastSync;
  final Map<QuotaService, String> messages;
}

Future<WebUsageView> loadWebUsage(
  QuotaRepository repository, [
  Map<QuotaService, String> messages = const {},
]) async {
  final accounts =
      (await repository.cachedCompanionStatus(webDataset))?.connections ??
      const <String, String>{};
  return WebUsageView(
    accounts: accounts,
    // History of a signed-out account stays stored but is not shown.
    readings: (await repository.history(webDataset))
        .where((item) => accounts.containsKey(item.accountKey))
        .toList(),
    lastSync: (await repository.progress(webDataset)).$2,
    messages: messages,
  );
}

Future<void> saveWebUsage(
  QuotaRepository repository,
  QuotaService service,
  List<QuotaSnapshot> snapshots,
  int retentionDays,
) async {
  final now = DateTime.now();
  await repository.acceptPage(
    webDataset,
    SnapshotPage(snapshots, 0, false),
    now,
  );
  await _setAccount(
    repository,
    service,
    snapshots.first.accountKey,
    'connected',
  );
  await repository.prune(
    webDataset,
    now.subtract(Duration(days: retentionDays)),
  );
}

Future<void> _setAccount(
  QuotaRepository repository,
  QuotaService service,
  String key,
  String status,
) async {
  final saved = await repository.cachedCompanionStatus(webDataset);
  await repository.saveCompanionStatus(
    webDataset,
    CompanionStatus(null, {
      for (final entry in (saved?.connections ?? const {}).entries)
        if (!entry.key.startsWith('${service.name}/')) entry.key: entry.value,
      key: status,
    }),
  );
}

/// Reads every signed-in service. Expired sign-ins are retried only by [force].
Future<Map<QuotaService, String>> refreshWebUsage(
  QuotaRepository repository,
  Future<String> Function(QuotaService) read, {
  required int retentionDays,
  bool force = false,
}) async {
  final messages = <QuotaService, String>{};
  final saved = await repository.cachedCompanionStatus(webDataset);
  for (final MapEntry(:key, :value)
      in (saved?.connections ?? const {}).entries) {
    final service = webHosts.keys
        .where((item) => key.startsWith('${item.name}/'))
        .firstOrNull;
    if (service == null || (value == 'authExpired' && !force)) continue;
    // A sign-out during a slow read must not bring the account back.
    Future<bool> current() async =>
        (await repository.cachedCompanionStatus(webDataset))?.connections
            .containsKey(key) ==
        true;
    try {
      final snapshots = parseWebUsage(
        service,
        await read(service),
        DateTime.now(),
      );
      if (await current()) {
        await saveWebUsage(repository, service, snapshots, retentionDays);
      }
    } on WebUsageFailure catch (failure) {
      messages[service] = failure.message;
      if (failure.signedOut && await current()) {
        await _setAccount(repository, service, key, 'authExpired');
      }
    } on Exception catch (error) {
      debugPrint('Usage read failed: ${error.runtimeType}');
      messages[service] = 'Could not read the usage page.';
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

  /// Stores the first reading after sign-in and makes the account active.
  Future<void> connect(QuotaService service, String raw) async {
    final repository = ref.read(quotaRepositoryProvider);
    if (repository == null) {
      throw const WebUsageFailure('Quota storage is unavailable.');
    }
    final snapshots = parseWebUsage(service, raw, DateTime.now());
    await saveWebUsage(
      repository,
      service,
      snapshots,
      ref.read(retentionProvider),
    );
    state = await loadWebUsage(repository);
    final tracker = ref.read(trackerProvider);
    await ref
        .read(trackerProvider.notifier)
        .update(
          tracker.copyWith(
            sample: false,
            services: {...tracker.services, service}.toList(),
            selectedAccounts: {
              ...tracker.selectedAccounts,
              service.name: snapshots.first.accountId,
            },
          ),
        );
  }

  // The cookie API clears every site at once, so sign-out covers all services.
  Future<void> signOut() async {
    await WebViewCookieManager().clearCookies();
    await WebViewController().clearLocalStorage();
    final repository = ref.read(quotaRepositoryProvider);
    if (repository == null) return;
    await repository.saveCompanionStatus(
      webDataset,
      const CompanionStatus(null, {}),
    );
    state = await loadWebUsage(repository);
  }
}
