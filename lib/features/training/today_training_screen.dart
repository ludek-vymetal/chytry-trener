import '../common/missing_goal_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/training/progression/progression_decision.dart';
import '../../core/training/progression/progression_service.dart';
import '../../core/training/sessions/training_session.dart';
import '../../models/custom_training_plan.dart';
import '../../providers/coach/active_client_provider.dart';
import '../../providers/coach/custom_training_plan_provider.dart';
import '../../providers/slot_selection_provider.dart';
import '../../providers/training_session_provider.dart';
import '../../providers/user_profile_provider.dart';
import '../../services/custom_plan_week_service.dart';
import '../../services/custom_training_plan_mapper.dart';
import '../../services/today_training_service.dart';
import '../../l10n/app_localizations.dart';

import 'log_training_screen.dart' as bulk;
import 'training_log_screen.dart' as per_ex;
import 'training_setup_screen.dart';

class TodayTrainingScreen extends ConsumerWidget {
  const TodayTrainingScreen({super.key});

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year &&
      a.month == b.month &&
      a.day == b.day;

  Future<int?> _pickExerciseIndex(
    BuildContext context,
    List<String> names,
  ) {
    return showModalBottomSheet<int>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView.builder(
            itemCount: names.length,
            itemBuilder: (_, i) => ListTile(
              title: Text(names[i]),
              onTap: () => Navigator.pop(sheetContext, i),
            ),
          ),
        );
      },
    );
  }

  String _decisionMessage(
    ProgressDecision decision,
    AppLocalizations l10n,
  ) {
    final next = decision.nextWeightKg;
    final delta = decision.deltaKg;

    switch (decision.action) {
      case ProgressAction.increase:
        if (next != null && delta != null) {
          return '${decision.reason} '
              '${l10n.nextTimeWeight(
            next.toStringAsFixed(1),
            '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)}',
          )}';
        }

        return decision.reason;

      case ProgressAction.keep:
        if (next != null) {
          return '${decision.reason} '
              '${l10n.nextTimeKeepWeight(
            next.toStringAsFixed(1),
          )}';
        }

        return decision.reason;

      case ProgressAction.noData:
        return decision.reason;
    }
  }

  String _inlineRecommendationText(
    ProgressDecision decision,
    AppLocalizations l10n,
  ) {
    final next = decision.nextWeightKg;
    final delta = decision.deltaKg;

    switch (decision.action) {
      case ProgressAction.increase:
        if (next != null && delta != null) {
          return l10n.nextTimeWeight(
            next.toStringAsFixed(1),
            '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)}',
          );
        }

        return decision.reason;

      case ProgressAction.keep:
        if (next != null) {
          return l10n.nextTimeKeepWeight(
            next.toStringAsFixed(1),
          );
        }

        return decision.reason;

      case ProgressAction.noData:
        return decision.reason;
    }
  }

  Color _recommendationColor(
    BuildContext context,
    ProgressDecision decision,
  ) {
    final colorScheme = Theme.of(context).colorScheme;

    switch (decision.action) {
      case ProgressAction.increase:
        return colorScheme.primary;

      case ProgressAction.keep:
        return colorScheme.tertiary;

      case ProgressAction.noData:
        return colorScheme.onSurfaceVariant;
    }
  }

  int? _validIndex(int? index, int length) {
    if (index == null) return null;
    if (index < 0 || index >= length) return null;

    return index;
  }

  int? _defaultTodayDayIndex(int length) {
    if (length <= 0) return null;

    final weekday = DateTime.now().weekday;

    return (weekday - 1) % length;
  }

  int? _effectiveCustomDayIndex(
    CustomTrainingPlan plan,
  ) {
    final overrideIndex = _validIndex(
      plan.overrideDayIndex,
      plan.days.length,
    );

    if (overrideIndex != null) {
      return overrideIndex;
    }

    return _defaultTodayDayIndex(plan.days.length);
  }

  Future<void> _showPendingDayDialog({
    required BuildContext context,
    required WidgetRef ref,
    required CustomTrainingPlan plan,
    required AppLocalizations l10n,
  }) async {
    final pendingIndex = _validIndex(
      plan.pendingDayIndex,
      plan.days.length,
    );

    if (pendingIndex == null) return;

    final pendingDay = plan.days[pendingIndex];

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(l10n.pickSkippedDay),
          content: Text(
            l10n.pickSkippedDayDescription(
              pendingDay.name,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.of(dialogContext).pop();

                await ref
                    .read(
                      customTrainingPlanProvider.notifier,
                    )
                    .clearOverrideDayForPlan(
                      planId: plan.id,
                    );
              },
              child: Text(l10n.cancelChange),
            ),
            TextButton(
              onPressed: () async {
                Navigator.of(dialogContext).pop();

                await ref
                    .read(
                      customTrainingPlanProvider.notifier,
                    )
                    .clearPendingDayForPlan(
                      planId: plan.id,
                    );
              },
              child: Text(l10n.continueCurrent),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(dialogContext).pop();

                await ref
                    .read(
                      customTrainingPlanProvider.notifier,
                    )
                    .usePendingDayForPlan(
                      planId: plan.id,
                    );
              },
              child: Text(l10n.finishSkippedDay),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showDayPickerSheet({
    required BuildContext context,
    required WidgetRef ref,
    required CustomTrainingPlan activePlan,
    required AppLocalizations l10n,
  }) async {
    if (activePlan.days.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l10n.planHasNoDays,
          ),
        ),
      );

      return;
    }

    final selectedIndex =
        await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final colorScheme =
            Theme.of(context).colorScheme;

        return SafeArea(
          child: Padding(
            padding:
                const EdgeInsets.fromLTRB(
              16,
              8,
              16,
              16,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    MediaQuery.of(context)
                            .size
                            .height *
                        0.75,
              ),
              child: Column(
                mainAxisSize:
                    MainAxisSize.min,
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.selectTrainingDay,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight:
                          FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n
                        .selectTrainingDayDescription,
                    style: TextStyle(
                      color: colorScheme
                          .onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount:
                          activePlan.days.length,
                      itemBuilder:
                          (context, index) {
                        final day =
                            activePlan.days[index];

                        final isSelected =
                            activePlan
                                    .overrideDayIndex ==
                                index;

                        return ListTile(
                          contentPadding:
                              EdgeInsets.zero,
                          leading:
                              CircleAvatar(
                            child: Text(
                              '${index + 1}',
                            ),
                          ),
                          title: Text(
                            day.name,
                          ),
                          subtitle: Text(
                            day.exercises
                                    .isEmpty
                                ? l10n
                                    .noExercises
                                : '${day.exercises.length} cviků',
                          ),
                          trailing: isSelected
                              ? const Icon(
                                  Icons
                                      .check_circle,
                                )
                              : const Icon(
                                  Icons
                                      .chevron_right,
                                ),
                          onTap: () {
                            Navigator.of(
                              context,
                            ).pop(index);
                          },
                        );
                      },
                    ),
                  ),
                  if (activePlan
                          .overrideDayIndex !=
                      null) ...[
                    const SizedBox(
                      height: 8,
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(
                            context,
                          ).pop(-1);
                        },
                        child: Text(
                          l10n.returnOriginalDay,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );

    if (selectedIndex == null) return;

    final notifier = ref.read(
      customTrainingPlanProvider.notifier,
    );

    if (selectedIndex == -1) {
      await notifier.clearOverrideDayForPlan(
        planId: activePlan.id,
      );

      return;
    }

    // U plánů po týdnech se vynechaný trénink vrátí sám (je pořád
    // neodcvičený), takže dotaz „dodělat vynechaný den“ není potřeba.
    final scheduled = CustomPlanWeekService.compute(
          activePlan,
          ref.read(trainingSessionProvider),
          DateTime.now(),
        ) !=
        null;

    await notifier.setOverrideDayForPlan(
      planId: activePlan.id,
      dayIndex: selectedIndex,
      originalDayIndex: scheduled
          ? null
          : _defaultTodayDayIndex(
              activePlan.days.length,
            ),
    );
  }

  Widget _weekDoneScaffold({
    required BuildContext context,
    required WidgetRef ref,
    required CustomTrainingPlan plan,
    required PlanWeekStatus status,
    required DateTime today,
    required AppLocalizations l10n,
  }) {
    final cs = Theme.of(context).colorScheme;
    String fmt(DateTime d) => '${d.day}. ${d.month}.';

    return Scaffold(
      appBar: AppBar(title: Text(l10n.todayTraining)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Icon(Icons.emoji_events, size: 56, color: cs.primary),
                  const SizedBox(height: 12),
                  const Text(
                    'Tento týden máš odcvičeno',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Všechny tréninky plánu „${plan.name}“ na tento týden '
                    'jsou hotové (${status.doneCount}/${status.total}, '
                    '${fmt(status.weekStart)} – ${fmt(status.weekEnd)}). '
                    'Odpočinek je taky součást tréninku – svaly rostou '
                    'při regeneraci.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  if (status.missedLastWeek.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      status.missedLastWeek.length > 1
                          ? 'Z minulého týdne můžeš dodělat vynechané tréninky:'
                          : 'Z minulého týdne můžeš dodělat vynechaný trénink:',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    for (final i in status.missedLastWeek)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonalIcon(
                            icon: const Icon(Icons.replay),
                            label: Text(
                              'Dodělat: ${plan.days[i].name}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onPressed: () async {
                              final dayPlan = CustomTrainingPlanMapper
                                  .toWeeklyPlan(plan)[i];
                              await ref
                                  .read(trainingSessionProvider.notifier)
                                  .setCompletedIfAllLogged(
                                    date: today,
                                    baseSession: TrainingSession(
                                      date: today,
                                      dayPlan: dayPlan,
                                      entries: const [],
                                      completed: false,
                                    ),
                                  );
                            },
                          ),
                        ),
                      ),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    'Chceš si ještě zacvičit? Připravím ti lehké fullbody '
                    '(celé tělo, 2 série po 10 opakováních), které nenaruší '
                    'hlavní plán.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.fitness_center),
                      label: const Text('Vygenerovat fullbody navíc'),
                      onPressed: () async {
                        await ref
                            .read(trainingSessionProvider.notifier)
                            .setCompletedIfAllLogged(
                              date: today,
                              baseSession: TrainingSession(
                                date: today,
                                dayPlan:
                                    CustomPlanWeekService.bonusFullbody(today),
                                entries: const [],
                                completed: false,
                              ),
                            );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.list_alt),
                      label: Text(l10n.changeDay),
                      onPressed: () async {
                        // Výběr jiného dne plánu na dnešek (uloží se jako
                        // dnešní trénink, ne jako trvalá změna dne).
                        final i = await showModalBottomSheet<int>(
                          context: context,
                          showDragHandle: true,
                          builder: (c) => SafeArea(
                            child: ListView.builder(
                              shrinkWrap: true,
                              itemCount: plan.days.length,
                              itemBuilder: (_, k) => ListTile(
                                leading: CircleAvatar(child: Text('${k + 1}')),
                                title: Text(plan.days[k].name),
                                onTap: () => Navigator.of(c).pop(k),
                              ),
                            ),
                          ),
                        );
                        if (i == null) return;
                        await ref
                            .read(trainingSessionProvider.notifier)
                            .setCompletedIfAllLogged(
                              date: today,
                              baseSession: TrainingSession(
                                date: today,
                                dayPlan:
                                    CustomTrainingPlanMapper.toWeeklyPlan(plan)[i],
                                entries: const [],
                                completed: false,
                              ),
                            );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
  ) {
    final l10n =
        AppLocalizations.of(context)!;

    final colorScheme =
        Theme.of(context).colorScheme;

    final profile =
        ref.watch(userProfileProvider);

    final slotSelections =
        ref.watch(slotSelectionProvider);

    final activeClientAsync =
        ref.watch(activeClientIdProvider);

    final allCustomPlans =
        ref.watch(
      customTrainingPlanProvider,
    );

    if (profile == null ||
        profile.goal == null) {
      return MissingGoalScaffold(message: l10n.profileGoalRequired);
    }

    if (profile.trainingIntake == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(
            l10n.todayTraining,
          ),
        ),
                body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.trainingSetupRequired,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                const TrainingSetupScreen(),
                          ),
                        );
                      },
                      child: Text(
                        l10n.openTrainingSetup,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final history =
        ref.watch(trainingSessionProvider);

    final String? activeClientId =
        activeClientAsync.asData?.value;

    CustomTrainingPlan? activeCustomPlan;

    if (activeClientId != null) {
      for (final p in allCustomPlans) {
        if (p.clientId == activeClientId &&
            p.isActive) {
          activeCustomPlan = p;
          break;
        }
      }
    }

    final today = DateTime.now();

    TrainingSession? session;

    // Týdenní plánování vlastního plánu (28.11.2026): trénink na řadě
    // = první neodcvičený v aktuálním týdnu plánu, ne podle dne v týdnu.
    TrainingSession? storedToday;
    for (final s in history) {
      if (_sameDay(s.date, today)) {
        storedToday = s;
        break;
      }
    }

    final PlanWeekStatus? weekStatus = activeCustomPlan == null
        ? null
        : CustomPlanWeekService.compute(
            activeCustomPlan,
            history,
            today,
          );

    if (activeCustomPlan != null && weekStatus != null) {
      final plan = activeCustomPlan;
      final weeklyPlan = CustomTrainingPlanMapper.toWeeklyPlan(plan);
      var storedIndex = storedToday == null
          ? null
          : CustomPlanWeekService.dayIndexForSession(plan, storedToday);
      // Dnešní prázdný (nic nezapsaného) trénink ze špatného týdne plánu nedržet.
      if (storedToday != null &&
          storedIndex != null &&
          !storedToday.completed &&
          storedToday.entries.isEmpty &&
          !weekStatus.weekDayIndexes.contains(storedIndex) &&
          !weekStatus.missedLastWeek.contains(storedIndex)) {
        storedToday = null;
        storedIndex = null;
      }
      var overrideIndex = _validIndex(
        plan.overrideDayIndex,
        plan.days.length,
      );
      // Ručně zvolený den platí jen pro aktuální týden plánu (nebo dodělání
      // vynechaného z minulého týdne). Starý výběr z dřívějšího týdne by jinak
      // „visel“ navždy – např. 14.12. se ukazoval Týden 1 (22.11.–28.11.).
      if (overrideIndex != null &&
          !weekStatus.weekDayIndexes.contains(overrideIndex) &&
          !weekStatus.missedLastWeek.contains(overrideIndex)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          ref
              .read(customTrainingPlanProvider.notifier)
              .clearOverrideDayForPlan(planId: plan.id);
        });
        overrideIndex = null;
      }

      int? index;
      if (storedToday != null && storedIndex == null) {
        // Dnes už běží trénink mimo plán (fullbody navíc).
        session = storedToday;
      } else if (storedIndex != null) {
        index = storedIndex;
      } else if (overrideIndex != null &&
          !weekStatus.doneIndexes.contains(overrideIndex)) {
        index = overrideIndex;
      } else {
        if (overrideIndex != null) {
          // Ručně vybraný den je už odcvičený – výběr byl jen na jeden trénink.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            ref
                .read(customTrainingPlanProvider.notifier)
                .clearOverrideDayForPlan(planId: plan.id);
          });
        }
        index = weekStatus.nextIndex;
      }

      if (session == null && index != null && index < weeklyPlan.length) {
        session = TrainingSession(
          date: today,
          dayPlan: weeklyPlan[index],
          entries: const [],
          completed: false,
        );
      }

      if (session == null && weekStatus.weekDone) {
        return _weekDoneScaffold(
          context: context,
          ref: ref,
          plan: plan,
          status: weekStatus,
          today: today,
          l10n: l10n,
        );
      }
    } else if (activeCustomPlan != null) {
      final weeklyPlan =
          CustomTrainingPlanMapper.toWeeklyPlan(
        activeCustomPlan,
      );

      final customIndex =
          _effectiveCustomDayIndex(
        activeCustomPlan,
      );

      if (customIndex != null &&
          customIndex >= 0 &&
          customIndex < weeklyPlan.length) {
        session = TrainingSession(
          date: today,
          dayPlan: weeklyPlan[customIndex],
          entries: const [],
          completed: false,
        );
      } else {
        final customDay =
            CustomTrainingPlanMapper.pickDayForDate(
          activeCustomPlan,
          today,
        );

        if (customDay != null) {
          session = TrainingSession(
            date: today,
            dayPlan: customDay,
            entries: const [],
            completed: false,
          );
        }
      }
    } else {
      session =
          TodayTrainingService.buildTodaySession(
        profile,
        today,
        history: history,
        slotSelections: slotSelections,
      );
    }

    if (session == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(
            l10n.todayTrainingGenerationFailed,
          ),
        ),
      );
    }

    final todaySession = session;
    final day = todaySession.dayPlan;

    final sessions =
        ref.watch(trainingSessionProvider);

    TrainingSession? storedSession;

    for (final s in sessions) {
      if (_sameDay(
        s.date,
        todaySession.date,
      )) {
        storedSession = s;
        break;
      }
    }

    final usingCustomPlan =
        activeCustomPlan != null;

    final activePlanForPrompt =
        activeCustomPlan;

    final pendingIndex =
        activePlanForPrompt == null
            ? null
            : _validIndex(
                activePlanForPrompt
                    .pendingDayIndex,
                activePlanForPrompt
                    .days.length,
              );

    if (activePlanForPrompt != null &&
        pendingIndex != null) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) {
        if (!context.mounted) return;

        final route =
            ModalRoute.of(context);

        if (route != null &&
            !route.isCurrent) {
          return;
        }

        _showPendingDayDialog(
          context: context,
          ref: ref,
          plan: activePlanForPrompt,
          l10n: l10n,
        );
      });
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          l10n.todayTraining,
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding:
                  const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  if (usingCustomPlan)
                    Row(
                      crossAxisAlignment:
                          CrossAxisAlignment
                              .start,
                      children: [
                        Expanded(
                          child: Container(
                            margin:
                                const EdgeInsets
                                    .only(
                              bottom: 8,
                            ),
                            padding:
                                const EdgeInsets
                                    .symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration:
                                BoxDecoration(
                              color: colorScheme
                                  .primaryContainer,
                              borderRadius:
                                  BorderRadius
                                      .circular(
                                20,
                              ),
                            ),
                            child: Text(
                              '${l10n.customPlan}: ${activeCustomPlan.name}',
                              style: TextStyle(
                                color: colorScheme
                                    .onPrimaryContainer,
                                fontWeight:
                                    FontWeight
                                        .bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(
                          width: 8,
                        ),
                        TextButton(
                          onPressed: () async {
                            await _showDayPickerSheet(
                              context: context,
                              ref: ref,
                              activePlan:
                                  activeCustomPlan!,
                              l10n: l10n,
                            );
                          },
                          child: Text(
                            l10n.changeDay,
                          ),
                        ),
                      ],
                    ),
                  if (usingCustomPlan &&
                      activeCustomPlan
                              .overrideDayIndex !=
                          null)
                    Container(
                      width: double.infinity,
                      margin:
                          const EdgeInsets.only(
                        bottom: 8,
                      ),
                      padding:
                          const EdgeInsets.all(
                        10,
                      ),
                      decoration:
                          BoxDecoration(
                        color: colorScheme
                            .secondaryContainer
                            .withValues(
                              alpha: 0.7,
                            ),
                        borderRadius:
                            BorderRadius
                                .circular(
                          12,
                        ),
                      ),
                      child: Text(
                        l10n
                            .temporaryDifferentDay,
                        style: TextStyle(
                          color: colorScheme
                              .onSecondaryContainer,
                          fontWeight:
                              FontWeight.w600,
                        ),
                      ),
                    ),
                  Text(
                    '${day.dayLabel} – ${day.focus}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight:
                          FontWeight.bold,
                      color:
                          colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${l10n.dateLabel}: '
                    '${todaySession.date.day}.'
                    '${todaySession.date.month}.'
                    '${todaySession.date.year}',
                    style: TextStyle(
                      color: colorScheme
                          .onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
                    const SizedBox(height: 8),

          ...day.exercises.asMap().entries.map(
            (entry) {
              final i = entry.key;
              final e = entry.value;

              final exerciseKey =
                  e.exerciseId ?? e.name;

              final isLogged =
                  storedSession?.entries.any(
                        (x) =>
                            x.exerciseKey ==
                            exerciseKey,
                      ) ??
                      false;

              final weightText =
                  e.weightKg == null
                      ? null
                      : '${e.weightKg!.toStringAsFixed(1)} kg';

              final decision =
                  ProgressionService
                      .decideNextWeight(
                profile: profile,
                planned: e,
                history: history,
              );

              return Card(
                child: ListTile(
                  title: Text(
                    e.name,
                    style: TextStyle(
                      color:
                          colorScheme.onSurface,
                      fontWeight:
                          FontWeight.w600,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment
                            .start,
                    children: [
                      Text(
                        '${e.sets} × ${e.reps} | RIR ${e.rir}',
                        style: TextStyle(
                          color: colorScheme
                              .onSurfaceVariant,
                        ),
                      ),

                      const SizedBox(
                        height: 4,
                      ),

                      Text(
                        _inlineRecommendationText(
                          decision,
                          l10n,
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              FontWeight.w600,
                          color:
                              _recommendationColor(
                            context,
                            decision,
                          ),
                        ),
                      ),
                    ],
                  ),

                  trailing: Row(
                    mainAxisSize:
                        MainAxisSize.min,
                    children: [
                      if (weightText != null)
                        Padding(
                          padding:
                              const EdgeInsets
                                  .only(
                            right: 10,
                          ),
                          child: Text(
                            weightText,
                            style: TextStyle(
                              fontWeight:
                                  FontWeight
                                      .bold,
                              color: colorScheme
                                  .onSurface,
                            ),
                          ),
                        ),

                      if (isLogged)
                        Icon(
                          Icons.check_circle,
                          color:
                              colorScheme.primary,
                        )
                      else
                        TextButton(
                          onPressed:
                              () async {
                            final messenger =
                                ScaffoldMessenger.of(
                              context,
                            );

                            final navigator =
                                Navigator.of(
                              context,
                            );

                            final ex =
                                todaySession
                                    .dayPlan
                                    .exercises[i];

                            final result =
                                await navigator
                                    .push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    per_ex
                                        .TrainingLogScreen(
                                  todaySession:
                                      todaySession,
                                  exercise:
                                      ex,
                                ),
                              ),
                            );

                            if (!context
                                .mounted) {
                              return;
                            }

                            if (result
                                is ProgressDecision) {
                              messenger
                                  .showSnackBar(
                                SnackBar(
                                  content: Text(
                                    _decisionMessage(
                                      result,
                                      l10n,
                                    )
                                  ),
                                  backgroundColor:
                                      colorScheme
                                          .primary,
                                ),
                              );
                            } else if (result ==
                                true) {
                              messenger
                                  .showSnackBar(
                                SnackBar(
                                  content: Text(
                                    l10n
                                        .performanceSaved,
                                  ),
                                  backgroundColor:
                                      colorScheme
                                          .primary,
                                ),
                              );
                            }
                          },
                          child: Text(
                            l10n.log,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 8),

          Text(
            usingCustomPlan
                ? l10n.customTrainingFormat
                : l10n.defaultTrainingFormat,
            style: TextStyle(
              color: colorScheme
                  .onSurfaceVariant,
              fontSize: 12,
            ),
          ),

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed:
                  day.exercises.isEmpty
                      ? null
                      : () async {
                          final navigator =
                              Navigator.of(
                            context,
                          );

                          final idx =
                              await _pickExerciseIndex(
                            context,
                            day.exercises
                                .map(
                                  (e) => e.name,
                                )
                                .toList(),
                          );

                          if (idx == null) {
                            return;
                          }

                          if (!context.mounted) {
                            return;
                          }

                          final selected =
                              day.exercises[idx];

                          await navigator.push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  bulk
                                      .BulkLogTrainingScreen(
                                todaySession:
                                    todaySession,
                                exercise:
                                    selected,
                              ),
                            ),
                          );
                        },
              child: Text(
                l10n.logPerformance,
              ),
            ),
          ),
        ],
      ),
    );
  }
}