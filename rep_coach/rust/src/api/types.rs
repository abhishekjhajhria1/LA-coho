//! Plain data types shared between the Rust engine and Dart.
//!
//! Everything in this module is translated into Dart classes/enums by
//! `flutter_rust_bridge_codegen`, so keep these types free of public methods.

/// Exercises the coach knows how to count and assess.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum ExerciseKind {
    Squat,
    PushUp,
    BicepCurl,
    ShoulderPress,
    Lunge,
    JumpingJack,
    SitUp,
    LateralRaise,
    Plank,
    PullUp,
    TricepDip,
    GluteBridge,
    HighKnees,
    Burpee,
    MountainClimber,
    WallSit,
}

/// Groups exercises in the UI.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum ExerciseCategory {
    Legs,
    UpperBody,
    Core,
    Cardio,
}

/// Which side of the body a rep was performed with.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Limb {
    /// Both sides together, or not a per-side exercise.
    Both,
    Left,
    Right,
}

/// How the user is (or should be) oriented relative to the camera.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CameraView {
    /// Body seen from the side (profile).
    Side,
    /// Body facing the camera.
    Front,
    /// Somewhere in between.
    Angled,
    /// Not enough landmarks to tell.
    Unknown,
}

/// Where the user is within a repetition (or a timed hold).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RepPhase {
    /// Not yet in the start position; nothing will be counted.
    Waiting,
    /// In the start position, ready for the next rep.
    Rest,
    /// Moving away from the start position.
    Moving,
    /// Past the point where the rep counts.
    Peak,
    /// Coming back to the start position.
    Returning,
    /// Timed exercise: holding with good form (the clock runs).
    Holding,
    /// Timed exercise: in position but form has broken (the clock is paused).
    HoldPaused,
}

/// How well the person is visible to the pose detector.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrackingState {
    /// No person detected.
    NoPerson,
    /// A person is detected but the joints this exercise needs are not visible.
    PartialBody,
    /// All required joints are visible.
    Tracking,
}

/// Everything the coach can say.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum CueKind {
    // Setup
    StepIntoFrame,
    FullBodyNotVisible,
    TurnSideways,
    FaceCamera,
    GetIntoPosition,
    Ready,
    // Range of motion & tempo
    NotDeepEnough,
    NotFullyExtended,
    TooFast,
    LoweringTooFast,
    // Exercise-specific form
    ChestDropping,
    KneesCaving,
    HipsSagging,
    HipsPiking,
    ElbowsDrifting,
    BodySwinging,
    UnevenArms,
    RaisedTooHigh,
    TorsoLeaning,
    FeetTooNarrow,
    ChinBelowBar,
    // Encouragement
    GreatForm,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CueSeverity {
    Info,
    Warning,
    Positive,
}

/// A spoken/visual coaching message.
#[derive(Debug, Clone, PartialEq)]
pub struct CoachCue {
    pub kind: CueKind,
    pub message: String,
    pub severity: CueSeverity,
}

/// Emitted on the frame where a repetition is completed.
#[derive(Debug, Clone, PartialEq)]
pub struct RepEvent {
    /// 1-based number of this rep in the session.
    pub rep_number: u32,
    pub duration_ms: u32,
    /// 0..=100 form score for this rep.
    pub quality: u8,
    /// Whether the rep reached the full target range of motion.
    pub full_range: bool,
    /// Form problems observed during this rep.
    pub issues: Vec<CueKind>,
    /// Time from leaving the start position to the far end of the movement.
    pub out_ms: u32,
    /// Time from the far end back to the start position.
    pub return_ms: u32,
    /// Range of motion reached, 100 = full target depth.
    pub range_pct: u8,
    /// Which side performed the rep (per-side exercises).
    pub limb: Limb,
}

/// Result of processing one camera frame.
#[derive(Debug, Clone, PartialEq)]
pub struct FrameFeedback {
    pub reps: u32,
    pub phase: RepPhase,
    /// 0 = start position, 1 = full range of motion reached.
    pub progress: f32,
    pub tracking: TrackingState,
    pub view: CameraView,
    /// The smoothed joint angle (degrees) driving the counter, if visible.
    pub signal_angle: Option<f32>,
    /// Set on the frame a rep is completed.
    pub rep_event: Option<RepEvent>,
    /// New cues to show / speak (already rate-limited).
    pub cues: Vec<CoachCue>,
    /// Form problems detected right now (for on-screen highlighting).
    pub active_issues: Vec<CueKind>,
    /// Timed exercises: good-form time accumulated so far.
    pub hold_ms: u32,
}

/// Tuning knobs for a session.
#[derive(Debug, Clone, PartialEq)]
pub struct SessionConfig {
    /// Minimum landmark likelihood (0..1) for a joint to be trusted.
    pub min_likelihood: f32,
    /// Minimum time between two cues of the same kind.
    pub cue_cooldown_ms: u32,
    /// Whether reps that miss the target depth (but pass the counting
    /// threshold) still count. Partial reps that never reach the counting
    /// threshold are never counted.
    pub count_shallow_reps: bool,
}

#[derive(Debug, Clone, PartialEq)]
pub struct IssueCount {
    pub kind: CueKind,
    pub count: u32,
    pub message: String,
}

/// End-of-session statistics.
#[derive(Debug, Clone, PartialEq)]
pub struct SessionSummary {
    pub exercise: ExerciseKind,
    pub reps: u32,
    pub full_range_reps: u32,
    /// Attempts that never reached the counting threshold.
    pub partial_reps: u32,
    /// Mean rep quality (0..100); 0 when there are no reps.
    pub average_quality: f32,
    pub average_rep_ms: u32,
    pub fastest_rep_ms: u32,
    pub slowest_rep_ms: u32,
    /// Timed exercises: total good-form hold time.
    pub hold_ms: u32,
    /// Timed exercises: longest uninterrupted good-form hold.
    pub best_hold_ms: u32,
    /// Time from first getting into position to the last processed frame.
    pub active_ms: u32,
    /// Form problems, most frequent first.
    pub issues: Vec<IssueCount>,
    pub rep_qualities: Vec<u8>,
    /// Personalised advice based on the most frequent problems.
    pub tips: Vec<String>,
    /// Per-side exercises: reps done with each side (0 otherwise).
    pub left_reps: u32,
    pub right_reps: u32,
    /// Mean duration of the outward / return halves of each rep.
    pub average_out_ms: u32,
    pub average_return_ms: u32,
    /// Mean range of motion (100 = full target depth).
    pub average_range_pct: f32,
}

/// Static description of an exercise for the UI.
#[derive(Debug, Clone, PartialEq)]
pub struct ExerciseInfo {
    pub kind: ExerciseKind,
    pub name: String,
    pub tagline: String,
    pub muscles: Vec<String>,
    /// Best camera placement for accurate tracking.
    pub camera_view: CameraView,
    pub camera_tip: String,
    pub steps: Vec<String>,
    pub tips: Vec<String>,
    /// True for holds (plank) measured in seconds instead of reps.
    pub is_timed: bool,
    /// Suggested reps per set, or seconds for timed exercises.
    pub default_target: u32,
    pub category: ExerciseCategory,
    /// Metabolic equivalent used for calorie estimates.
    pub met: f32,
    /// Reps are counted for each side separately (high knees, curls).
    pub counts_per_side: bool,
}

/// A synthetic pose used by the in-app demo mode.
#[derive(Debug, Clone, PartialEq)]
pub struct DemoFrame {
    /// 33 landmarks x (x, y, z, likelihood), image pixel coordinates.
    pub landmarks: Vec<f32>,
    pub image_width: f32,
    pub image_height: f32,
}

// ───────────────────────────── Health & wearables ─────────────────────────────

/// A decoded Bluetooth Heart Rate Measurement (GATT characteristic 0x2A37).
#[derive(Debug, Clone, PartialEq)]
pub struct HeartRateReading {
    pub bpm: u16,
    /// `None` when the sensor doesn't report skin contact.
    pub contact: Option<bool>,
    /// Cumulative energy expended in kilojoules, if reported.
    pub energy_kj: Option<u16>,
    /// Beat-to-beat (RR) intervals in milliseconds, if reported.
    pub rr_intervals_ms: Vec<f32>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Sex {
    Male,
    Female,
    Unspecified,
}

/// Heart-rate statistics for a workout.
#[derive(Debug, Clone, PartialEq)]
pub struct HeartRateStats {
    pub average_bpm: f32,
    pub max_bpm: u16,
    pub min_bpm: u16,
    /// Time spent in zones 1..=5 (index 0 = zone 1).
    pub zone_ms: Vec<u32>,
    /// Edwards training impulse (zone-weighted minutes).
    pub training_load: f32,
    pub samples: u32,
}

/// Inputs for a calorie estimate.
#[derive(Debug, Clone, PartialEq)]
pub struct CalorieInput {
    pub met: f32,
    pub active_ms: u32,
    pub weight_kg: f32,
    pub age: u32,
    pub sex: Sex,
    /// Average heart rate during the workout, if a sensor was connected.
    pub average_bpm: Option<f32>,
}

/// Wearable / health-app data used for the daily readiness score.
#[derive(Debug, Clone, PartialEq)]
pub struct ReadinessInput {
    pub resting_hr: Option<f32>,
    /// Typical resting heart rate (e.g. 30-day average).
    pub resting_hr_baseline: Option<f32>,
    /// Heart-rate variability (SDNN or RMSSD, ms).
    pub hrv_ms: Option<f32>,
    pub hrv_baseline_ms: Option<f32>,
    /// Sleep last night, in hours.
    pub sleep_hours: Option<f32>,
    /// Training load over the last 7 days.
    pub load_7d: f32,
    /// Average weekly training load over the last 28 days.
    pub load_28d_weekly_avg: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReadinessLevel {
    /// Not enough data to say.
    Unknown,
    /// Recovery day recommended.
    Recover,
    /// Train normally.
    Steady,
    /// Fully recovered: a good day to push.
    Push,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Readiness {
    /// 0..=100, 0 when `level` is `Unknown`.
    pub score: u8,
    pub level: ReadinessLevel,
    pub headline: String,
    pub advice: String,
    /// Plain-language reasons behind the score.
    pub factors: Vec<String>,
}

// ───────────────────────────── Progress & achievements ─────────────────────────────

/// A finished workout as seen by the progress engine.
#[derive(Debug, Clone, PartialEq)]
pub struct WorkoutStat {
    pub exercise: ExerciseKind,
    /// Days since 1970-01-01 in the user's local time zone.
    pub local_day: i32,
    /// Local hour of day (0..=23) when the workout started.
    pub local_hour: u8,
    pub reps: u32,
    pub hold_ms: u32,
    pub average_quality: f32,
    pub duration_ms: u32,
    pub calories: f32,
    /// The rep or seconds target the user set.
    pub target: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum BadgeTier {
    Bronze,
    Silver,
    Gold,
    Legendary,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Badge {
    pub id: String,
    pub name: String,
    pub description: String,
    pub tier: BadgeTier,
    pub unlocked: bool,
    /// 0..=1 progress towards unlocking.
    pub progress: f32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RecordKind {
    MostReps,
    LongestHold,
    BestForm,
}

#[derive(Debug, Clone, PartialEq)]
pub struct PersonalRecord {
    pub exercise: ExerciseKind,
    pub kind: RecordKind,
    /// Reps, milliseconds or form score depending on `kind`.
    pub value: f32,
    pub local_day: i32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ProgressReport {
    pub total_workouts: u32,
    pub total_reps: u32,
    pub total_hold_ms: u32,
    pub total_calories: f32,
    pub xp: u32,
    pub level: u32,
    pub level_name: String,
    pub xp_into_level: u32,
    pub xp_for_next_level: u32,
    pub current_streak_days: u32,
    pub best_streak_days: u32,
    pub badges: Vec<Badge>,
    pub records: Vec<PersonalRecord>,
    /// Reps per day for the last 7 days, oldest first (today last).
    pub last_7_days_reps: Vec<u32>,
}

/// What a just-finished workout unlocked.
#[derive(Debug, Clone, PartialEq)]
pub struct WorkoutRewards {
    pub xp_gained: u32,
    pub new_level: Option<u32>,
    pub new_badges: Vec<Badge>,
    pub new_records: Vec<PersonalRecord>,
    pub streak_days: u32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct TargetSuggestion {
    pub target: u32,
    pub reason: String,
}
