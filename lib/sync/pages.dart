import 'package:flutter/material.dart' hide Badge;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../design.dart';
import '../quota.dart';
import 'client.dart';
import 'controller.dart';
import 'model.dart';
import 'repository.dart';
import 'web.dart';

String integrationLabel(IntegrationState state) => switch (state) {
  IntegrationState.unconfigured => 'Optional · Not paired',
  IntegrationState.connecting => 'Pairing',
  IntegrationState.syncing => 'Synchronizing',
  IntegrationState.connected => 'Paired',
  IntegrationState.offline => 'Offline',
  IntegrationState.expired => 'Pairing expired',
  IntegrationState.rateLimited => 'Rate limited',
  IntegrationState.failed => 'Sync failed',
};

class CompanionPage extends ConsumerStatefulWidget {
  const CompanionPage({super.key});

  @override
  ConsumerState<CompanionPage> createState() => _CompanionPageState();
}

class _CompanionPageState extends ConsumerState<CompanionPage> {
  final address = TextEditingController();
  final code = TextEditingController();

  @override
  void dispose() {
    address.dispose();
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connection = ref.watch(companionProvider);
    final controller = ref.read(companionProvider.notifier);
    final enabled = ref.watch(quotaRepositoryProvider) != null;
    final preferences = ref.watch(trackerProvider);
    final busy =
        connection.status == IntegrationState.connecting ||
        connection.status == IntegrationState.syncing;
    final now = ref.watch(clockProvider).value ?? DateTime.now();
    final heartbeat = connection.lastHeartbeat;
    final recent =
        heartbeat != null &&
        now.difference(heartbeat) < const Duration(minutes: 4);
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            QuotaHeader(
              'Desktop companion',
              integrationLabel(connection.status),
              leading: RoundAction(
                Icons.arrow_back,
                'Back',
                () => context.pop(),
                asset: 'back',
              ),
            ),
            Expanded(
              child: PageList(
                children: [
                  if (!enabled)
                    const Panel(
                      child: Text(
                        'Quota storage is unavailable. Restart the app to try again.',
                      ),
                    ),
                  if (connection.address != null)
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            connection.address!.host,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            connection.lastSync == null
                                ? 'No successful synchronization yet'
                                : 'Checked ${age(connection.lastSync!, now).toLowerCase()}',
                          ),
                          Text(
                            heartbeat == null
                                ? 'No collector heartbeat received'
                                : 'Collector ${recent ? 'online' : 'stale'} · ${age(heartbeat, now).toLowerCase()}',
                          ),
                          if (connection.message != null)
                            Text(connection.message!),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.tonal(
                                onPressed: busy
                                    ? null
                                    : () =>
                                          controller.refresh(requestNew: true),
                                child: const Text('Refresh all'),
                              ),
                              OutlinedButton(
                                onPressed: busy
                                    ? null
                                    : () async {
                                        try {
                                          final revoked = await controller
                                              .disconnect();
                                          if (!revoked && context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'Disconnected locally. Revoke the old device on the server when it is reachable.',
                                                    ),
                                                  ),
                                                );
                                          }
                                        } on Exception {
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                                  const SnackBar(
                                                    content: Text(
                                                      'Could not remove the saved pairing.',
                                                    ),
                                                  ),
                                                );
                                          }
                                        }
                                      },
                                child: const Text('Disconnect'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  if (connection.accounts.isNotEmpty)
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Discovered accounts',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          for (final entry in connection.accounts.entries)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(entry.key.split('/').last),
                              subtitle: Text(
                                quotaProviders[entry.key.split('/').first]
                                        ?.name ??
                                    'Provider',
                              ),
                              trailing: Text(switch (entry.value) {
                                'authExpired' => 'Sign-in required',
                                'connected' => 'Connected',
                                'waiting' => 'Awaiting activity',
                                'failed' || 'unavailable' => 'Unavailable',
                                _ => 'Unknown',
                              }),
                            ),
                        ],
                      ),
                    ),
                  if (enabled)
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            connection.address == null
                                ? 'Pair a companion'
                                : 'Pair again',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Enter your server address and one-time mobile pairing code. Provider sign-in stays on the collector.',
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: address,
                            keyboardType: TextInputType.url,
                            decoration: const InputDecoration(
                              labelText: 'Server HTTPS address',
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: code,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Pairing code',
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: busy
                                ? null
                                : () async {
                                    try {
                                      await controller.pair(
                                        address.text,
                                        code.text,
                                      );
                                      if (mounted) code.clear();
                                    } on FormatException catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              SnackBar(
                                                content: Text(error.message),
                                              ),
                                            );
                                      }
                                    } on SyncFailure catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              SnackBar(
                                                content: Text(error.message),
                                              ),
                                            );
                                      }
                                    } on Exception {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text('Pairing failed.'),
                                          ),
                                        );
                                      }
                                    }
                                  },
                            child: const Text('Pair'),
                          ),
                        ],
                      ),
                    ),
                  if (enabled)
                    Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cache and background sync',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Background interval'),
                            trailing: DropdownButton<int>(
                              value: preferences.backgroundMinutes,
                              items:
                                  {
                                        15,
                                        30,
                                        60,
                                        240,
                                        preferences.backgroundMinutes,
                                      }
                                      .map(
                                        (minutes) => DropdownMenuItem(
                                          value: minutes,
                                          child: Text('$minutes min'),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (minutes) {
                                if (minutes != null) {
                                  ref
                                      .read(trackerProvider.notifier)
                                      .update(
                                        preferences.copyWith(
                                          backgroundMinutes: minutes,
                                        ),
                                      );
                                }
                              },
                            ),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Synced history retention'),
                            trailing: DropdownButton<int>(
                              value: preferences.retentionDays,
                              items:
                                  {90, 180, 365, 730, preferences.retentionDays}
                                      .map(
                                        (days) => DropdownMenuItem(
                                          value: days,
                                          child: Text('$days days'),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (days) {
                                if (days != null) {
                                  ref
                                      .read(trackerProvider.notifier)
                                      .update(
                                        preferences.copyWith(
                                          retentionDays: days,
                                        ),
                                      );
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _signOut(BuildContext context, WidgetRef ref) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Sign out?'),
      content: const Text(
        'This signs out of both Claude and ChatGPT inside QuotaLens. Saved history stays on this phone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Sign out'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  try {
    await ref.read(webUsageProvider.notifier).signOut();
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not sign out. Try again.')),
      );
    }
  }
}

class ProviderAccountPanel extends ConsumerWidget {
  const ProviderAccountPanel(this.service, {super.key});
  final QuotaService service;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(trackerViewProvider);
    final capability = quotaProviders[service.name];
    final web = state.webStatus(service);
    final canSignIn = webHosts.containsKey(service);
    final problem = ref.watch(webUsageProvider).messages[service];
    final accounts = <String, String>{
      for (final key in state.companion.accounts.keys)
        if (key.startsWith('${service.name}/'))
          key.split('/').last: key.split('/').last,
      for (final snapshot in state.companion.latest(provider: service.name))
        snapshot.accountId: snapshot.accountLabel ?? snapshot.accountId,
    };
    final selected =
        state.activeAccount(service) ?? QuotaRepository.manualDataset;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Account', style: Theme.of(context).textTheme.titleMedium),
          if (accounts.isNotEmpty)
            DropdownButton<String>(
              value: accounts.containsKey(selected)
                  ? selected
                  : QuotaRepository.manualDataset,
              isExpanded: true,
              items: [
                const DropdownMenuItem(
                  value: QuotaRepository.manualDataset,
                  child: Text('Manual readings'),
                ),
                for (final account in accounts.entries)
                  DropdownMenuItem(
                    value: account.key,
                    child: Text(account.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  ref
                      .read(trackerProvider.notifier)
                      .update(
                        state.copyWith(
                          selectedAccounts: {
                            ...state.selectedAccounts,
                            service.name: value,
                          },
                        ),
                      );
                }
              },
            ),
          Text(
            web != null
                ? 'Signed in on this phone'
                : canSignIn
                ? 'Sign in to read your limits automatically.'
                : capability == null
                ? 'Manual tracking'
                : '${capability.interface} · Companion required',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (state.companion.accounts['${service.name}/$selected'] ==
              'authExpired')
            Text(
              web == null
                  ? 'Sign in again in the provider’s desktop app.'
                  : 'Your sign-in expired. Sign in again to update.',
            )
          else if (web != null && problem != null)
            Text(problem),
          if (canSignIn) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (web == 'connected')
                  FilledButton.tonal(
                    onPressed: () => refreshQuotas(ref),
                    child: const Text('Refresh'),
                  ),
                if (web != 'connected' || problem != null)
                  FilledButton(
                    onPressed: () => context.push('/sign-in/${service.name}'),
                    child: Text(web == null ? 'Sign in' : 'Sign in again'),
                  ),
                if (web != null)
                  OutlinedButton(
                    onPressed: () => _signOut(context, ref),
                    child: const Text('Sign out'),
                  ),
              ],
            ),
          ],
          if (!canSignIn || state.companion.address != null)
            Wrap(
              spacing: 16,
              children: [
                TextButton(
                  style: flushButton,
                  onPressed: () => context.push('/companion'),
                  child: Text(
                    state.companion.address == null
                        ? 'Pair companion'
                        : 'Manage companion',
                  ),
                ),
                if (state.companion.address != null)
                  TextButton(
                    style: flushButton,
                    onPressed: () => ref
                        .read(companionProvider.notifier)
                        .refresh(
                          requestNew: true,
                          providerId: service.name,
                          accountId: state.activeAccount(service),
                        ),
                    child: const Text('Check for readings'),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class SnapshotTile extends StatelessWidget {
  const SnapshotTile(this.snapshot, this.now, {super.key});
  final QuotaSnapshot snapshot;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final availability = snapshot.availabilityAt(now);
    final reset = snapshot.resetsAt;
    final display = snapshot.remainingPercent != null
        ? '${_quantity(snapshot.remainingPercent!)}% left'
        : snapshot.remainingAmount != null
        ? '${_quantity(snapshot.remainingAmount!)}${snapshot.unit == null ? '' : ' ${snapshot.unit}'} left'
        : 'Unknown quota';
    final text = switch (availability) {
      QuotaAvailability.resetPending =>
        'Reset pending verification · Last: $display',
      QuotaAvailability.disabled => 'Bucket disabled',
      _ => '${snapshot.estimated ? 'Estimated · ' : ''}$display',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(snapshot.label, style: Theme.of(context).textTheme.titleMedium),
          Text(text, style: mono(context)),
          if (snapshot.remainingPercent != null &&
              availability != QuotaAvailability.resetPending &&
              availability != QuotaAvailability.disabled)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Meter(snapshot.remainingPercent!.round()),
            ),
          Text(
            [
              if (snapshot.kind != QuotaKind.subscription)
                switch (snapshot.kind) {
                  QuotaKind.apiUsage => 'API usage',
                  QuotaKind.rateLimit => 'Request limit',
                  QuotaKind.credits => 'Credits',
                  QuotaKind.billing => 'Billing',
                  _ => '',
                },
              if (snapshot.windowSeconds case final seconds?) _window(seconds),
              if (reset != null && reset.isAfter(now))
                'Resets in ${countdown(reset, now)}',
              'Captured ${age(snapshot.capturedAt, now).toLowerCase()}',
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  String _quantity(num value) =>
      value % 1 == 0 ? value.toInt().toString() : value.toStringAsFixed(2);

  String _window(int seconds) {
    if (seconds % 86400 == 0) return '${seconds ~/ 86400}d window';
    if (seconds % 3600 == 0) return '${seconds ~/ 3600}h window';
    if (seconds % 60 == 0) return '${seconds ~/ 60}m window';
    return '${seconds}s window';
  }
}
