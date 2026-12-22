import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import 'model.dart';

final quotaRepositoryProvider = Provider<QuotaRepository?>((ref) => null);
final retentionProvider = Provider<int>((ref) => 180);

class QuotaRepository {
  QuotaRepository(this._db);
  final Database _db;
  static const manualDataset = 'local:manual';

  static Future<QuotaRepository> open() async {
    final path = await getDatabasesPath();
    final database = await openDatabase(
      '$path/quotalens.db',
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
        CREATE TABLE snapshots (
          dataset TEXT NOT NULL, id TEXT NOT NULL, provider TEXT NOT NULL,
          account TEXT NOT NULL, bucket TEXT NOT NULL, captured INTEGER NOT NULL,
          payload TEXT NOT NULL, PRIMARY KEY (dataset, id)
        )
      ''');
        await db.execute(
          'CREATE INDEX snapshot_time ON snapshots(dataset, provider, account, bucket, captured DESC)',
        );
        await db.execute(
          'CREATE INDEX dataset_time ON snapshots(dataset, captured DESC)',
        );
        await db.execute(
          'CREATE TABLE sync_state (dataset TEXT PRIMARY KEY, cursor INTEGER NOT NULL, last_success TEXT)',
        );
        await db.execute(
          'CREATE TABLE local_metadata (name TEXT PRIMARY KEY, value TEXT NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE notification_events (id TEXT PRIMARY KEY, created INTEGER NOT NULL)',
        );
        await db.execute(
          'CREATE TABLE sync_log (dataset TEXT NOT NULL, event_time INTEGER NOT NULL, status TEXT NOT NULL)',
        );
      },
    );
    return QuotaRepository(database);
  }

  Future<void> migrateManual(List<QuotaSnapshot> readings) => _db.transaction((
    tx,
  ) async {
    final imported = await tx.query(
      'local_metadata',
      where: 'name = ?',
      whereArgs: ['legacy_import'],
    );
    if (imported.isNotEmpty) return;
    for (final reading in readings) {
      await _insert(tx, manualDataset, reading);
    }
    await tx.insert('local_metadata', {'name': 'legacy_import', 'value': '1'});
  });

  Future<void> saveManual(QuotaSnapshot reading) async =>
      _insert(_db, manualDataset, reading);

  Future<List<QuotaSnapshot>> history(
    String dataset, {
    DateTime? from,
    DateTime? until,
  }) async {
    final rows = await _db.query(
      'snapshots',
      columns: ['payload'],
      where:
          'dataset = ?${from == null ? '' : ' AND captured >= ?'}${until == null ? '' : ' AND captured < ?'}',
      whereArgs: [
        dataset,
        if (from != null) from.millisecondsSinceEpoch,
        if (until != null) until.millisecondsSinceEpoch,
      ],
      orderBy: 'captured ASC, rowid ASC',
    );
    return rows
        .map(
          (row) => QuotaSnapshot.fromJson(
            jsonDecode(row['payload'] as String) as Map<String, dynamic>,
          ),
        )
        .toList();
  }

  Future<DateTime?> lastSync(String dataset) async {
    final rows = await _db.query(
      'sync_state',
      where: 'dataset = ?',
      whereArgs: [dataset],
      limit: 1,
    );
    return DateTime.tryParse(
      rows.firstOrNull?['last_success'] as String? ?? '',
    );
  }

  /// Signed-in accounts by `provider/account`.
  Future<Map<String, WebAccount>> accounts(String dataset) =>
      _accounts(_db, dataset);

  /// Runs in a transaction: the background job may update accounts too.
  Future<void> updateAccounts(
    String dataset,
    void Function(Map<String, WebAccount> accounts) change,
  ) => _db.transaction((tx) async {
    final accounts = await _accounts(tx, dataset);
    change(accounts);
    await tx.insert('local_metadata', {
      'name': 'status:$dataset',
      'value': jsonEncode({
        'accounts': {
          for (final MapEntry(:key, :value) in accounts.entries)
            key: value.connected ? 'connected' : 'authExpired',
        },
        'profiles': {
          for (final MapEntry(:key, :value) in accounts.entries)
            key: ?value.profile,
        },
        'servers': {
          for (final MapEntry(:key, :value) in accounts.entries)
            key: ?value.server,
        },
      }),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  static Future<Map<String, WebAccount>> _accounts(
    DatabaseExecutor db,
    String dataset,
  ) async {
    final rows = await db.query(
      'local_metadata',
      where: 'name = ?',
      whereArgs: ['status:$dataset'],
      limit: 1,
    );
    final value = rows.firstOrNull?['value'] as String?;
    if (value == null) return {};
    final json = jsonDecode(value) as Map<String, dynamic>;
    // Sign-ins saved before multi-account support have no profiles.
    final profiles = json['profiles'] as Map<String, dynamic>? ?? const {};
    final servers = json['servers'] as Map<String, dynamic>? ?? const {};
    return {
      for (final entry
          in (json['accounts'] as Map<String, dynamic>? ?? const {}).entries)
        entry.key: WebAccount(
          connected: entry.value == 'connected',
          profile: profiles[entry.key] as String?,
          server: servers[entry.key] as String?,
        ),
    };
  }

  Future<void> saveReadings(
    String dataset,
    List<QuotaSnapshot> snapshots,
    DateTime checkedAt,
  ) => _db.transaction((tx) async {
    for (final snapshot in snapshots) {
      await _insert(tx, dataset, snapshot);
    }
    await tx.insert('sync_state', {
      'dataset': dataset,
      'cursor': 0,
      'last_success': checkedAt.toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  Future<void> prune(String dataset, DateTime before) async {
    await _db.delete(
      'snapshots',
      where: '''dataset = ? AND captured < ? AND EXISTS (
        SELECT 1 FROM snapshots newer WHERE newer.dataset = snapshots.dataset
        AND newer.provider = snapshots.provider AND newer.account = snapshots.account
        AND newer.bucket = snapshots.bucket AND newer.captured > snapshots.captured
      )''',
      whereArgs: [dataset, before.millisecondsSinceEpoch],
    );
  }

  Future<bool> claimNotification(String id, DateTime now) =>
      _db.transaction((tx) async {
        await tx.delete(
          'notification_events',
          where: 'created < ?',
          whereArgs: [
            now.subtract(const Duration(days: 30)).millisecondsSinceEpoch,
          ],
        );
        if ((await tx.query(
          'notification_events',
          where: 'id = ?',
          whereArgs: [id],
        )).isNotEmpty) {
          return false;
        }
        await tx.insert('notification_events', {
          'id': id,
          'created': now.millisecondsSinceEpoch,
        });
        return true;
      });

  static Future<void> _insert(
    DatabaseExecutor db,
    String dataset,
    QuotaSnapshot snapshot,
  ) async {
    await db.insert('snapshots', {
      'dataset': dataset,
      'id': snapshot.id,
      'provider': snapshot.providerId,
      'account': snapshot.accountId,
      'bucket': snapshot.bucketId,
      'captured': snapshot.capturedAt.millisecondsSinceEpoch,
      'payload': jsonEncode(snapshot.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }
}
