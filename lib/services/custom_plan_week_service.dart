import '../core/training/sessions/training_session.dart';
import '../core/training/training_plan_models.dart';
import '../models/custom_training_plan.dart';

/// Stav aktuálního týdne vlastního plánu: které tréninky do týdne patří,
/// které už jsou odcvičené a který je na řadě.
///
/// Pravidla (28.11.2026, Luděk):
/// - Plán jde podle kalendáře. Týden plánu se pozná z názvu dne
///   („Týden 3 (06.12.2026 – 12.12.2026) – …“). Plán bez týdnů (max. 7 dní)
///   je týdenní cyklus pondělí–neděle.
/// - Na řadě je první trénink týdne, který ještě není odcvičený – nezáleží
///   na dni v týdnu. Vynechané tréninky propadnou, v novém týdnu se začíná
///   jeho prvním tréninkem.
/// - Když je týden splněný, aplikace to oznámí, nabídne dodělat trénink
///   vynechaný minulý týden (pokud nějaký je) a lehké fullbody navíc
///   (celé tělo, 2 série po 10 opakováních).
class PlanWeekStatus {
  /// Indexy dnů plánu, které patří do aktuálního týdne (v pořadí).
  final List<int> weekDayIndexes;

  /// Z nich už odcvičené.
  final Set<int> doneIndexes;

  /// Trénink na řadě (`null` = týden je splněný).
  final int? nextIndex;

  final DateTime weekStart;
  final DateTime weekEnd;

  /// Tréninky minulého týdne plánu, které se neodcvičily a ještě
  /// se nedodělaly – nabídnou se, když je aktuální týden splněný.
  final List<int> missedLastWeek;

  const PlanWeekStatus({
    required this.weekDayIndexes,
    required this.doneIndexes,
    required this.nextIndex,
    required this.weekStart,
    required this.weekEnd,
    this.missedLastWeek = const [],
  });

  bool get weekDone => nextIndex == null && weekDayIndexes.isNotEmpty;
  int get total => weekDayIndexes.length;
  int get doneCount => doneIndexes.length;
}

class CustomPlanWeekService {
  static final _weekRe = RegExp(
    r'Týden\s+\d+\s*\(\s*(\d{1,2})\.(\d{1,2})\.(\d{4})\s*[–-]\s*'
    r'(\d{1,2})\.(\d{1,2})\.(\d{4})\s*\)',
  );

  static DateTime _d(DateTime x) => DateTime(x.year, x.month, x.day);

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Trénink se počítá jako odcvičený, když je dokončený nebo je v něm
  /// zapsaný aspoň jeden cvik.
  static bool _counts(TrainingSession s) => s.completed || s.entries.isNotEmpty;

  /// Vrátí `null`, když plán nejde naplánovat po týdnech (plán bez týdnů
  /// s více než 7 dny) – pak platí původní chování.
  static PlanWeekStatus? compute(
    CustomTrainingPlan plan,
    List<TrainingSession> history,
    DateTime now,
  ) {
    if (plan.days.isEmpty) return null;
    final today = _d(now);

    // 1) Týdny z názvů dnů.
    final groups = <({DateTime start, DateTime end, List<int> idx})>[];
    for (var i = 0; i < plan.days.length; i++) {
      final m = _weekRe.firstMatch(plan.days[i].name);
      if (m == null) continue;
      final start = DateTime(
        int.parse(m.group(3)!),
        int.parse(m.group(2)!),
        int.parse(m.group(1)!),
      );
      final end = DateTime(
        int.parse(m.group(6)!),
        int.parse(m.group(5)!),
        int.parse(m.group(4)!),
      );
      if (groups.isNotEmpty &&
          _sameDay(groups.last.start, start) &&
          _sameDay(groups.last.end, end)) {
        groups.last.idx.add(i);
      } else {
        groups.add((start: start, end: end, idx: [i]));
      }
    }

    List<int> week;
    DateTime weekStart;
    DateTime weekEnd;
    List<int> prevWeek = const [];
    DateTime? prevStart;
    DateTime? prevEnd;
    final dated = groups.isNotEmpty;

    if (dated) {
      var gi = 0;
      if (!today.isBefore(groups.first.start)) {
        gi = groups.length - 1;
        for (var k = 0; k < groups.length; k++) {
          final x = groups[k];
          if (!today.isBefore(x.start) && !today.isAfter(x.end)) {
            gi = k;
            break;
          }
        }
      }
      final g = groups[gi];
      week = g.idx;
      weekStart = g.start;
      weekEnd = g.end;
      if (gi > 0) {
        prevWeek = groups[gi - 1].idx;
        prevStart = groups[gi - 1].start;
        prevEnd = groups[gi - 1].end;
      }
    } else if (plan.days.length <= 7) {
      week = List<int>.generate(plan.days.length, (i) => i);
      weekStart = today.subtract(Duration(days: today.weekday - 1));
      weekEnd = weekStart.add(const Duration(days: 6));
      prevWeek = week;
      prevStart = weekStart.subtract(const Duration(days: 7));
      prevEnd = weekStart.subtract(const Duration(days: 1));
    } else {
      return null;
    }

    // 2) Co už je v daném týdnu odcvičené (podle názvu dne v historii).
    Set<int> doneIn(List<int> idx, DateTime from, DateTime to) {
      final done = <int>{};
      for (final s in history) {
        final d = _d(s.date);
        if (d.isBefore(from) || d.isAfter(to)) continue;
        if (!_counts(s)) continue;
        for (final i in idx) {
          if (!done.contains(i) && plan.days[i].name == s.dayPlan.focus) {
            done.add(i);
            break;
          }
        }
      }
      return done;
    }

    final done = doneIn(week, weekStart, weekEnd);

    // 3) Vynechané minulý týden, které se ještě nedodělaly.
    var missed = <int>[];
    if (prevStart != null && prevEnd != null && prevWeek.isNotEmpty) {
      final prevDone = doneIn(prevWeek, prevStart, prevEnd);
      missed = [for (final i in prevWeek) if (!prevDone.contains(i)) i];
      if (dated) {
        // Dodělaný = odcvičený kdykoli po konci minulého týdne.
        final pe = prevEnd;
        missed.removeWhere((i) => history.any((s) =>
            _counts(s) &&
            _d(s.date).isAfter(pe) &&
            s.dayPlan.focus == plan.days[i].name));
      } else {
        // Týdenní cyklus má stejné názvy každý týden – dodělané poznáme
        // podle tréninků navíc v tomto týdnu.
        final names = {for (final d in plan.days) d.name};
        final countThisWeek = history.where((s) {
          final d = _d(s.date);
          return !d.isBefore(weekStart) &&
              !d.isAfter(weekEnd) &&
              _counts(s) &&
              names.contains(s.dayPlan.focus);
        }).length;
        final extra = countThisWeek - done.length;
        if (extra > 0) {
          missed = missed.skip(extra).toList();
        }
      }
    }

    int? next;
    for (final i in week) {
      if (!done.contains(i)) {
        next = i;
        break;
      }
    }

    return PlanWeekStatus(
      weekDayIndexes: week,
      doneIndexes: done,
      nextIndex: next,
      weekStart: weekStart,
      weekEnd: weekEnd,
      missedLastWeek: missed,
    );
  }

  /// Index dne plánu, ke kterému patří uložený trénink (podle názvu).
  static int? dayIndexForSession(
    CustomTrainingPlan plan,
    TrainingSession session,
  ) {
    for (var i = 0; i < plan.days.length; i++) {
      if (plan.days[i].name == session.dayPlan.focus) return i;
    }
    return null;
  }

  static const bonusLabel = 'Navíc';

  /// Lehké fullbody navíc (2 série po 10), když je týden plánu splněný. Dvě varianty
  /// se střídají podle data, aby se neopakoval pořád stejný trénink.
  static TrainingDayPlan bonusFullbody(DateTime date) {
    const note = 'Trénink navíc – lehký, ať nenarušíš hlavní plán. '
        'Nech 3 opakování v rezervě, žádné selhání.';

    PlannedExercise ex(String id, String name, {String reps = '10'}) =>
        PlannedExercise(
          name: name,
          exerciseId: id,
          sets: '2',
          reps: reps,
          rir: '3',
          note: note,
        );

    final variantA = _d(date).difference(DateTime(2026)).inDays.isEven;

    final exercises = variantA
        ? [
            ex('leg_press', 'Leg press'),
            ex('db_bench', 'Tlaky s jednoručkami na rovné lavici'),
            ex('seated_cable_row', 'Přítahy spodní kladky vsedě'),
            ex('hamstring_curl', 'Zakopávání na stroji'),
            ex('db_shoulder_press', 'Tlaky s jednoručkami nad hlavu'),
            ex('plank', 'Plank (prkno)', reps: '30 s'),
          ]
        : [
            ex('split_squat', 'Výpady / split squat', reps: '10 na nohu'),
            ex('incline_db_press', 'Tlaky s jednoručkami na šikmé lavici'),
            ex('lat_pulldown', 'Stahování horní kladky k hrudníku'),
            ex('hip_thrust', 'Hip thrust'),
            ex('lateral_raise', 'Upažování s jednoručkami', reps: '10'),
            ex('cable_crunch', 'Zkracovačky na kladce', reps: '10'),
          ];

    return TrainingDayPlan(
      dayLabel: bonusLabel,
      focus: 'Fullbody navíc (${variantA ? 'A' : 'B'})',
      exercises: exercises,
    );
  }
}
