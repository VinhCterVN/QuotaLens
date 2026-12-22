import 'package:flutter/material.dart' hide Badge;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'design.dart';
import 'quota.dart';
import 'sync/model.dart';
import 'sync/web.dart';

String accountPath(String tab, QuotaAccount account) => Uri(
  path: '/$tab/provider/${account.service.name}',
  queryParameters: account.id == null ? null : {'account': account.id},
).toString();

String signInPath(QuotaService service, [String? account]) => Uri(
  path: '/sign-in/${service.name}',
  queryParameters: account == null ? null : {'account': account},
).toString();

/// The provider's own logo.
class ProviderLogo extends StatelessWidget {
  const ProviderLogo(this.service, {super.key, this.size = 24});
  final QuotaService service;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/logos/${service.name}.png',
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    // The OpenAI mark is one color and follows the theme.
    color: service == QuotaService.chatgpt ? context.colors.onSurface : null,
    excludeFromSemantics: true,
  );
}

Future<void> _signOut(
  BuildContext context,
  WidgetRef ref,
  TrackerState state,
  QuotaAccount account,
) async {
  final controller = ref.read(webUsageProvider.notifier);
  final ended = controller.sharing(account.key);
  final names = [
    for (final item in QuotaService.values.expand(state.accountsFor))
      if (ended.contains(item.key))
        '${item.service.short} (${state.accountLabel(item)})',
  ].join(' and ');
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Sign out?'),
      content: Text(
        'This signs QuotaLens out of $names. Saved history stays on this phone.',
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
    await controller.signOut(account.key);
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not sign out. Try again.')),
      );
    }
  }
}

class AccountPanel extends ConsumerWidget {
  const AccountPanel(this.account, {super.key});
  final QuotaAccount account;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(trackerViewProvider);
    final service = account.service;
    final canSignIn = webHosts.containsKey(service);
    final signedIn = account.id != null;
    final expired = state.signInExpired(account);
    final problem = expired
        ? 'Your sign-in expired. Sign in again to update.'
        : state.web.messages[account.key];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            state.accountLabel(account) ?? 'Account',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            problem ??
                (signedIn
                    ? 'Signed in on this phone'
                    : canSignIn
                    ? 'Sign in to read your limits automatically.'
                    : 'Google does not let other apps read Antigravity quota, and signing in through one can get your Antigravity access suspended. Record your readings here instead.'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: problem == null ? null : context.tone(Tone.critical).$1,
            ),
          ),
          if (canSignIn) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (signedIn && !expired)
                  FilledButton.tonal(
                    onPressed: () => refreshQuotas(ref),
                    child: const Text('Refresh'),
                  ),
                if (problem != null)
                  FilledButton(
                    onPressed: () =>
                        context.push(signInPath(service, account.id)),
                    child: const Text('Sign in again'),
                  ),
                if (!signedIn)
                  FilledButton(
                    onPressed: () => context.push(signInPath(service)),
                    child: const Text('Sign in'),
                  ),
                if (signedIn) ...[
                  OutlinedButton(
                    onPressed: () => context.push(signInPath(service)),
                    child: const Text('Add account'),
                  ),
                  OutlinedButton(
                    onPressed: () => _signOut(context, ref, state, account),
                    child: const Text('Sign out'),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// One signed-in account inside a provider card.
class AccountRow extends StatelessWidget {
  const AccountRow({
    super.key,
    required this.state,
    required this.account,
    required this.now,
    required this.onTap,
  });
  final TrackerState state;
  final QuotaAccount account;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final expired = state.signInExpired(account);
    final reading = state.latest(account, QuotaBucket.session, now);
    final percent = reading?.expiredAt(now) == false
        ? reading!.remaining
        : null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.accountLabel(account)!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      expired
                          ? 'Sign-in expired'
                          : reading == null
                          ? 'No reading yet'
                          : 'Updated ${age(reading.recordedAt, now).toLowerCase()}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: expired ? context.tone(Tone.critical).$1 : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                percent == null ? '—' : '$percent%',
                style: mono(
                  context,
                  size: 14,
                  color: context.tone(quotaTone(percent)).$1,
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: context.colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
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
