import 'package:flutter/material.dart' hide Badge;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'design.dart';
import 'quota.dart';
import 'sync/model.dart';
import 'sync/server.dart';
import 'sync/web.dart';

String accountPath(String tab, QuotaAccount account) => Uri(
  path: '/$tab/provider/${account.service.name}',
  queryParameters: account.id == null ? null : {'account': account.id},
).toString();

String signInPath(QuotaService service, [String? account]) => Uri(
  path: '/sign-in/${service.name}',
  queryParameters: account == null ? null : {'account': account},
).toString();

/// Opens whatever connects [service]: its website, or the user's own server.
Future<void> connectAccount(
  BuildContext context,
  QuotaService service, [
  String? account,
]) => webHosts.containsKey(service)
    ? context.push<void>(signInPath(service, account))
    : showQuotaSheet<void>(context, (_) => const _ServerForm());

String connectLabel(QuotaService service, {bool another = false}) =>
    webHosts.containsKey(service)
    ? (another ? 'Add account' : 'Sign in')
    : (another ? 'Add server' : 'Connect server');

class _ServerForm extends ConsumerStatefulWidget {
  const _ServerForm();
  @override
  ConsumerState<_ServerForm> createState() => _ServerFormState();
}

class _ServerFormState extends ConsumerState<_ServerForm> {
  final link = TextEditingController();
  bool busy = false;
  String? problem;

  @override
  void dispose() {
    link.dispose();
    super.dispose();
  }

  Future<void> connect() async {
    final server = parseServerLink(link.text);
    if (server == null) {
      setState(() => problem = 'Paste the whole link: https://address#token');
      return;
    }
    setState(() {
      busy = true;
      problem = null;
    });
    final web = ref.read(webUsageProvider.notifier);
    try {
      final raw = await readServer(server);
      await web.connect(QuotaService.antigravity, raw, null, '$server');
      if (mounted) Navigator.pop(context);
    } on WebUsageFailure catch (failure) {
      if (mounted) setState(() => problem = failure.message);
    } on Exception {
      if (mounted) setState(() => problem = 'Could not save this server.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Connect your server',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        Text(
          'Run the QuotaLens companion next to the Antigravity CLI, then paste the link it prints. Setup steps are in companion/README.md.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: link,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          onSubmitted: busy ? null : (_) => connect(),
          decoration: InputDecoration(
            labelText: 'Server link',
            hintText: 'https://quota.example.com#…',
            errorText: problem,
            errorMaxLines: 3,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: busy ? null : connect,
          child: Text(busy ? 'Connecting…' : 'Connect'),
        ),
      ],
    ),
  );
}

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
  final server = state.web.accounts[account.key]?.server != null;
  final action = server ? 'Disconnect' : 'Sign out';
  final ended = controller.sharing(account.key);
  final names = [
    for (final item in QuotaService.values.expand(state.accountsFor))
      if (ended.contains(item.key))
        '${item.service.short} (${state.accountLabel(item)})',
  ].join(' and ');
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('$action?'),
      content: Text(
        server
            ? 'This removes ${state.accountLabel(account)} from this phone. Saved history stays.'
            : 'This signs QuotaLens out of $names. Saved history stays on this phone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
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
    final website = webHosts.containsKey(service);
    final signedIn = account.id != null;
    final expired = state.signInExpired(account);
    final problem = expired
        ? (website
              ? 'Your sign-in expired. Sign in again to update.'
              : 'The server refused the saved link. Paste a new one.')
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
                    ? (website
                          ? 'Signed in on this phone'
                          : 'Shows the last quota saved on this server. It changes when you use agy there.')
                    : website
                    ? 'Sign in to read your limits automatically.'
                    : 'Connect a server that runs the Antigravity CLI, or record readings by hand.'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: problem == null ? null : context.tone(Tone.critical).$1,
            ),
          ),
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
                  onPressed: () => connectAccount(context, service, account.id),
                  child: Text(website ? 'Sign in again' : 'Paste new link'),
                ),
              if (!signedIn)
                FilledButton(
                  onPressed: () => connectAccount(context, service),
                  child: Text(connectLabel(service)),
                ),
              if (signedIn) ...[
                OutlinedButton(
                  onPressed: () => connectAccount(context, service),
                  child: Text(connectLabel(service, another: true)),
                ),
                OutlinedButton(
                  onPressed: () => _signOut(context, ref, state, account),
                  child: Text(website ? 'Sign out' : 'Disconnect'),
                ),
              ],
            ],
          ),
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
