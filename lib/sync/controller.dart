import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'client.dart';
import 'model.dart';
import 'repository.dart';

final quotaRepositoryProvider = Provider<QuotaRepository?>((ref) => null);
final retentionProvider = Provider<int>((ref) => 180);
final companionProvider = NotifierProvider<CompanionController, CompanionView>(
  CompanionController.new,
);

class CompanionVault {
  const CompanionVault([this.storage = const FlutterSecureStorage()]);
  final FlutterSecureStorage storage;
  static const key = 'quotalens.companion.v1';

  Future<CompanionSession?> load() async {
    final value = await storage.read(key: key);
    if (value == null) return null;
    final json = jsonDecode(value) as Map<String, dynamic>;
    return CompanionSession(
      companionBase(json['base'] as String),
      json['token'] as String,
      json['dataset'] as String,
    );
  }

  Future<void> save(CompanionSession session) => storage.write(
    key: key,
    value: jsonEncode({
      'base': session.base.toString(),
      'token': session.token,
      'dataset': session.dataset,
    }),
  );

  Future<void> clear() => storage.delete(key: key);
}

String datasetFor(CompanionSession session) =>
    'remote:${session.base}:${session.dataset}';

class CompanionView {
  const CompanionView({
    this.status = IntegrationState.unconfigured,
    this.address,
    this.dataset,
    this.readings = const [],
    this.lastSync,
    this.lastHeartbeat,
    this.accounts = const {},
    this.message,
    this.retryAt,
  });
  final IntegrationState status;
  final Uri? address;
  final String? dataset;
  final List<QuotaSnapshot> readings;
  final DateTime? lastSync, lastHeartbeat, retryAt;
  final Map<String, String> accounts;
  final String? message;

  CompanionView withState(
    IntegrationState next, {
    String? message,
    DateTime? retryAt,
  }) => CompanionView(
    status: next,
    address: address,
    dataset: dataset,
    readings: readings,
    lastSync: lastSync,
    lastHeartbeat: lastHeartbeat,
    accounts: accounts,
    message: message,
    retryAt: retryAt,
  );

  /// Adds the accounts signed in on this phone to the companion's.
  CompanionView merge(
    Map<String, String> webAccounts,
    List<QuotaSnapshot> webReadings,
    DateTime? webSync,
  ) => CompanionView(
    status: status,
    address: address,
    dataset: dataset,
    readings: [...readings, ...webReadings],
    lastSync: lastSync == null || webSync?.isAfter(lastSync!) == true
        ? webSync
        : lastSync,
    lastHeartbeat: lastHeartbeat,
    accounts: {...accounts, ...webAccounts},
    message: message,
    retryAt: retryAt,
  );

  Iterable<QuotaSnapshot> latest({String? provider, String? account}) {
    final bySeries = <(String, String, String), QuotaSnapshot>{};
    for (final reading in readings) {
      if ((provider != null && reading.providerId != provider) ||
          (account != null && reading.accountId != account)) {
        continue;
      }
      if (bySeries[reading.series]?.capturedAt.isAfter(reading.capturedAt) ==
          true) {
        continue;
      }
      bySeries[reading.series] = reading;
    }
    return bySeries.values;
  }
}

Future<void> synchronizeSnapshots(
  CompanionClient client,
  QuotaRepository repository,
  CompanionSession session, {
  bool Function()? active,
  int retentionDays = 180,
}) async {
  final dataset = datasetFor(session);
  final until = await repository.pauseUntil(dataset);
  if (until != null && until.isAfter(DateTime.now())) {
    throw SyncFailure(
      IntegrationState.rateLimited,
      'Waiting before contacting the companion again.',
      retryAfter: until.difference(DateTime.now()),
    );
  }
  var (cursor, _) = await repository.progress(dataset);
  for (var batch = 0; batch < 20; batch++) {
    if (active?.call() == false) return;
    final page = await client.fetch(session, cursor);
    if (active?.call() == false) return;
    await repository.acceptPage(dataset, page, DateTime.now());
    if (!page.more) {
      await repository.prune(
        dataset,
        DateTime.now().subtract(Duration(days: retentionDays)),
      );
      return;
    }
    cursor = page.cursor;
  }
  throw const SyncFailure(
    IntegrationState.failed,
    'More history is available. Refresh again to continue.',
  );
}

class CompanionController extends Notifier<CompanionView> {
  late final CompanionClient _client;
  static const _vault = CompanionVault();
  CompanionSession? _session;
  Future<void>? _starting, _flight;
  bool _disposed = false;
  bool _changing = false;
  int _failures = 0;
  Timer? _retry;
  Timer? _poll;
  QuotaRepository? get _repository => ref.read(quotaRepositoryProvider);

  @override
  CompanionView build() {
    final transport = http.Client();
    _client = CompanionClient(transport);
    ref.onDispose(() {
      _disposed = true;
      _retry?.cancel();
      _poll?.cancel();
      transport.close();
    });
    return const CompanionView();
  }

  Future<void> start() => _starting ??= _restore();

  Future<void> _restore() async {
    if (_repository == null) return;
    try {
      _session = await _vault.load();
      final session = _session;
      if (session == null || _disposed) return;
      await _cache(session);
      _beginPolling();
      unawaited(refresh());
    } on Exception {
      if (!_disposed) {
        state = state.withState(
          IntegrationState.failed,
          message: 'The saved companion connection could not be opened.',
        );
      }
    }
  }

  void _beginPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(
      const Duration(minutes: 5),
      (_) => unawaited(refresh()),
    );
  }

  Future<void> pair(String url, String code) async {
    await start();
    if (_changing || _disposed || _repository == null) return;
    final base = companionBase(url);
    if (!RegExp(r'^[A-Za-z0-9_-]{16,100}$').hasMatch(code.trim())) {
      throw const FormatException(
        'Enter the one-time pairing code from your server.',
      );
    }
    _changing = true;
    state = state.withState(IntegrationState.connecting);
    try {
      final next = await _client.pair(base, code.trim());
      await _vault.save(next);
      if (_disposed) return;
      final previous = _session;
      _session = next;
      _failures = 0;
      _retry?.cancel();
      _flight = null;
      state = CompanionView(
        address: next.base,
        dataset: next.dataset,
        status: IntegrationState.connecting,
      );
      await _cache(next);
      if (previous != null) unawaited(_revokeBestEffort(previous));
      _beginPolling();
    } on Exception {
      if (!_disposed) {
        state = state.withState(
          IntegrationState.failed,
          message: 'Pairing could not be completed.',
        );
      }
      rethrow;
    } finally {
      _changing = false;
    }
    await refresh();
  }

  Future<bool> disconnect() async {
    await start();
    if (_changing || _disposed) return false;
    _changing = true;
    try {
      final previous = _session;
      await _vault.clear();
      _session = null;
      _retry?.cancel();
      _poll?.cancel();
      if (!_disposed) state = const CompanionView();
      return previous == null || await _revokeBestEffort(previous);
    } finally {
      _changing = false;
    }
  }

  Future<bool> _revokeBestEffort(CompanionSession session) async {
    try {
      await _client.revoke(session);
      return true;
    } on SyncFailure catch (failure) {
      return failure.state == IntegrationState.expired;
    } on Exception {
      return false;
    }
  }

  Future<void> refresh({
    bool requestNew = false,
    String? providerId,
    String? accountId,
  }) {
    if (_disposed ||
        _changing ||
        _session == null ||
        state.retryAt?.isAfter(DateTime.now()) == true ||
        state.status == IntegrationState.expired) {
      return Future.value();
    }
    if (_flight case final existing?) return existing;
    final future = _run(_session!, requestNew ? (providerId, accountId) : null);
    _flight = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_flight, future)) _flight = null;
      }),
    );
    return future;
  }

  Future<void> _run(
    CompanionSession session,
    (String?, String?)? requestNew,
  ) async {
    final repository = _repository!;
    bool active() => !_disposed && identical(session, _session);
    state = state.withState(IntegrationState.syncing);
    try {
      if (requestNew != null) {
        await _client.requestRefresh(
          session,
          providerId: requestNew.$1,
          accountId: requestNew.$2,
        );
      }
      await synchronizeSnapshots(
        _client,
        repository,
        session,
        active: active,
        retentionDays: ref.read(retentionProvider),
      );
      if (!active()) return;
      await _cache(session);
      final status = await _client.status(session);
      if (!active()) return;
      await repository.saveCompanionStatus(datasetFor(session), status);
      if (!active()) return;
      _failures = 0;
      _retry?.cancel();
      state = CompanionView(
        status: IntegrationState.connected,
        address: session.base,
        dataset: session.dataset,
        readings: state.readings,
        lastSync: state.lastSync,
        lastHeartbeat: status.lastHeartbeat,
        accounts: status.connections,
      );
    } on SyncFailure catch (failure) {
      if (!active()) return;
      final retryAt = failure.state == IntegrationState.expired
          ? null
          : DateTime.now().add(
              failure.retryAfter ??
                  Duration(seconds: 15 << _failures.clamp(0, 5)),
            );
      _failures++;
      state = state.withState(
        failure.state,
        message: failure.message,
        retryAt: retryAt,
      );
      if (retryAt != null) {
        _retry?.cancel();
        _retry = Timer(
          retryAt.difference(DateTime.now()),
          () => unawaited(refresh()),
        );
        if (failure.state == IntegrationState.rateLimited) {
          try {
            await repository.savePause(datasetFor(session), retryAt);
          } on Exception {
            // The foreground timer still observes the server's requested pause.
          }
        }
      }
      await _logFailure(repository, session, failure.state);
    } on Exception {
      if (active()) {
        state = state.withState(
          IntegrationState.failed,
          message: 'Could not process companion data.',
        );
        await _logFailure(repository, session, IntegrationState.failed);
      }
    }
  }

  Future<void> _logFailure(
    QuotaRepository repository,
    CompanionSession session,
    IntegrationState status,
  ) async {
    try {
      await repository.logFailure(datasetFor(session), status, DateTime.now());
    } on Exception {
      // Preserve the original synchronization status.
    }
  }

  Future<void> _cache(CompanionSession session) async {
    final repository = _repository!;
    final dataset = datasetFor(session);
    final readings = await repository.history(dataset);
    final (_, lastSync) = await repository.progress(dataset);
    final summary = await repository.cachedCompanionStatus(dataset);
    if (_disposed || !identical(_session, session)) return;
    state = CompanionView(
      address: session.base,
      dataset: session.dataset,
      status: state.status,
      readings: readings,
      lastSync: lastSync,
      lastHeartbeat: summary?.lastHeartbeat,
      accounts: summary?.connections ?? const {},
    );
  }
}
