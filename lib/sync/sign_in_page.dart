import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../design.dart';
import '../quota.dart';
import 'web.dart';

class SignInPage extends ConsumerStatefulWidget {
  const SignInPage(this.service, {super.key, this.account});
  final QuotaService service;

  /// Existing account to sign in to again; null adds a new one.
  final String? account;

  @override
  ConsumerState<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends ConsumerState<SignInPage> {
  WebViewController? controller;
  String? profile;
  late String host = webHosts[widget.service]!;
  Timer? _check;
  bool loading = true, checking = false;
  String? message;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final saved = ref
          .read(webUsageProvider)
          .accounts['${widget.service.name}/${widget.account}'];
      profile = saved == null ? await newWebProfile() : saved.profile;
      final opened = await openWebProfile(profile);
      await opened.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              const {
                'https',
                'about',
                'blob',
              }.contains(Uri.tryParse(request.url)?.scheme)
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageStarted: (_) => _update(() => loading = true),
          onPageFinished: (_) {
            _update(() => loading = false);
            _checkSoon();
          },
          onUrlChange: (change) {
            final next = Uri.tryParse(change.url ?? '')?.host ?? '';
            if (next.isNotEmpty) _update(() => host = next);
            _checkSoon();
          },
        ),
      );
      if (!mounted) return;
      setState(() => controller = opened);
      await opened.loadRequest(
        Uri.https(
          webHosts[widget.service]!,
          widget.service == QuotaService.chatgpt ? '/auth/login' : '/login',
        ),
      );
    } on WebUsageFailure catch (failure) {
      _update(() => message = failure.message);
    } on Exception {
      _update(() => message = 'The sign-in page could not be opened.');
    }
  }

  @override
  void dispose() {
    _check?.cancel();
    super.dispose();
  }

  void _update(VoidCallback change) {
    if (mounted) setState(change);
  }

  // Sign-in ends with a page or URL change, so there is no need to poll.
  void _checkSoon() {
    _check?.cancel();
    _check = Timer(const Duration(seconds: 2), () => connect(quiet: true));
  }

  Future<void> connect({bool quiet = false}) async {
    final view = controller;
    if (view == null || checking || !mounted) return;
    if (host != webHosts[widget.service]) return;
    setState(() => checking = true);
    try {
      final raw = await readUsagePage(view, widget.service);
      if (!mounted) return;
      await ref
          .read(webUsageProvider.notifier)
          .connect(widget.service, raw, profile);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${widget.service.short} is connected')),
      );
      context.canPop() ? context.pop() : context.go('/overview');
    } on WebUsageFailure catch (failure) {
      if (!quiet || !failure.signedOut) {
        _update(
          () => message = failure.signedOut
              ? 'Not signed in yet. Finish signing in above.'
              : failure.message,
        );
      }
    } on Object {
      // Navigating away mid-check also lands here; the next page checks again.
      if (!quiet) _update(() => message = 'Could not read your usage.');
    } finally {
      _update(() => checking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          QuotaHeader(
            'Sign in to ${widget.service.short}',
            host,
            leading: RoundAction(
              Icons.arrow_back,
              'Back',
              () => context.canPop() ? context.pop() : context.go('/providers'),
              asset: 'back',
            ),
          ),
          SizedBox(
            height: 2,
            child: loading || checking ? const LinearProgressIndicator() : null,
          ),
          Expanded(
            child: controller == null
                ? const SizedBox.shrink()
                : WebViewWidget(controller: controller!),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: context.colors.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    message ?? 'Use your email. Google blocks its sign-in button inside other apps.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: checking ? null : connect,
                  child: const Text('Connect'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
