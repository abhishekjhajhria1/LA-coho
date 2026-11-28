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
}

/// A synthetic pose used by the in-app demo mode.
#[derive(Debug, Clone, PartialEq)]
pub struct DemoFrame {
    /// 33 landmarks x (x, y, z, likelihood), image pixel coordinates.
    pub landmarks: Vec<f32>,
    pub image_width: f32,
    pub image_height: f32,
}
