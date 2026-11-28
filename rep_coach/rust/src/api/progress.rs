use flutter_rust_bridge::frb;

use crate::api::types::*;
use crate::engine::progress;

/// Levels, badges, records and streaks for the whole history.
/// `today` is days since 1970-01-01 in local time.
#[frb(sync)]
pub fn progress_report(history: Vec<WorkoutStat>, today: i32) -> ProgressReport {
    progress::progress_report(&history, today)
}

/// What `workout` unlocked compared with `history` (which must not include it).
#[frb(sync)]
pub fn workout_rewards(
    history: Vec<WorkoutStat>,
    workout: WorkoutStat,
    today: i32,
) -> WorkoutRewards {
    progress::workout_rewards(&history, &workout, today)
}

/// Suggested target for the next set of `exercise`.
#[frb(sync)]
pub fn suggest_target(history: Vec<WorkoutStat>, exercise: ExerciseKind) -> TargetSuggestion {
    progress::suggest_target(&history, exercise)
}
