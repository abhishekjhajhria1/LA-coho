use flutter_rust_bridge::frb;

use crate::api::types::{ExerciseInfo, ExerciseKind};
use crate::engine::exercises;

/// All supported exercises, in display order.
#[frb(sync)]
pub fn list_exercises() -> Vec<ExerciseInfo> {
    exercises::ALL.iter().map(|k| exercises::info(*k)).collect()
}

#[frb(sync)]
pub fn exercise_info(kind: ExerciseKind) -> ExerciseInfo {
    exercises::info(kind)
}
