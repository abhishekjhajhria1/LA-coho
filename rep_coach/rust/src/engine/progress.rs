//! Gamification: XP and levels, badges, personal records, streaks and
//! progressive-overload target suggestions, all computed from workout history.

use super::i18n::{tr_s, trf};
use std::collections::{BTreeMap, BTreeSet};

use super::exercises::{self, ALL};
use crate::api::types::{
    Badge, BadgeTier, ExerciseKind, PersonalRecord, ProgressReport, RecordKind, TargetSuggestion,
    WorkoutRewards, WorkoutStat,
};

fn is_timed(kind: ExerciseKind) -> bool {
    exercises::info(kind).is_timed
}

/// XP for one workout: reps (or hold seconds) scaled by form quality, plus
/// a completion bonus.
pub fn workout_xp(w: &WorkoutStat) -> u32 {
    let form = if w.reps > 0 {
        0.5 + (w.average_quality.clamp(0.0, 100.0) / 100.0)
    } else {
        1.0
    };
    let work = if is_timed(w.exercise) {
        w.hold_ms as f32 / 1000.0 * 1.5
    } else {
        w.reps as f32 * 2.0 * form
    };
    let did_something = w.reps > 0 || w.hold_ms > 0;
    work.round() as u32 + if did_something { 20 } else { 0 }
}

/// Cumulative XP needed to reach `level` (level 1 = 0 XP).
pub fn xp_for_level(level: u32) -> u32 {
    let n = level.saturating_sub(1);
    50 * n * (n + 1)
}

pub fn level_for_xp(xp: u32) -> u32 {
    let mut level = 1;
    while xp >= xp_for_level(level + 1) {
        level += 1;
    }
    level
}

pub fn level_name(level: u32) -> String {
    tr_s(match level {
        0..=2 => "Rookie",
        3..=5 => "Mover",
        6..=9 => "Athlete",
        10..=14 => "Beast",
        15..=19 => "Machine",
        _ => "Legend",
    })
}

/// Totals and aggregates the badge rules look at.
#[derive(Default)]
struct Totals {
    workouts: u32,
    reps: u32,
    hold_ms: u32,
    calories: f32,
    best_session_reps: u32,
    best_hold: BTreeMap<ExerciseKind, u32>,
    best_reps: BTreeMap<ExerciseKind, u32>,
    flawless: bool,
    exercises: BTreeSet<ExerciseKind>,
    early: bool,
    late: bool,
    best_streak: u32,
}

fn totals(history: &[WorkoutStat]) -> Totals {
    let mut t = Totals::default();
    for w in history {
        if w.reps == 0 && w.hold_ms == 0 {
            continue;
        }
        t.workouts += 1;
        t.reps += w.reps;
        t.hold_ms += w.hold_ms;
        t.calories += w.calories;
        t.best_session_reps = t.best_session_reps.max(w.reps);
        let r = t.best_reps.entry(w.exercise).or_insert(0);
        *r = (*r).max(w.reps);
        let h = t.best_hold.entry(w.exercise).or_insert(0);
        *h = (*h).max(w.hold_ms);
        t.flawless |= w.reps >= 10 && w.average_quality >= 95.0;
        t.exercises.insert(w.exercise);
        t.early |= w.local_hour < 7;
        t.late |= w.local_hour >= 22;
    }
    t.best_streak = streaks(history, i32::MAX).1;
    t
}

/// `(current, best)` streak of consecutive active days. The current streak
/// stays alive until the end of the day after the last workout.
fn streaks(history: &[WorkoutStat], today: i32) -> (u32, u32) {
    let days: BTreeSet<i32> = history
        .iter()
        .filter(|w| w.reps > 0 || w.hold_ms > 0)
        .map(|w| w.local_day)
        .collect();
    let mut best = 0;
    let mut run = 0;
    let mut prev: Option<i32> = None;
    for &d in &days {
        run = if prev == Some(d - 1) { run + 1 } else { 1 };
        best = best.max(run);
        prev = Some(d);
    }
    let current = match prev {
        Some(last) if last == today || last == today - 1 => run,
        Some(_) if today == i32::MAX => run,
        _ => 0,
    };
    (current, best)
}

struct BadgeRule {
    id: &'static str,
    name: &'static str,
    description: &'static str,
    tier: BadgeTier,
    progress: fn(&Totals) -> f32,
}

fn ratio(value: f32, goal: f32) -> f32 {
    (value / goal).clamp(0.0, 1.0)
}

fn flag(b: bool) -> f32 {
    if b {
        1.0
    } else {
        0.0
    }
}

fn reps_of(t: &Totals, k: ExerciseKind) -> f32 {
    t.best_reps.get(&k).copied().unwrap_or(0) as f32
}

fn hold_of(t: &Totals, k: ExerciseKind) -> f32 {
    t.best_hold.get(&k).copied().unwrap_or(0) as f32
}

const BADGES: &[BadgeRule] = &[
    BadgeRule {
        id: "first_workout",
        name: "First Rep",
        description: "Finish your first workout",
        tier: BadgeTier::Bronze,
        progress: |t| ratio(t.workouts as f32, 1.0),
    },
    BadgeRule {
        id: "streak_3",
        name: "On a Roll",
        description: "Work out 3 days in a row",
        tier: BadgeTier::Bronze,
        progress: |t| ratio(t.best_streak as f32, 3.0),
    },
    BadgeRule {
        id: "early_bird",
        name: "Early Bird",
        description: "Finish a workout before 7 am",
        tier: BadgeTier::Bronze,
        progress: |t| flag(t.early),
    },
    BadgeRule {
        id: "night_owl",
        name: "Night Owl",
        description: "Finish a workout after 10 pm",
        tier: BadgeTier::Bronze,
        progress: |t| flag(t.late),
    },
    BadgeRule {
        id: "half_century",
        name: "Half Century",
        description: "50 reps in a single workout",
        tier: BadgeTier::Silver,
        progress: |t| ratio(t.best_session_reps as f32, 50.0),
    },
    BadgeRule {
        id: "reps_1k",
        name: "1K Club",
        description: "1,000 lifetime reps",
        tier: BadgeTier::Silver,
        progress: |t| ratio(t.reps as f32, 1000.0),
    },
    BadgeRule {
        id: "iron_core",
        name: "Iron Core",
        description: "Hold a plank for 60 seconds",
        tier: BadgeTier::Silver,
        progress: |t| ratio(hold_of(t, ExerciseKind::Plank), 60_000.0),
    },
    BadgeRule {
        id: "streak_7",
        name: "Week Warrior",
        description: "Work out 7 days in a row",
        tier: BadgeTier::Silver,
        progress: |t| ratio(t.best_streak as f32, 7.0),
    },
    BadgeRule {
        id: "all_rounder",
        name: "All-Rounder",
        description: "Try 5 different exercises",
        tier: BadgeTier::Silver,
        progress: |t| ratio(t.exercises.len() as f32, 5.0),
    },
    BadgeRule {
        id: "furnace",
        name: "Furnace",
        description: "Burn 1,000 calories in total",
        tier: BadgeTier::Silver,
        progress: |t| ratio(t.calories, 1000.0),
    },
    BadgeRule {
        id: "century",
        name: "Century",
        description: "100 reps in a single workout",
        tier: BadgeTier::Gold,
        progress: |t| ratio(t.best_session_reps as f32, 100.0),
    },
    BadgeRule {
        id: "flawless",
        name: "Flawless",
        description: "10+ reps with a 95+ form score",
        tier: BadgeTier::Gold,
        progress: |t| flag(t.flawless),
    },
    BadgeRule {
        id: "push_machine",
        name: "Push Machine",
        description: "50 push-ups in one workout",
        tier: BadgeTier::Gold,
        progress: |t| ratio(reps_of(t, ExerciseKind::PushUp), 50.0),
    },
    BadgeRule {
        id: "bar_boss",
        name: "Bar Boss",
        description: "10 pull-ups in one workout",
        tier: BadgeTier::Gold,
        progress: |t| ratio(reps_of(t, ExerciseKind::PullUp), 10.0),
    },
    BadgeRule {
        id: "burpee_beast",
        name: "Burpee Beast",
        description: "25 burpees in one workout",
        tier: BadgeTier::Gold,
        progress: |t| ratio(reps_of(t, ExerciseKind::Burpee), 25.0),
    },
    BadgeRule {
        id: "titanium_core",
        name: "Titanium Core",
        description: "Hold a plank for 3 minutes",
        tier: BadgeTier::Gold,
        progress: |t| ratio(hold_of(t, ExerciseKind::Plank), 180_000.0),
    },
    BadgeRule {
        id: "quads_of_steel",
        name: "Quads of Steel",
        description: "Hold a wall sit for 90 seconds",
        tier: BadgeTier::Gold,
        progress: |t| ratio(hold_of(t, ExerciseKind::WallSit), 90_000.0),
    },
    BadgeRule {
        id: "committed",
        name: "Committed",
        description: "Finish 50 workouts",
        tier: BadgeTier::Gold,
        progress: |t| ratio(t.workouts as f32, 50.0),
    },
    BadgeRule {
        id: "reps_10k",
        name: "10K Legend",
        description: "10,000 lifetime reps",
        tier: BadgeTier::Legendary,
        progress: |t| ratio(t.reps as f32, 10_000.0),
    },
    BadgeRule {
        id: "streak_30",
        name: "Unstoppable",
        description: "Work out 30 days in a row",
        tier: BadgeTier::Legendary,
        progress: |t| ratio(t.best_streak as f32, 30.0),
    },
    BadgeRule {
        id: "completionist",
        name: "Completionist",
        description: "Do every exercise at least once",
        tier: BadgeTier::Legendary,
        progress: |t| ratio(t.exercises.len() as f32, ALL.len() as f32),
    },
];

fn badges(t: &Totals) -> Vec<Badge> {
    BADGES
        .iter()
        .map(|b| {
            let progress = (b.progress)(t);
            Badge {
                id: b.id.to_string(),
                name: tr_s(b.name),
                description: tr_s(b.description),
                tier: b.tier,
                unlocked: progress >= 1.0,
                progress,
            }
        })
        .collect()
}

/// Personal bests per exercise.
fn records(history: &[WorkoutStat]) -> Vec<PersonalRecord> {
    let mut best: BTreeMap<(ExerciseKind, u8), PersonalRecord> = BTreeMap::new();
    let mut offer = |r: PersonalRecord| {
        let key = (r.exercise, r.kind as u8);
        match best.get(&key) {
            Some(cur) if cur.value >= r.value => {}
            _ => {
                best.insert(key, r);
            }
        }
    };
    for w in history {
        if is_timed(w.exercise) {
            if w.hold_ms > 0 {
                offer(PersonalRecord {
                    exercise: w.exercise,
                    kind: RecordKind::LongestHold,
                    value: w.hold_ms as f32,
                    local_day: w.local_day,
                });
            }
        } else if w.reps > 0 {
            offer(PersonalRecord {
                exercise: w.exercise,
                kind: RecordKind::MostReps,
                value: w.reps as f32,
                local_day: w.local_day,
            });
            if w.reps >= 5 {
                offer(PersonalRecord {
                    exercise: w.exercise,
                    kind: RecordKind::BestForm,
                    value: w.average_quality.round(),
                    local_day: w.local_day,
                });
            }
        }
    }
    best.into_values().collect()
}

pub fn progress_report(history: &[WorkoutStat], today: i32) -> ProgressReport {
    let t = totals(history);
    let xp: u32 = history.iter().map(workout_xp).sum();
    let level = level_for_xp(xp);
    let (current, best) = streaks(history, today);
    let mut last_7 = vec![0u32; 7];
    for w in history {
        let age = today - w.local_day;
        if (0..7).contains(&age) {
            last_7[6 - age as usize] += w.reps;
        }
    }
    ProgressReport {
        total_workouts: t.workouts,
        total_reps: t.reps,
        total_hold_ms: t.hold_ms,
        total_calories: t.calories,
        xp,
        level,
        level_name: level_name(level).to_string(),
        xp_into_level: xp - xp_for_level(level),
        xp_for_next_level: xp_for_level(level + 1) - xp_for_level(level),
        current_streak_days: current,
        best_streak_days: best,
        badges: badges(&t),
        records: records(history),
        last_7_days_reps: last_7,
    }
}

/// Compares history before and after `workout` to find what it unlocked.
pub fn workout_rewards(
    before: &[WorkoutStat],
    workout: &WorkoutStat,
    today: i32,
) -> WorkoutRewards {
    let mut after = before.to_vec();
    after.push(workout.clone());

    let xp_before: u32 = before.iter().map(workout_xp).sum();
    let xp_gained = workout_xp(workout);
    let lvl_before = level_for_xp(xp_before);
    let lvl_after = level_for_xp(xp_before + xp_gained);

    let unlocked_before: BTreeSet<String> = badges(&totals(before))
        .into_iter()
        .filter(|b| b.unlocked)
        .map(|b| b.id)
        .collect();
    let new_badges = badges(&totals(&after))
        .into_iter()
        .filter(|b| b.unlocked && !unlocked_before.contains(&b.id))
        .collect();

    // A record only counts as "new" if it beats a previous effort.
    let old = records(before);
    let new_records = records(&after)
        .into_iter()
        .filter(|r| r.local_day == workout.local_day)
        .filter(|r| {
            old.iter()
                .find(|o| o.exercise == r.exercise && o.kind == r.kind)
                .is_some_and(|o| r.value > o.value)
        })
        .filter(|r| match r.kind {
            RecordKind::MostReps => r.value == workout.reps as f32,
            RecordKind::LongestHold => r.value == workout.hold_ms as f32,
            RecordKind::BestForm => r.value == workout.average_quality.round(),
        })
        .collect();

    WorkoutRewards {
        xp_gained,
        new_level: (lvl_after > lvl_before).then_some(lvl_after),
        new_badges,
        new_records,
        streak_days: streaks(&after, today).0,
    }
}

/// Progressive overload: nudge the target up after successful, clean sets.
pub fn suggest_target(history: &[WorkoutStat], exercise: ExerciseKind) -> TargetSuggestion {
    let info = exercises::info(exercise);
    let timed = info.is_timed;
    let last = history
        .iter()
        .filter(|w| w.exercise == exercise && (w.reps > 0 || w.hold_ms > 0))
        .max_by_key(|w| w.local_day);
    let Some(last) = last else {
        return TargetSuggestion {
            target: info.default_target,
            reason: tr_s("A good starting point for your first set."),
        };
    };
    let target = last.target.max(1);
    let achieved = if timed {
        last.hold_ms / 1000
    } else {
        last.reps
    };
    if timed {
        return if achieved >= target {
            TargetSuggestion {
                target: target + 5,
                reason: trf(
                    "You held {0} s last time. Let's go 5 seconds longer.",
                    &[achieved.to_string()],
                ),
            }
        } else {
            TargetSuggestion {
                target,
                reason: trf(
                    "Last time you reached {0} of {1} s. Same target, you've got this.",
                    &[achieved.to_string(), target.to_string()],
                ),
            }
        };
    }
    if achieved >= target && last.average_quality >= 80.0 {
        let step = ((target as f32) * 0.1).round().max(1.0) as u32;
        TargetSuggestion {
            target: target + step,
            reason: trf(
                "You hit {0} reps with {1}% form. Time to level up by {2}.",
                &[
                    achieved.to_string(),
                    format!("{:.0}", last.average_quality),
                    step.to_string(),
                ],
            ),
        }
    } else if achieved >= target {
        TargetSuggestion {
            target,
            reason: trf(
                "You hit your target, but form was {0}%. Keep the same reps and make them cleaner.",
                &[format!("{:.0}", last.average_quality)],
            ),
        }
    } else {
        TargetSuggestion {
            target,
            reason: trf(
                "You got {0} of {1} last time. Same target, you're close.",
                &[achieved.to_string(), target.to_string()],
            ),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn w(exercise: ExerciseKind, day: i32, reps: u32, quality: f32) -> WorkoutStat {
        WorkoutStat {
            exercise,
            local_day: day,
            local_hour: 18,
            reps,
            hold_ms: 0,
            average_quality: quality,
            duration_ms: 60_000,
            calories: 10.0,
            target: 10,
        }
    }

    fn hold(exercise: ExerciseKind, day: i32, ms: u32) -> WorkoutStat {
        WorkoutStat {
            hold_ms: ms,
            reps: 0,
            ..w(exercise, day, 0, 0.0)
        }
    }

    #[test]
    fn xp_and_levels() {
        assert_eq!(xp_for_level(1), 0);
        assert_eq!(xp_for_level(2), 100);
        assert_eq!(xp_for_level(3), 300);
        assert_eq!(level_for_xp(0), 1);
        assert_eq!(level_for_xp(99), 1);
        assert_eq!(level_for_xp(100), 2);
        assert_eq!(level_for_xp(1000), 5);
        // 10 reps at 100% form: 10 × 2 × 1.5 + 20 = 50.
        assert_eq!(workout_xp(&w(ExerciseKind::Squat, 0, 10, 100.0)), 50);
        // Sloppy reps earn less.
        assert!(workout_xp(&w(ExerciseKind::Squat, 0, 10, 40.0)) < 50);
        // 60 s plank: 90 + 20.
        assert_eq!(workout_xp(&hold(ExerciseKind::Plank, 0, 60_000)), 110);
        assert_eq!(workout_xp(&w(ExerciseKind::Squat, 0, 0, 0.0)), 0);
    }

    #[test]
    fn streak_counting() {
        let h: Vec<_> = [10, 11, 12, 14, 15]
            .iter()
            .map(|d| w(ExerciseKind::Squat, *d, 5, 90.0))
            .collect();
        assert_eq!(streaks(&h, 15), (2, 3));
        // Still alive the day after.
        assert_eq!(streaks(&h, 16), (2, 3));
        // Broken after a missed day.
        assert_eq!(streaks(&h, 17), (0, 3));
        assert_eq!(streaks(&[], 17), (0, 0));
    }

    #[test]
    fn badges_unlock() {
        let mut h = vec![w(ExerciseKind::PushUp, 1, 55, 96.0)];
        h.push(hold(ExerciseKind::Plank, 2, 65_000));
        let r = progress_report(&h, 2);
        let unlocked: Vec<&str> = r
            .badges
            .iter()
            .filter(|b| b.unlocked)
            .map(|b| b.id.as_str())
            .collect();
        for id in [
            "first_workout",
            "half_century",
            "iron_core",
            "push_machine",
            "flawless",
        ] {
            assert!(unlocked.contains(&id), "{id} missing from {unlocked:?}");
        }
        assert!(!unlocked.contains(&"century"));
        let century = r.badges.iter().find(|b| b.id == "century").unwrap();
        assert!((century.progress - 0.55).abs() < 1e-3);
        assert_eq!(r.total_reps, 55);
        assert_eq!(r.current_streak_days, 2);
        assert_eq!(r.last_7_days_reps, vec![0, 0, 0, 0, 0, 55, 0]);
    }

    #[test]
    fn rewards_report_new_badges_records_and_levels() {
        let before = vec![w(ExerciseKind::Squat, 1, 10, 90.0)];
        let better = w(ExerciseKind::Squat, 2, 30, 95.0);
        let r = workout_rewards(&before, &better, 2);
        assert!(r.xp_gained > 0);
        assert_eq!(r.streak_days, 2);
        let kinds: Vec<RecordKind> = r.new_records.iter().map(|p| p.kind).collect();
        assert!(kinds.contains(&RecordKind::MostReps), "{kinds:?}");
        assert!(kinds.contains(&RecordKind::BestForm), "{kinds:?}");
        assert!(r.new_badges.iter().all(|b| b.id != "first_workout"));
        assert_eq!(r.new_level, Some(2));

        // The very first workout earns a badge but no "record".
        let first = workout_rewards(&[], &w(ExerciseKind::Squat, 1, 10, 90.0), 1);
        assert!(first.new_records.is_empty());
        assert!(first.new_badges.iter().any(|b| b.id == "first_workout"));

        // A worse workout breaks no records.
        let worse = workout_rewards(&before, &w(ExerciseKind::Squat, 2, 5, 70.0), 2);
        assert!(worse.new_records.is_empty());
    }

    #[test]
    fn target_suggestions() {
        assert_eq!(suggest_target(&[], ExerciseKind::Squat).target, 12);
        let clean = vec![w(ExerciseKind::Squat, 1, 10, 90.0)];
        assert_eq!(suggest_target(&clean, ExerciseKind::Squat).target, 11);
        let sloppy = vec![w(ExerciseKind::Squat, 1, 10, 60.0)];
        assert_eq!(suggest_target(&sloppy, ExerciseKind::Squat).target, 10);
        let missed = vec![w(ExerciseKind::Squat, 1, 6, 90.0)];
        assert_eq!(suggest_target(&missed, ExerciseKind::Squat).target, 10);
        let plank = vec![WorkoutStat {
            target: 30,
            ..hold(ExerciseKind::Plank, 1, 32_000)
        }];
        assert_eq!(suggest_target(&plank, ExerciseKind::Plank).target, 35);
    }
}
