import 'package:nm_flat/core/domain/cycle_tracker.dart';
import 'package:nm_flat/core/time/dates.dart';
import 'package:nm_flat/core/ui/formatters.dart';
import 'package:nm_flat/l10n/gen/app_localizations.dart';

String cyclePhaseLabel(AppLocalizations l10n, CyclePhase phase) =>
    switch (phase) {
      CyclePhase.period => l10n.cyclePhasePeriod,
      CyclePhase.follicular => l10n.cyclePhaseFollicular,
      CyclePhase.fertile => l10n.cyclePhaseFertile,
      CyclePhase.ovulation => l10n.cyclePhaseOvulation,
      CyclePhase.luteal => l10n.cyclePhaseLuteal,
      CyclePhase.unknown => '',
    };

String cycleFlowLabel(AppLocalizations l10n, String flow) => switch (flow) {
  'spotting' => l10n.cycleFlowSpotting,
  'light' => l10n.cycleFlowLight,
  'heavy' => l10n.cycleFlowHeavy,
  _ => l10n.cycleFlowMedium,
};

String cyclePainLabel(AppLocalizations l10n, int level) => switch (level) {
  1 => l10n.cyclePainMild,
  2 => l10n.cyclePainModerate,
  3 => l10n.cyclePainSevere,
  _ => l10n.cyclePainNone,
};

String cycleMoodLabel(AppLocalizations l10n, String mood) => switch (mood) {
  'calm' => l10n.cycleMoodCalm,
  'happy' => l10n.cycleMoodHappy,
  'tired' => l10n.cycleMoodTired,
  'irritable' => l10n.cycleMoodIrritable,
  'anxious' => l10n.cycleMoodAnxious,
  'low' => l10n.cycleMoodLow,
  _ => '',
};

String cycleSymptomLabel(AppLocalizations l10n, String sym) => switch (sym) {
  'cramps' => l10n.cycleSymCramps,
  'headache' => l10n.cycleSymHeadache,
  'bloating' => l10n.cycleSymBloating,
  'fatigue' => l10n.cycleSymFatigue,
  'backache' => l10n.cycleSymBackache,
  'nausea' => l10n.cycleSymNausea,
  'acne' => l10n.cycleSymAcne,
  'cravings' => l10n.cycleSymCravings,
  'mood_swings' => l10n.cycleSymMoodSwings,
  _ => sym,
};

String formatCycleShortDate(String iso, AppLocalizations l10n) =>
    Formatters.safeDateFormat('d MMM', l10n.localeName).format(Dates.parse(iso));
