import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'design.dart';
import 'platform.dart';
import 'provider_pages.dart';
import 'quota.dart';
import 'secondary_pages.dart';
import 'sync/controller.dart';
import 'sync/model.dart';
import 'sync/pages.dart';
import 'sync/repository.dart';
import 'sync/sign_in_page.dart';
import 'sync/web.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  QuotaRepository? repository;
  List<QuotaReading>? manualReadings;
  try {
    final opened = await QuotaRepository.open();
    final legacy = TrackerState.decode(
      preferences.getString(Tracker.storageKey),
    );
    await opened.migrateManual([
      for (final (index, reading) in legacy.readings.indexed)
        manualSnapshot(reading, 'legacy-$index'),
    ]);
    manualReadings = (await opened.history(QuotaRepository.manualDataset))
        .map(manualReading)
        .toList();
    repository = opened;
  } on Exception {
    // Keep the previous store available if the database cannot be initialized.
  } on TypeError {
    // Preserve malformed legacy data for recovery.
  } on ArgumentError {
    // Preserve malformed legacy data for recovery.
  }
  runApp(
    ProviderScope(
      overrides: [
        preferencesProvider.overrideWithValue(preferences),
        quotaRepositoryProvider.overrideWithValue(repository),
        initialManualReadingsProvider.overrideWithValue(manualReadings),
        retentionProvider.overrideWith(
          (ref) =>
              ref.watch(trackerProvider.select((state) => state.retentionDays)),
        ),
      ],
      child: const MainApp(),
    ),
  );
}

@pragma('vm:entry-point')
Future<void> backgroundQuotaSync() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runQuotaBackgroundJob();
}

const tabs = [
  ('/overview', 'Overview', Icons.dashboard_outlined, Icons.dashboard),
  ('/analytics', 'Analytics', Icons.analytics_outlined, Icons.analytics),
  ('/providers', 'Providers', Icons.hub_outlined, Icons.hub),
  ('/settings', 'Settings', Icons.settings_outlined, Icons.settings),
];

Offset tabSlideOffset(int current, int destination) => Offset(
  destination > current
      ? .18
      : destination < current
      ? -.18
      : 0,
  0,
);

class MainApp extends ConsumerStatefulWidget {
  const MainApp({super.key});

  @override
  ConsumerState<MainApp> createState() => _MainAppState();
}

class _MainAppState extends ConsumerState<MainApp> {
  late final GoRouter router;
  late final AppLifecycleListener lifecycle;
  int activeIndex = 0;

  @override
  void initState() {
    super.initState();
    router = GoRouter(
      initialLocation: ref.read(trackerProvider).onboarded
          ? '/overview'
          : '/onboarding',
      routes: [
        GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingPage()),
        ShellRoute(
          builder: (context, state, child) {
            final path = state.uri.path;
            final index = tabs.indexWhere((tab) => path.startsWith(tab.$1));
            return _TabShell(index: index, child: child);
          },
          routes: [
            for (final (index, tab) in tabs.indexed)
              GoRoute(
                path: tab.$1,
                pageBuilder: (context, state) {
                  final offset = tabSlideOffset(activeIndex, index);
                  activeIndex = index;
                  final page = switch (index) {
                    0 => const OverviewPage(),
                    1 => const AnalyticsPage(),
                    2 => const ProvidersPage(),
                    _ => const SettingsPage(),
                  };
                  return _motionPage(state, page, offset);
                },
                routes: [
                  if (index == 0 || index == 2)
                    GoRoute(
                      path: 'provider/:service',
                      pageBuilder: (_, state) {
                        final service = QuotaService.values
                            .where(
                              (value) =>
                                  value.name == state.pathParameters['service'],
                            )
                            .firstOrNull;
                        return _motionPage(
                          state,
                          service == null
                              ? const Center(
                                  child: Text('Provider unavailable'),
                                )
                              : ProviderDetailPage(service),
                          const Offset(.09, 0),
                        );
                      },
                    ),
                ],
              ),
          ],
        ),
        GoRoute(
          path: '/alerts',
          pageBuilder: (_, state) =>
              _motionPage(state, const AlertsPage(), const Offset(.12, 0)),
        ),
        GoRoute(
          path: '/activity',
          pageBuilder: (_, state) =>
              _motionPage(state, const ActivityPage(), const Offset(.12, 0)),
        ),
        GoRoute(
          path: '/widgets',
          pageBuilder: (_, state) => _motionPage(
            state,
            const WidgetGalleryPage(),
            const Offset(.12, 0),
          ),
        ),
        GoRoute(
          path: '/sign-in/:service',
          redirect: (_, state) =>
              webHosts.keys.any(
                (item) => item.name == state.pathParameters['service'],
              )
              ? null
              : '/providers',
          pageBuilder: (_, state) => _motionPage(
            state,
            SignInPage(
              QuotaService.values.byName(state.pathParameters['service']!),
            ),
            const Offset(.12, 0),
          ),
        ),
        GoRoute(
          path: '/companion',
          pageBuilder: (_, state) =>
              _motionPage(state, const CompanionPage(), const Offset(.12, 0)),
        ),
      ],
    );
    final companion = ref.read(companionProvider.notifier);
    final web = ref.read(webUsageProvider.notifier);
    lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(companion.refresh());
        unawaited(web.refresh());
      },
    );
    launcherChannel.setMethodCallHandler((call) async {
      if (call.method == 'networkAvailable') {
        await Future.wait([companion.refresh(), web.refresh()]);
      }
    });
    unawaited(companion.start());
    unawaited(web.start());
    unawaited(syncLauncher(ref.read(trackerViewProvider)));
  }

  @override
  void dispose() {
    lifecycle.dispose();
    launcherChannel.setMethodCallHandler(null);
    router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackerViewProvider);
    ref.listen(trackerViewProvider, (previous, next) {
      unawaited(syncLauncher(next));
      if (previous?.companion.address != next.companion.address ||
          !mapEquals(previous?.webAccounts, next.webAccounts) ||
          previous?.backgroundMinutes != next.backgroundMinutes ||
          (previous?.companion.status != next.companion.status &&
              next.companion.status == IntegrationState.expired)) {
        unawaited(configureBackgroundSync(next));
      }
      final repository = ref.read(quotaRepositoryProvider);
      if (repository != null &&
          next.companion.status != IntegrationState.syncing) {
        unawaited(publishQuotaNotifications(next, repository));
      }
    });
    return MaterialApp.router(
      title: 'QuotaLens',
      debugShowCheckedModeBanner: false,
      theme: quotaTheme(Brightness.light, state.accent),
      darkTheme: quotaTheme(Brightness.dark, state.accent),
      themeMode: state.theme,
      routerConfig: router,
    );
  }
}

Page<void> _motionPage(GoRouterState state, Widget child, Offset offset) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      child: child,
      transitionDuration: motionDuration,
      reverseTransitionDuration: motionDuration,
      transitionsBuilder: (context, animation, secondary, child) {
        if (MediaQuery.disableAnimationsOf(context)) {
          return HeroMode(enabled: false, child: child);
        }
        final curved = animation.drive(CurveTween(curve: motionCurve));
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: curved.drive(Tween(begin: offset, end: Offset.zero)),
            child: child,
          ),
        );
      },
    );

class _TabShell extends StatelessWidget {
  const _TabShell({required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(bottom: false, child: child),
    bottomNavigationBar: DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.surface,
        border: Border(top: BorderSide(color: context.colors.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: Row(
            children: [
              for (final (i, tab) in tabs.indexed)
                Expanded(
                  child: Semantics(
                    selected: index == i,
                    button: true,
                    child: InkWell(
                      onTap: () => context.go(tab.$1),
                      child: SizedBox(
                        height: 60,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedContainer(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 120),
                              width: 52,
                              height: 30,
                              decoration: BoxDecoration(
                                color: index == i
                                    ? context.colors.secondaryContainer
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(30),
                              ),
                              child: Center(
                                child: DesignIcon(
                                  '${tab.$2.toLowerCase()}_${index == i ? 'active' : 'idle'}',
                                  index == i ? tab.$4 : tab.$3,
                                  size: 22,
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              tab.$2,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.17,
                                letterSpacing: .2,
                                fontWeight: FontWeight.w500,
                                color: index == i
                                    ? context.colors.primary
                                    : context.colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
