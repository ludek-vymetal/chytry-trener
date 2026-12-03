import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/nav/active_client_profile_sync.dart';
import 'core/nav/switch_mode.dart';
import 'features/coach/auth/coach_auth_screen.dart';
import 'features/coach/coach_shell.dart';
import 'features/coach/setup/coach_setup_screen.dart';
import 'features/home/user_shell.dart';
import 'features/onboarding/onboarding_profile_screen.dart';
import 'features/paywall/paywall_screen.dart';
import 'features/spal/spal_screen.dart';
import 'features/spal/spal_service.dart';
import 'providers/coach/app_role_provider.dart';
import 'providers/coach/coach_auth_provider.dart';
import 'providers/coach/coach_circumference_controller.dart';
import 'providers/coach/coach_clients_controller.dart';
import 'providers/coach/coach_diagnostic_controller.dart';
import 'providers/coach/coach_goal_controller.dart';
import 'providers/coach/coach_inbody_controller.dart';
import 'providers/coach/coach_notes_controller.dart';
import 'providers/coach/coach_setup_provider.dart';
import 'providers/daily_history_provider.dart';
import 'providers/daily_intake_provider.dart';
import 'providers/subscription/subscription_provider.dart';
import 'providers/accent_provider.dart';
import 'providers/food_exclusions_provider.dart';
import 'features/diet_plans/providers/custom_foods_provider.dart';
import 'providers/theme_provider.dart';
import 'providers/training_session_provider.dart';
import 'providers/user_profile_provider.dart';
import 'services/coach/coach_cloud_sync_service.dart';
import 'services/coach/coach_storage_service.dart';
import 'providers/coach/active_client_data_providers.dart';
import 'providers/coach/coach_client_details_controller.dart';
import 'providers/coach/custom_training_plan_provider.dart';
import 'services/coach/account_data_switcher.dart';
import 'providers/coach/appointments_provider.dart';
import 'providers/coach/passes_provider.dart';
import 'providers/coach/finance_provider.dart';
import 'providers/health_provider.dart';
import 'providers/booking_provider.dart';
import 'providers/shared_training_templates_provider.dart';
import 'providers/coach/active_client_provider.dart';
import 'features/diet_plans/providers/saved_meal_plans_provider.dart';
import 'package:dart_application_1/l10n/app_localizations.dart';



import 'providers/locale_provider.dart';
import 'features/coaching/coaching_widgets.dart';
import 'features/coach/auth/coach_pin_gate.dart';

class MyApp extends ConsumerWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(appRoleProvider);
    final themeMode = ref.watch(themeProvider);
    final accent = ref.watch(accentProvider).color;
    // Alergie aktivního klienta platí pro všechny jídelníčky.
    // listen místo watch: změna alergií nesmí přestavět celý MaterialApp
    // (padalo to při otevřeném dialogu).
    ref.listen(activeFoodExclusionsProvider, (_, __) {});
    // Vlastní potraviny trenéra (pro výpočet maker v jídelníčcích).
    ref.listen(customFoodsProvider, (_, __) {});

    return MaterialApp(
      key: ValueKey(role),
      title: 'Chytrý trenér',
      debugShowCheckedModeBanner: false,

      locale: ref.watch(localeProvider),

      localizationsDelegates: AppLocalizations.localizationsDelegates,

      supportedLocales: AppLocalizations.supportedLocales,

      themeMode: themeMode,
      theme: AppTheme.build(Brightness.light, accent),
      darkTheme: AppTheme.build(Brightness.dark, accent),

      builder: (context, child) {
        // velké písmo v nastavení telefonu nesmí rozbít rozložení (max. +15 %)
        child = MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: child ?? const SizedBox.shrink());
        // klepnutí mimo pole schová klávesnici – v celé aplikaci (iPhone číselná klávesnice nemá Hotovo)
        child = GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
          child: child,
        );
        return ActiveClientProfileSync(
          child: CoachingSyncListener(
            child: child,
          ),
        );
      },

      home: AppBootstrap(role: role),
    );
  }
  }
class AppTheme {
  /// Teplý „papírový“ podklad a karty; v tmavém režimu grafit.
  static const _paper = Color(0xFFF5F3EE);
  static const _night = Color(0xFF0E1215);
  static const _nightCard = Color(0xFF192026);

  /// [accent] = barva zvolená v nastavení (výchozí smaragdová).
  static ThemeData build(Brightness brightness, [Color? accent]) {
    final isDark = brightness == Brightness.dark;
    final seed = accent ?? const Color(0xFF0F766E);
    final generated = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
    );
    // Ve světlém režimu přesně zvolená barva, v tmavém světlejší odstín
    // ze stejné palety (kvůli kontrastu).
    final colorScheme = isDark
        ? generated.copyWith(surface: _nightCard)
        : generated.copyWith(
            primary: seed,
            onPrimary: Colors.white,
            surface: Colors.white,
          );
    final background = isDark ? _night : _paper;

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
    );

    return base.copyWith(
      scaffoldBackgroundColor: background,
      canvasColor: background,
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorScheme.surface,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        backgroundColor: background,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colorScheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: colorScheme.onInverseSurface,
          fontWeight: FontWeight.w500,
        ),
        actionTextColor: colorScheme.primary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: colorScheme.error, width: 1.4),
        ),
        hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
        labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant,
        thickness: 1,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colorScheme.primaryContainer,
        foregroundColor: colorScheme.onPrimaryContainer,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor:
              colorScheme.onSurface.withValues(alpha: 0.12),
          disabledForegroundColor:
              colorScheme.onSurface.withValues(alpha: 0.38),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor:
              colorScheme.onSurface.withValues(alpha: 0.12),
          disabledForegroundColor:
              colorScheme.onSurface.withValues(alpha: 0.38),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          foregroundColor: colorScheme.primary,
          side: BorderSide(color: colorScheme.outline),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        side: BorderSide.none,
        backgroundColor: colorScheme.surfaceContainerHighest,
        selectedColor: colorScheme.secondaryContainer,
        labelStyle: TextStyle(color: colorScheme.onSurface),
        secondaryLabelStyle: TextStyle(color: colorScheme.onSecondaryContainer),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        iconColor: colorScheme.onSurfaceVariant,
        textColor: colorScheme.onSurface,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colorScheme.secondaryContainer,
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected
                ? colorScheme.onSecondaryContainer
                : colorScheme.onSurfaceVariant,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            color: selected
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            fontSize: 12,
          );
        }),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: WidgetStatePropertyAll(
          colorScheme.surfaceContainerHighest.withValues(
            alpha: isDark ? 0.45 : 0.65,
          ),
        ),
        dividerThickness: 1,
        dataTextStyle: TextStyle(color: colorScheme.onSurface),
        headingTextStyle: TextStyle(
          color: colorScheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colorScheme.primary,
      ),
    );
  }
}

class AppBootstrap extends ConsumerStatefulWidget {
  final AppRole? role;

  const AppBootstrap({
    super.key,
    required this.role,
  });

  @override
  ConsumerState<AppBootstrap> createState() => _AppBootstrapState();
}

class _AppBootstrapState extends ConsumerState<AppBootstrap> {
  bool _isBootstrapping = true;
  Object? _bootstrapError;
  bool _hasBootstrapped = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_runBootstrap);
  }

  @override
  void didUpdateWidget(covariant AppBootstrap oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.role != widget.role) {
      Future.microtask(_runBootstrap);
    }
  }

  Future<void> _runBootstrap() async {
    if (_hasBootstrapped && mounted && !_roleChangedRequiresReset()) {
      return;
    }

    if (mounted) {
      setState(() {
        _isBootstrapping = true;
        _bootstrapError = null;
      });
    }

    try {
      debugPrint(
        'APP BOOTSTRAP -> start role=${widget.role} currentUser=${FirebaseAuth.instance.currentUser?.uid}',
      );

      AppProviderInvalidation.invalidateAll(ref);

      _hasBootstrapped = true;

      if (!mounted) return;
      setState(() {
        _isBootstrapping = false;
        _bootstrapError = null;
      });

      debugPrint('APP BOOTSTRAP -> done');
    } catch (e, st) {
      debugPrint('APP BOOTSTRAP ERROR -> $e');
      debugPrint('$st');

      AppProviderInvalidation.invalidateAll(ref);

      if (!mounted) return;
      setState(() {
        _isBootstrapping = false;
        _bootstrapError = e;
      });
    }
  }

  bool _roleChangedRequiresReset() {
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (_isBootstrapping) {
      return const _FullscreenLoader(kde: 'start aplikace');
    }

    if (_bootstrapError != null) {
      return _FullscreenError(
        message: 'Chyba při startu aplikace: $_bootstrapError',
      );
    }

    return RoleGate(role: widget.role);
  }
}

class RoleGate extends ConsumerWidget {
  final AppRole? role;

  const RoleGate({
    super.key,
    required this.role,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(appRoleReadyProvider)) {
      return const _FullscreenLoader(kde: 'výběr režimu');
    }

    if (role == null) {
      // Aplikace začíná stránkou SPAL (25.11.2026, Luděk): propojený člen rovnou QR a účet,
      // ostatní přihlášení do fitka + „Pokračovat do Chytrého trenéra“ (výběr uživatel / trenér).
      return const SpalScreen(samostatne: true);
    }

    // Člen fitka propojený se SPAL: nejdřív stránka SPAL, do Chytrého trenéra
    // pokračuje tlačítkem „Chytrý trenér“ (Přehled nebo Menu).
    final spalClen = ref.watch(spalPrihlasenProvider).valueOrNull ?? SpalService.prihlasen;
    if (spalClen && !ref.watch(spalDalProvider)) return const SpalScreen(samostatne: true);

    final subscriptionAsync = ref.watch(subscriptionProvider);
    final profile = ref.watch(userProfileProvider);
    final coachAuthAsync = ref.watch(coachAuthStateProvider);

    return subscriptionAsync.when(
      loading: () => const _FullscreenLoader(kde: 'předplatné'),
      error: (e, _) => _FullscreenError(
        message: 'Chyba předplatného: $e',
      ),
      data: (sub) {
        // Zkušební týden začíná až prvním otevřením Chytrého trenéra.
        if (sub.plan == AppPlan.trial && sub.trialEndsAt == null) {
          Future.microtask(() => ref
              .read(subscriptionProvider.notifier)
              .startTrialIfNeeded());
        }

        if (!sub.isActive) {
          return PaywallScreen(
            target: role == AppRole.coach
                ? PaywallTarget.coach
                : PaywallTarget.client,
          );
        }

        if (role == AppRole.user && !sub.clientUnlocked) {
          return const PaywallScreen(target: PaywallTarget.client);
        }

        if (role == AppRole.coach && !sub.coachUnlocked) {
          return const PaywallScreen(target: PaywallTarget.coach);
        }

        if (role == AppRole.user) {
          if (profile != null && profile.goal != null) {
            return const UserShell();
          }
          return const OnboardingProfileScreen();
        }

        return coachAuthAsync.when(
          loading: () => const _FullscreenLoader(kde: 'přihlášení trenéra'),
          error: (e, _) => _FullscreenError(
            message: 'Chyba přihlášení trenéra: $e',
          ),
          data: (user) {
            debugPrint('ROLE GATE -> coach auth user=${user?.uid}');

            // Anonymní účet má jen klient připojený k trenérovi –
            // do trenérského režimu se s ním nepustí.
            if (user == null || user.isAnonymous) {
              return const CoachAuthScreen();
            }

            return CoachSessionBootstrap(user: user);
          },
        );
      },
    );
  }
}

class CoachSessionBootstrap extends ConsumerStatefulWidget {
  final User user;

  const CoachSessionBootstrap({
    super.key,
    required this.user,
  });

  @override
  ConsumerState<CoachSessionBootstrap> createState() =>
      _CoachSessionBootstrapState();
}

class _CoachSessionBootstrapState
    extends ConsumerState<CoachSessionBootstrap> with WidgetsBindingObserver {
  bool _isSyncing = true;
  Object? _syncError;
  String? _lastSyncedUid;

  /// UID účtu, který na tomto zařízení už prošel úplnou synchronizací.
  static const _syncOkKey = 'coach_full_sync_ok_uid';

  /// Průběžná synchronizace s ostatními zařízeními trenéra (mobil ↔ PC).
  Timer? _liveTimer;
  StreamSubscription<Set<String>>? _changesSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changesSub =
        CoachCloudSyncService.localChanges.listen(_refreshChangedData);
    _liveTimer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => _liveSync(),
    );
    Future.microtask(_syncIfNeeded);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _liveTimer?.cancel();
    _changesSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Návrat do aplikace (např. z mobilu po zápisu na PC) → hned stáhnout.
    if (state == AppLifecycleState.resumed) _liveSync();
  }

  Future<void> _liveSync() async {
    if (!mounted || _isSyncing || _lastSyncedUid != widget.user.uid) return;
    try {
      final changed = await CoachCloudSyncService.liveTick();
      _refreshChangedData(changed);
    } catch (e) {
      debugPrint('LIVE SYNC FAILED -> $e');
    }
  }

  /// Obnoví jen obrazovky, jejichž data přišla z jiného zařízení.
  void _refreshChangedData(Set<String> keys) {
    if (!mounted || keys.isEmpty) return;
    for (final key in keys) {
      switch (key) {
        case CoachStorageService.clientsKey:
          ref.invalidate(coachClientsControllerProvider);
          ref.invalidate(activeCoachClientProvider);
        case CoachStorageService.notesKey:
          ref.invalidate(coachNotesControllerProvider);
        case CoachStorageService.clientDetailsKey:
          ref.invalidate(coachClientDetailsControllerProvider);
          ref.invalidate(activeCoachClientDetailsProvider);
        case CoachStorageService.circumferencesKey:
          ref.invalidate(coachCircumferenceControllerProvider);
        case CoachStorageService.inbodyKey:
          ref.invalidate(coachInbodyControllerProvider);
          ref.invalidate(activeCoachClientInbodyProvider);
        case CoachStorageService.goalsKey:
          ref.invalidate(coachGoalControllerProvider);
        case CoachStorageService.diagnosticsKey:
          ref.invalidate(coachDiagnosticControllerProvider);
        case CoachStorageService.trainingSessionsKey:
          ref.invalidate(trainingSessionProvider);
        case CoachStorageService.dailyHistoryKey:
          ref.invalidate(dailyHistoryProvider);
        case CoachStorageService.customTrainingPlansKey:
          ref.invalidate(customTrainingPlanProvider);
        case CoachStorageService.sharedTrainingTemplatesKey:
          ref.invalidate(sharedTrainingTemplatesProvider);
        case 'coach_appointments_v1':
          ref.invalidate(appointmentsProvider);
        case 'coach_passes_v1':
          ref.invalidate(passesProvider);
        case 'coach_payments_v1':
          ref.invalidate(paymentsProvider);
        case 'saved_meal_plans_v1':
          ref.invalidate(savedMealPlansProvider);
        case 'custom_foods_v1':
          ref.invalidate(customFoodsProvider);
      }
    }
  }

  @override
  void didUpdateWidget(covariant CoachSessionBootstrap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      Future.microtask(_syncIfNeeded);
    }
  }

  Future<void> _syncIfNeeded() async {
    final uid = widget.user.uid;

    if (_lastSyncedUid == uid && mounted) {
      setState(() {
        _isSyncing = false;
        _syncError = null;
      });
      return;
    }

    try {
      if (mounted) {
        setState(() {
          _isSyncing = true;
          _syncError = null;
        });
      }

      debugPrint('COACH SESSION SYNC -> start uid=$uid');

      // Jiný trenér na stejném zařízení → vlastní kalendář, platby,
      // jídelníčky i značka v PDF (data předchozího účtu se odloží).
      final switched = await AccountDataSwitcher.ensureFor(uid);
      if (switched) {
        // Barva, motiv a licence předchozího trenéra se nesmí přenést.
        ref.invalidate(accentProvider);
        ref.invalidate(themeProvider);
        ref.invalidate(subscriptionProvider);
        // Profil naposledy otevřeného klienta předchozího trenéra.
        ref.invalidate(userProfileProvider);
      }

      // Rychlý start (28.11.2026): když už tenhle účet na zařízení jednou
      // synchronizací prošel, data jsou v telefonu – aplikace se otevře hned
      // a synchronizace doběhne na pozadí. Celoobrazovkové čekání jen poprvé.
      final prefs = await SharedPreferences.getInstance();
      if (!switched && prefs.getString(_syncOkKey) == uid) {
        if (!mounted) return;
        setState(() {
          _lastSyncedUid = uid;
          _isSyncing = false;
          _syncError = null;
        });
        unawaited(() async {
          try {
            final r = await CoachCloudSyncService.safeReconcileLocalAndCloud();
            debugPrint('COACH SESSION SYNC (pozadí) -> success=${r.success}');
            if (mounted) AppProviderInvalidation.invalidateAll(ref);
          } catch (e) {
            debugPrint('COACH SESSION SYNC (pozadí) ERROR -> $e');
          }
        }());
        return;
      }

      // Když se synchronizace zasekne (síť / Firestore), po 20 s (web 40 s) pustit
      // trenéra dál – data se pak dotáhnou průběžnou synchronizací (každých 60 s).
      final report = await CoachCloudSyncService.safeReconcileLocalAndCloud().timeout(
        Duration(seconds: kIsWeb ? 40 : 20),
        onTimeout: () {
          debugPrint('COACH SESSION SYNC -> TIMEOUT, pokračuji');
          final t = DateTime.now();
          return CoachCloudSyncReport(
              success: false, startedAt: t, finishedAt: t, processedKeys: const [],
              warnings: const ['timeout']);
        },
      );
      if (report.success) await prefs.setString(_syncOkKey, uid);

      debugPrint(
        'COACH SESSION SYNC -> success=${report.success} processed=${report.processedKeys} warnings=${report.warnings}',
      );

      AppProviderInvalidation.invalidateAll(ref);

      if (!mounted) return;
      setState(() {
        _lastSyncedUid = uid;
        _isSyncing = false;
        _syncError = null;
      });
    } catch (e, st) {
      debugPrint('COACH SESSION SYNC ERROR -> uid=$uid error=$e');
      debugPrint('$st');

      if (!mounted) return;
      setState(() {
        _isSyncing = false;
        _syncError = e;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isSyncing) {
      return const _FullscreenLoader(kde: 'synchronizace dat trenéra');
    }

    if (_syncError != null) {
      return _RetryableErrorCard(
        message: 'Chyba synchronizace coach dat:\n$_syncError',
        onRetry: _syncIfNeeded,
        icon: Icons.sync_problem,
      );
    }

    final coachSetupAsync = ref.watch(coachSetupProvider);

    return coachSetupAsync.when(
      loading: () => const _FullscreenLoader(kde: 'nastavení trenéra'),
      error: (e, _) => _FullscreenError(
        message: 'Chyba coach setupu: $e',
      ),
      data: (setup) {
        if (setup == null || !setup.isComplete) {
          return const CoachSetupScreen();
        }
        return CoachPinGate(
          pin: setup.securityPin,
          child: const CoachShell(),
        );
      },
    );
  }
}

class AppProviderInvalidation {
  static void invalidateAll(WidgetRef ref) {
    ref.invalidate(coachClientsControllerProvider);
    ref.invalidate(coachNotesControllerProvider);
    ref.invalidate(coachInbodyControllerProvider);
    ref.invalidate(coachCircumferenceControllerProvider);
    ref.invalidate(coachDiagnosticControllerProvider);
    ref.invalidate(coachGoalControllerProvider);
    ref.invalidate(trainingSessionProvider);
    ref.invalidate(dailyHistoryProvider);
    ref.invalidate(dailyIntakeProvider);
    ref.invalidate(coachSetupProvider);
    ref.invalidate(appointmentsProvider);
    ref.invalidate(passesProvider);
    ref.invalidate(paymentsProvider);
    ref.invalidate(savedMealPlansProvider);
    ref.invalidate(customFoodsProvider);
    ref.invalidate(healthProvider);
    ref.invalidate(sharedTrainingTemplatesProvider);
    ref.invalidate(customTrainingPlanProvider);
    ref.invalidate(activeClientIdProvider);
    ref.invalidate(coachBookingsProvider);
    ref.invalidate(seenBookingsProvider);
    ref.invalidate(coachBookingSyncProvider);
  }
}

class _FullscreenLoader extends StatefulWidget {
  const _FullscreenLoader({this.kde = ''});

  /// Co se právě načítá – na webu se ukáže pod kolečkem (ladění, kde se aplikace zasekne).
  final String kde;

  @override
  State<_FullscreenLoader> createState() => _FullscreenLoaderState();
}

class _FullscreenLoaderState extends State<_FullscreenLoader> {
  final _od = DateTime.now();
  Timer? _t;

  @override
  void initState() {
    super.initState();
    debugPrint('NAČÍTÁM -> ${widget.kde}');
    // na webu po 8 s ukázat, na čem to stojí (aby šlo poslat screenshot)
    if (kIsWeb) _t = Timer.periodic(const Duration(seconds: 2), (_) { if (mounted) setState(() {}); });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = DateTime.now().difference(_od).inSeconds;
    return Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          if (kIsWeb && s >= 8)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text('Načítám: ${widget.kde} ($s s)',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
            ),
        ]),
      ),
    );
  }
}

class _FullscreenError extends ConsumerWidget {
  final String message;

  const _FullscreenError({
    required this.message,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 40, color: colorScheme.error),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(color: colorScheme.onSurface),
              ),
              const SizedBox(height: 20),
              // Vždy cesta ven – nikdy nezůstat v pasti.
              OutlinedButton.icon(
                onPressed: () => switchToRoleSelect(context, ref),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Zpět na výběr režimu'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RetryableErrorCard extends ConsumerWidget {
  final String message;
  final VoidCallback onRetry;
  final IconData icon;

  const _RetryableErrorCard({
    required this.message,
    required this.onRetry,
    required this.icon,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 36,
                    color: colorScheme.error,
                  ),
                  const SizedBox(height: 12),

                  Text(
                    message,
                    textAlign: TextAlign.center,
                  ),

                  const SizedBox(height: 16),

                  FilledButton(
                    onPressed: onRetry,
                    child: Text(l10n.retry),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => switchToRoleSelect(context, ref),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('Zpět na výběr režimu'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
   }
  }
