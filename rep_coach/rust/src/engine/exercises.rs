//! Exercise catalogue: counting thresholds, camera placement, coaching text.
//!
//! Thresholds are joint angles in degrees measured in the 2D image plane.
//! They were chosen to be forgiving for beginners while still rejecting
//! obviously partial reps; tweak them here if you want a stricter coach.

use crate::api::types::{
    CameraView, CueKind, CueSeverity, ExerciseCategory, ExerciseInfo, ExerciseKind,
};

pub const ALL: [ExerciseKind; 16] = [
    ExerciseKind::Squat,
    ExerciseKind::PushUp,
    ExerciseKind::BicepCurl,
    ExerciseKind::ShoulderPress,
    ExerciseKind::Lunge,
    ExerciseKind::JumpingJack,
    ExerciseKind::SitUp,
    ExerciseKind::LateralRaise,
    ExerciseKind::Plank,
    ExerciseKind::PullUp,
    ExerciseKind::TricepDip,
    ExerciseKind::GluteBridge,
    ExerciseKind::HighKnees,
    ExerciseKind::Burpee,
    ExerciseKind::MountainClimber,
    ExerciseKind::WallSit,
];

/// Which measurement drives the rep counter.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Signal {
    /// Mean knee angle of both legs.
    KneeAvg,
    /// The more bent knee (lunges alternate legs).
    KneeMin,
    /// Mean elbow angle of both arms.
    ElbowAvg,
    /// Each arm counted on its own channel (alternating or together).
    ElbowPerArm,
    /// Mean shoulder–hip–knee angle.
    HipAvg,
    /// Each leg's shoulder–hip–knee angle on its own channel (knee drives).
    HipPerLeg,
    /// Mean hip–shoulder–elbow angle (arm elevation).
    ShoulderAvg,
    /// Torso angle from vertical, capped at 45° unless the legs are straight:
    /// only a real plank (not a deep squat) reaches the far end. Burpees.
    PlankDepth,
}

impl Signal {
    pub fn channels(self) -> usize {
        match self {
            Signal::ElbowPerArm | Signal::HipPerLeg => 2,
            _ => 1,
        }
    }
}

/// Which half of the rep is the lowering (eccentric) phase.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Eccentric {
    /// Moving away from the start is the lowering (squat, push-up).
    Out,
    /// Coming back to the start is the lowering (curl, press, pull-up).
    Return,
    /// No meaningful lowering phase (jumping jacks, high knees).
    None,
}

/// Rep counting parameters. "Rest" is the start position of the movement and
/// "peak" the far end (bottom of a squat, top of a press).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RepSpec {
    pub signal: Signal,
    /// True when the start position has the *larger* value (e.g. standing
    /// in a squat, straight arms in a push-up).
    pub rest_high: bool,
    /// Coming back past this value finishes a rep.
    pub rest: f32,
    /// Passing this value counts as an attempt (used for "go deeper").
    pub partial: f32,
    /// Passing this value makes the rep count.
    pub peak: f32,
    /// Full range of motion at the peak end.
    pub target: f32,
    /// Full range of motion at the start end (lockout), if checked.
    pub rest_target: Option<f32>,
    /// Shorter "reps" are treated as noise.
    pub min_rep_ms: u32,
    /// Reps faster than this get a "slow down" cue (0 = never).
    pub fast_rep_ms: u32,
    pub eccentric: Eccentric,
    /// Lowering faster than this gets a "control the way down" cue (0 = never).
    pub min_eccentric_ms: u32,
    /// Two channels finishing together count as one rep (curling both arms
    /// at once). When false every channel's rep counts (high knees).
    pub merge_channels: bool,
}

impl RepSpec {
    /// Is `v` further towards the peak than `threshold`?
    pub fn beyond(&self, v: f32, threshold: f32) -> bool {
        if self.rest_high {
            v < threshold
        } else {
            v > threshold
        }
    }

    /// Is `v` at least as far towards the peak as `threshold`?
    pub fn reached(&self, v: f32, threshold: f32) -> bool {
        if self.rest_high {
            v <= threshold
        } else {
            v >= threshold
        }
    }

    /// Is `v` back in the start zone?
    pub fn in_rest(&self, v: f32) -> bool {
        !self.beyond(v, self.rest)
    }

    /// Returns whichever of the two values is further towards the peak.
    pub fn deeper(&self, a: f32, b: f32) -> f32 {
        if self.beyond(a, b) {
            a
        } else {
            b
        }
    }

    /// Returns whichever of the two values is further towards the start.
    pub fn shallower(&self, a: f32, b: f32) -> f32 {
        if self.beyond(a, b) {
            b
        } else {
            a
        }
    }

    /// 0 at the rest threshold, 1 at the target depth.
    pub fn progress(&self, v: f32) -> f32 {
        let span = self.target - self.rest;
        if span.abs() < f32::EPSILON {
            return 0.0;
        }
        ((v - self.rest) / span).clamp(0.0, 1.0)
    }
}

/// Parameters for timed holds.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum HoldSpec {
    /// Straight body line, roughly horizontal.
    Plank {
        /// Shoulder–hip–ankle angle needed for the hold to count.
        min_body_line: f32,
        /// Torso angle from vertical above which the body counts as horizontal.
        min_torso_lean: f32,
    },
    /// Back against the wall, thighs parallel to the floor.
    WallSit {
        /// Knee angle below which the person counts as "in a wall sit".
        posture_knee: f32,
        /// Knee angle needed for the clock to run (thighs ~parallel).
        max_knee: f32,
        /// Torso angle from vertical allowed while holding.
        max_torso_lean: f32,
    },
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Mode {
    Reps(RepSpec),
    Hold(HoldSpec),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct ExerciseSpec {
    pub kind: ExerciseKind,
    pub mode: Mode,
    /// Recommended camera placement.
    pub view: CameraView,
    /// Warn the user when they are not in the recommended view.
    pub view_strict: bool,
}

/// Compact constructor for rep-based specs.
struct R {
    signal: Signal,
    rest_high: bool,
    t: [f32; 4],
    rest_target: Option<f32>,
    min_rep_ms: u32,
    fast_rep_ms: u32,
    eccentric: Eccentric,
    min_eccentric_ms: u32,
}

impl R {
    fn build(self) -> Mode {
        let [rest, partial, peak, target] = self.t;
        Mode::Reps(RepSpec {
            signal: self.signal,
            rest_high: self.rest_high,
            rest,
            partial,
            peak,
            target,
            rest_target: self.rest_target,
            min_rep_ms: self.min_rep_ms,
            fast_rep_ms: self.fast_rep_ms,
            eccentric: self.eccentric,
            min_eccentric_ms: self.min_eccentric_ms,
            merge_channels: self.signal == Signal::ElbowPerArm,
        })
    }
}

pub fn spec(kind: ExerciseKind) -> ExerciseSpec {
    use CameraView::{Front, Side};
    use Eccentric::{None as NoEcc, Out, Return};
    use ExerciseKind::*;
    #[rustfmt::skip]
    let (mode, view, view_strict) = match kind {
        Squat => (R { signal: Signal::KneeAvg, rest_high: true, t: [155.0, 140.0, 110.0, 95.0], rest_target: Some(165.0), min_rep_ms: 600, fast_rep_ms: 1000, eccentric: Out, min_eccentric_ms: 350 }.build(), Side, false),
        PushUp => (R { signal: Signal::ElbowAvg, rest_high: true, t: [150.0, 135.0, 105.0, 90.0], rest_target: Some(160.0), min_rep_ms: 500, fast_rep_ms: 800, eccentric: Out, min_eccentric_ms: 300 }.build(), Side, true),
        BicepCurl => (R { signal: Signal::ElbowPerArm, rest_high: true, t: [140.0, 110.0, 70.0, 55.0], rest_target: Some(150.0), min_rep_ms: 500, fast_rep_ms: 900, eccentric: Return, min_eccentric_ms: 300 }.build(), Side, true),
        ShoulderPress => (R { signal: Signal::ElbowAvg, rest_high: false, t: [110.0, 130.0, 150.0, 162.0], rest_target: Some(100.0), min_rep_ms: 500, fast_rep_ms: 900, eccentric: Return, min_eccentric_ms: 300 }.build(), Front, false),
        Lunge => (R { signal: Signal::KneeMin, rest_high: true, t: [155.0, 140.0, 115.0, 100.0], rest_target: Some(165.0), min_rep_ms: 600, fast_rep_ms: 1000, eccentric: Out, min_eccentric_ms: 350 }.build(), Side, true),
        JumpingJack => (R { signal: Signal::ShoulderAvg, rest_high: false, t: [50.0, 85.0, 120.0, 140.0], rest_target: None, min_rep_ms: 300, fast_rep_ms: 0, eccentric: NoEcc, min_eccentric_ms: 0 }.build(), Front, true),
        SitUp => (R { signal: Signal::HipAvg, rest_high: true, t: [115.0, 100.0, 75.0, 60.0], rest_target: None, min_rep_ms: 600, fast_rep_ms: 900, eccentric: Return, min_eccentric_ms: 0 }.build(), Side, true),
        LateralRaise => (R { signal: Signal::ShoulderAvg, rest_high: false, t: [30.0, 50.0, 70.0, 80.0], rest_target: None, min_rep_ms: 600, fast_rep_ms: 1000, eccentric: Return, min_eccentric_ms: 300 }.build(), Front, true),
        PullUp => (R { signal: Signal::ElbowAvg, rest_high: true, t: [150.0, 120.0, 90.0, 70.0], rest_target: Some(160.0), min_rep_ms: 600, fast_rep_ms: 900, eccentric: Return, min_eccentric_ms: 350 }.build(), Front, false),
        TricepDip => (R { signal: Signal::ElbowAvg, rest_high: true, t: [150.0, 130.0, 105.0, 90.0], rest_target: Some(160.0), min_rep_ms: 500, fast_rep_ms: 800, eccentric: Out, min_eccentric_ms: 300 }.build(), Side, true),
        GluteBridge => (R { signal: Signal::HipAvg, rest_high: false, t: [145.0, 152.0, 160.0, 168.0], rest_target: None, min_rep_ms: 600, fast_rep_ms: 900, eccentric: Return, min_eccentric_ms: 0 }.build(), Side, true),
        HighKnees => (R { signal: Signal::HipPerLeg, rest_high: true, t: [150.0, 135.0, 115.0, 100.0], rest_target: None, min_rep_ms: 250, fast_rep_ms: 0, eccentric: NoEcc, min_eccentric_ms: 0 }.build(), Side, false),
        Burpee => (R { signal: Signal::PlankDepth, rest_high: false, t: [30.0, 36.0, 52.0, 62.0], rest_target: None, min_rep_ms: 800, fast_rep_ms: 0, eccentric: NoEcc, min_eccentric_ms: 0 }.build(), Side, false),
        MountainClimber => (R { signal: Signal::HipPerLeg, rest_high: true, t: [150.0, 135.0, 110.0, 95.0], rest_target: None, min_rep_ms: 250, fast_rep_ms: 0, eccentric: NoEcc, min_eccentric_ms: 0 }.build(), Side, true),
        Plank => (Mode::Hold(HoldSpec::Plank { min_body_line: 160.0, min_torso_lean: 50.0 }), Side, true),
        WallSit => (Mode::Hold(HoldSpec::WallSit { posture_knee: 140.0, max_knee: 112.0, max_torso_lean: 25.0 }), Side, true),
    };
    ExerciseSpec {
        kind,
        mode,
        view,
        view_strict,
    }
}

pub fn category(kind: ExerciseKind) -> ExerciseCategory {
    use ExerciseCategory::*;
    use ExerciseKind::*;
    match kind {
        Squat | Lunge | GluteBridge | WallSit => Legs,
        PushUp | BicepCurl | ShoulderPress | LateralRaise | PullUp | TricepDip => UpperBody,
        SitUp | Plank | MountainClimber => Core,
        JumpingJack | HighKnees | Burpee => Cardio,
    }
}

/// Metabolic equivalent (Compendium of Physical Activities) used for
/// calorie estimates when no heart-rate data is available.
pub fn met(kind: ExerciseKind) -> f32 {
    use ExerciseKind::*;
    match kind {
        Squat => 5.0,
        PushUp | PullUp | HighKnees | Burpee | MountainClimber => 8.0,
        BicepCurl | LateralRaise | GluteBridge | WallSit => 3.5,
        ShoulderPress | Lunge => 4.0,
        JumpingJack => 7.7,
        SitUp | Plank => 3.8,
        TricepDip => 5.0,
    }
}

pub fn severity(cue: CueKind) -> CueSeverity {
    use CueKind::*;
    match cue {
        StepIntoFrame | FullBodyNotVisible | TurnSideways | FaceCamera | GetIntoPosition => {
            CueSeverity::Info
        }
        Ready | GreatForm => CueSeverity::Positive,
        _ => CueSeverity::Warning,
    }
}

/// Short message suitable for speaking aloud.
pub fn cue_message(ex: ExerciseKind, cue: CueKind) -> String {
    use CueKind::*;
    use ExerciseKind::*;
    let s = match (cue, ex) {
        (StepIntoFrame, _) => "Step into view so I can see you",
        (FullBodyNotVisible, BicepCurl | ShoulderPress | LateralRaise) => {
            "Move back so I can see you from head to hips"
        }
        (FullBodyNotVisible, PullUp) => "Move the camera back so I can see your hands and hips",
        (FullBodyNotVisible, _) => "Move back so your whole body is in view",
        (TurnSideways, _) => "Turn sideways to the camera",
        (FaceCamera, _) => "Face the camera",
        (GetIntoPosition, Squat) => "Stand tall with your feet shoulder-width apart",
        (GetIntoPosition, PushUp) => "Get into a high plank to start",
        (GetIntoPosition, BicepCurl) => "Stand tall with your arms straight down",
        (GetIntoPosition, ShoulderPress) => "Bring the weights up to shoulder height",
        (GetIntoPosition, Lunge | HighKnees | Burpee) => "Stand tall to begin",
        (GetIntoPosition, JumpingJack) => "Stand with your feet together and arms by your sides",
        (GetIntoPosition, SitUp) => "Lie on your back with your knees bent",
        (GetIntoPosition, LateralRaise) => "Stand tall with your arms by your sides",
        (GetIntoPosition, Plank) => "Get into a plank position",
        (GetIntoPosition, PullUp) => "Hang from the bar with straight arms",
        (GetIntoPosition, TricepDip) => "Sit on the edge of the bench with straight arms",
        (GetIntoPosition, GluteBridge) => "Lie on your back with knees bent and feet flat",
        (GetIntoPosition, MountainClimber) => "Get into a high plank",
        (GetIntoPosition, WallSit) => "Slide down the wall until your thighs are parallel",
        (Ready, Plank | WallSit) => "Good position. Hold it!",
        (Ready, _) => "Ready. Let's go!",
        (NotDeepEnough, Squat) => "Squat a little deeper",
        (NotDeepEnough, PushUp) => "Go lower, chest towards the floor",
        (NotDeepEnough, BicepCurl) => "Curl all the way up",
        (NotDeepEnough, ShoulderPress) => "Press all the way overhead",
        (NotDeepEnough, Lunge) => "Lower your back knee closer to the floor",
        (NotDeepEnough, JumpingJack) => "Bring your hands all the way up",
        (NotDeepEnough, SitUp) => "Come all the way up",
        (NotDeepEnough, LateralRaise) => "Raise your arms to shoulder height",
        (NotDeepEnough, Plank) => "Hold the position",
        (NotDeepEnough, PullUp) => "Pull higher",
        (NotDeepEnough, TricepDip) => "Lower until your elbows reach 90 degrees",
        (NotDeepEnough, GluteBridge) => "Lift your hips higher",
        (NotDeepEnough, HighKnees) => "Drive your knees up to hip height",
        (NotDeepEnough, Burpee) => "Kick all the way back into a plank",
        (NotDeepEnough, MountainClimber) => "Drive your knee closer to your chest",
        (NotDeepEnough, WallSit) => "Slide down until your thighs are parallel",
        (NotFullyExtended, Squat | Lunge) => "Stand all the way up between reps",
        (NotFullyExtended, PushUp) => "Lock out your arms at the top",
        (NotFullyExtended, BicepCurl) => "Straighten your arms fully at the bottom",
        (NotFullyExtended, ShoulderPress) => "Lower the weights to your shoulders each rep",
        (NotFullyExtended, PullUp) => "Lower all the way to straight arms",
        (NotFullyExtended, TricepDip) => "Straighten your arms at the top",
        (NotFullyExtended, _) => "Use the full range of motion",
        (TooFast, _) => "Slow down and control each rep",
        (LoweringTooFast, _) => "Control the way down",
        (ChestDropping, _) => "Keep your chest up",
        (KneesCaving, _) => "Push your knees out over your toes",
        (HipsSagging, _) => "Lift your hips, keep a straight line",
        (HipsPiking, _) => "Lower your hips, keep a straight line",
        (ElbowsDrifting, _) => "Keep your elbows pinned to your sides",
        (BodySwinging, PullUp) => "No swinging, keep your body still",
        (BodySwinging, _) => "Don't swing, keep your body still",
        (UnevenArms, _) => "Keep both arms moving evenly",
        (RaisedTooHigh, _) => "Stop at shoulder height",
        (TorsoLeaning, WallSit) => "Keep your back flat against the wall",
        (TorsoLeaning, TricepDip) => "Keep your back close to the bench",
        (TorsoLeaning, _) => "Keep your torso upright",
        (FeetTooNarrow, _) => "Jump your feet wider",
        (ChinBelowBar, _) => "Pull until your chin clears the bar",
        (GreatForm, _) => "Great form, keep it up!",
    };
    s.to_string()
}

/// Longer advice for the end-of-session summary.
pub fn tip(ex: ExerciseKind, cue: CueKind) -> Option<String> {
    use CueKind::*;
    use ExerciseKind::*;
    let s = match (cue, ex) {
        (NotDeepEnough, Squat) => "Aim for thighs parallel to the floor. Sit back as if into a chair and keep your weight in your heels.",
        (NotDeepEnough, PushUp) => "Lower until your elbows reach about 90 degrees. If that's hard, do push-ups with your hands on a bench.",
        (NotDeepEnough, BicepCurl) => "Squeeze all the way to the top. If you can't, the weight is probably too heavy.",
        (NotDeepEnough, ShoulderPress) => "Finish each press with your arms straight overhead, biceps next to your ears.",
        (NotDeepEnough, Lunge) => "Lower until both knees are bent to about 90 degrees, back knee hovering above the floor.",
        (NotDeepEnough, JumpingJack) => "Bring your hands all the way overhead on every jump.",
        (NotDeepEnough, SitUp) => "Curl up until your chest is close to your thighs.",
        (NotDeepEnough, LateralRaise) => "Lift until your arms are level with your shoulders, like making a T.",
        (NotDeepEnough, PullUp) => "Pull until your elbows are well bent and your chin reaches the bar. Band-assisted or negative pull-ups build the strength.",
        (NotDeepEnough, TricepDip) => "Lower until your upper arms are parallel to the floor, then press back up.",
        (NotDeepEnough, GluteBridge) => "Push your hips up until your shoulders, hips and knees form a straight line, and squeeze your glutes.",
        (NotDeepEnough, HighKnees) => "Drive each knee up to hip height. Slow down a little if you need to reach full height.",
        (NotDeepEnough, Burpee) => "Kick your feet all the way back so your body is straight in the plank.",
        (NotDeepEnough, MountainClimber) => "Bring each knee right in towards your chest before switching.",
        (NotDeepEnough, WallSit) => "Slide down until your knees are at 90 degrees. Start with shorter holds at full depth.",
        (NotFullyExtended, Squat | Lunge) => "Fully straighten your hips and knees at the top of every rep.",
        (NotFullyExtended, PushUp) => "Press until your arms are straight before starting the next rep.",
        (NotFullyExtended, BicepCurl) => "Let your arms straighten completely at the bottom to work the full muscle.",
        (NotFullyExtended, ShoulderPress) => "Bring the weights back to shoulder level so each press uses the full range.",
        (NotFullyExtended, PullUp) => "Start every rep from a dead hang with straight arms.",
        (NotFullyExtended, TricepDip) => "Lock your arms out at the top of every dip.",
        (TooFast, _) => "Try a 2-second lowering phase. Slower reps build more strength and are safer.",
        (LoweringTooFast, _) => "Take at least a second on the way down. Controlling the lowering builds strength and protects your joints.",
        (ChestDropping, _) => "Keep your chest proud and eyes forward. Bracing your core helps keep the torso upright.",
        (KneesCaving, _) => "Actively push your knees outwards in line with your toes, especially as you stand up.",
        (HipsSagging, _) => "Squeeze your glutes and brace your abs to keep your body in one straight line.",
        (HipsPiking, _) => "Lower your hips until your shoulders, hips and ankles line up.",
        (ElbowsDrifting, _) => "Keep your upper arms still and only move your forearms. Lighter weights make this easier.",
        (BodySwinging, PullUp) => "Squeeze your glutes and keep your legs together to stop kipping. Strict reps build more strength.",
        (BodySwinging, _) => "Stand tall and brace your core. If you need momentum, reduce the weight.",
        (UnevenArms, _) => "Move both arms together. Focus on your weaker side and match its speed.",
        (RaisedTooHigh, _) => "Stop at shoulder height to keep tension on the shoulders and protect the joint.",
        (TorsoLeaning, WallSit) => "Press your whole back into the wall and keep your shoulders stacked over your hips.",
        (TorsoLeaning, TricepDip) => "Keep your back brushing the bench so your triceps do the work, not your shoulders.",
        (TorsoLeaning, _) => "Keep your chest up and shoulders over your hips as you lower down.",
        (FeetTooNarrow, _) => "Jump your feet out wider than your shoulders on every rep.",
        (ChinBelowBar, _) => "Think about pulling your elbows down to your ribs until your chin is over the bar.",
        _ => return None,
    };
    Some(s.to_string())
}

fn strings(items: &[&str]) -> Vec<String> {
    items.iter().map(|s| s.to_string()).collect()
}

pub fn info(kind: ExerciseKind) -> ExerciseInfo {
    use ExerciseKind::*;
    let sp = spec(kind);
    let side_tip = "Place your phone at hip height about 2-3 m away and turn sideways so the camera sees your profile.";
    let front_tip = "Place your phone at chest height about 2-3 m away and face the camera.";
    let floor_tip = "Place your phone on the floor about 2 m away, side-on to your body.";
    #[allow(clippy::type_complexity)]
    let (name, tagline, muscles, camera_tip, steps, tips, target): (&str, &str, &[&str], &str, &[&str], &[&str], u32) =
        match kind {
            Squat => (
                "Squat",
                "The king of lower-body moves",
                &["Quads", "Glutes", "Hamstrings", "Core"],
                side_tip,
                &[
                    "Stand with feet shoulder-width apart, toes slightly out.",
                    "Brace your core and push your hips back.",
                    "Bend your knees until your thighs are parallel to the floor.",
                    "Drive through your heels to stand all the way up.",
                ],
                &["Keep your chest up and back neutral.", "Knees track over your toes.", "Weight stays in your heels."],
                12,
            ),
            PushUp => (
                "Push-up",
                "Upper-body strength anywhere",
                &["Chest", "Triceps", "Shoulders", "Core"],
                "Place your phone on the floor about 2 m away, level with your body, and set up side-on.",
                &[
                    "Start in a high plank, hands under your shoulders.",
                    "Keep your body in a straight line from head to heels.",
                    "Lower your chest until your elbows reach about 90 degrees.",
                    "Push back up until your arms are straight.",
                ],
                &["Squeeze your glutes to stop the hips sagging.", "Elbows at about 45 degrees from your body."],
                10,
            ),
            BicepCurl => (
                "Bicep curl",
                "Dumbbells, bands or a backpack",
                &["Biceps", "Forearms"],
                side_tip,
                &[
                    "Stand tall holding weights with your arms straight down.",
                    "Keep your elbows tucked against your sides.",
                    "Curl the weights up towards your shoulders.",
                    "Lower slowly until your arms are straight again.",
                ],
                &["Only your forearms should move.", "Alternate arms or curl both together, both are counted."],
                12,
            ),
            ShoulderPress => (
                "Shoulder press",
                "Strong, stable shoulders",
                &["Shoulders", "Triceps", "Upper back"],
                front_tip,
                &[
                    "Hold the weights at shoulder height, palms forward.",
                    "Brace your core and keep your ribs down.",
                    "Press straight up until your arms are fully extended.",
                    "Lower back to shoulder height with control.",
                ],
                &["Don't arch your lower back.", "Press both arms evenly."],
                10,
            ),
            Lunge => (
                "Lunge",
                "Single-leg strength and balance",
                &["Quads", "Glutes", "Hamstrings"],
                side_tip,
                &[
                    "Stand tall with your feet hip-width apart.",
                    "Step forward and lower your hips.",
                    "Bend both knees to about 90 degrees.",
                    "Push back up to standing and switch legs.",
                ],
                &["Keep your torso upright.", "Front knee stays above the ankle."],
                12,
            ),
            JumpingJack => (
                "Jumping jack",
                "Get your heart rate up",
                &["Full body", "Cardio"],
                front_tip,
                &[
                    "Stand with your feet together and arms by your sides.",
                    "Jump your feet out wide while raising your arms overhead.",
                    "Jump back to the start position.",
                ],
                &["Land softly on the balls of your feet.", "Keep a steady rhythm."],
                30,
            ),
            SitUp => (
                "Sit-up",
                "Classic core builder",
                &["Abs", "Hip flexors"],
                floor_tip,
                &[
                    "Lie on your back with knees bent and feet flat.",
                    "Cross your arms over your chest.",
                    "Curl your upper body up towards your knees.",
                    "Lower back down with control.",
                ],
                &["Don't pull on your neck.", "Exhale on the way up."],
                15,
            ),
            LateralRaise => (
                "Lateral raise",
                "Sculpt the side delts",
                &["Shoulders"],
                front_tip,
                &[
                    "Stand tall with weights by your sides.",
                    "Keep a slight bend in your elbows.",
                    "Raise your arms out to the side up to shoulder height.",
                    "Lower slowly back down.",
                ],
                &["Lead with your elbows.", "Don't shrug or swing."],
                12,
            ),
            Plank => (
                "Plank",
                "Rock-solid core",
                &["Core", "Shoulders", "Glutes"],
                floor_tip,
                &[
                    "Place your hands (or forearms) under your shoulders.",
                    "Step your feet back so your body forms a straight line.",
                    "Brace your abs and squeeze your glutes.",
                    "Hold. The timer only runs while your form is good.",
                ],
                &["Don't let your hips sag or pike up.", "Breathe steadily."],
                30,
            ),
            PullUp => (
                "Pull-up",
                "The ultimate upper-body test",
                &["Lats", "Biceps", "Upper back", "Core"],
                "Place your phone 2-3 m in front of the bar, angled so it sees your hands on the bar and your hips.",
                &[
                    "Hang from the bar with hands slightly wider than your shoulders.",
                    "Brace your core and pull your shoulder blades down.",
                    "Pull until your chin clears the bar.",
                    "Lower all the way down to straight arms.",
                ],
                &["No kicking or swinging.", "Use a resistance band if you can't do a full rep yet."],
                6,
            ),
            TricepDip => (
                "Bench dip",
                "Triceps on any chair or bench",
                &["Triceps", "Chest", "Shoulders"],
                side_tip,
                &[
                    "Sit on the edge of a sturdy bench with your hands next to your hips.",
                    "Slide forward so your hips are just off the bench.",
                    "Bend your elbows to lower until they reach about 90 degrees.",
                    "Press back up until your arms are straight.",
                ],
                &["Keep your back close to the bench.", "Bend your knees to make it easier."],
                12,
            ),
            GluteBridge => (
                "Glute bridge",
                "Wake up your glutes",
                &["Glutes", "Hamstrings", "Core"],
                floor_tip,
                &[
                    "Lie on your back with knees bent and feet flat, hip-width apart.",
                    "Press through your heels and lift your hips.",
                    "Squeeze your glutes at the top: shoulders, hips and knees in a line.",
                    "Lower with control.",
                ],
                &["Don't arch your lower back at the top.", "Pause for a second at the top."],
                15,
            ),
            HighKnees => (
                "High knees",
                "Sprint on the spot",
                &["Hip flexors", "Quads", "Cardio"],
                side_tip,
                &[
                    "Stand tall with your arms ready.",
                    "Drive one knee up to hip height.",
                    "Quickly switch legs, staying on the balls of your feet.",
                    "Pump your arms with your legs.",
                ],
                &["Every knee drive counts as one rep.", "Lift your knees to hip height."],
                40,
            ),
            Burpee => (
                "Burpee",
                "Full-body conditioning",
                &["Full body", "Cardio"],
                side_tip,
                &[
                    "Stand tall.",
                    "Squat down and place your hands on the floor.",
                    "Jump or step your feet back into a plank.",
                    "Bring your feet back to your hands and stand up, adding a jump if you like.",
                ],
                &["Keep your core tight in the plank.", "Smooth beats fast."],
                10,
            ),
            MountainClimber => (
                "Mountain climber",
                "Core and cardio in one",
                &["Core", "Shoulders", "Hip flexors"],
                floor_tip,
                &[
                    "Start in a high plank, hands under your shoulders.",
                    "Drive one knee towards your chest.",
                    "Switch legs in a running motion.",
                    "Keep your hips level with your shoulders.",
                ],
                &["Every knee drive counts as one rep.", "Don't let your hips bounce up."],
                30,
            ),
            WallSit => (
                "Wall sit",
                "Burning quads, zero equipment",
                &["Quads", "Glutes"],
                side_tip,
                &[
                    "Stand with your back against a wall.",
                    "Slide down until your thighs are parallel to the floor.",
                    "Keep your knees above your ankles.",
                    "Hold. The timer only runs while your form is good.",
                ],
                &["Keep your back flat against the wall.", "Breathe steadily."],
                45,
            ),
        };
    let per_side = matches!(&sp.mode, Mode::Reps(r) if r.signal.channels() == 2);
    ExerciseInfo {
        kind,
        name: name.to_string(),
        tagline: tagline.to_string(),
        muscles: strings(muscles),
        camera_view: sp.view,
        camera_tip: camera_tip.to_string(),
        steps: strings(steps),
        tips: strings(tips),
        is_timed: matches!(sp.mode, Mode::Hold(_)),
        default_target: target,
        category: category(kind),
        met: met(kind),
        counts_per_side: per_side,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn thresholds_are_ordered() {
        for kind in ALL {
            if let Mode::Reps(r) = spec(kind).mode {
                // rest -> partial -> peak -> target must move towards the peak.
                assert!(r.beyond(r.partial, r.rest), "{kind:?} partial");
                assert!(r.beyond(r.peak, r.partial), "{kind:?} peak");
                assert!(r.beyond(r.target, r.peak), "{kind:?} target");
                if let Some(t) = r.rest_target {
                    assert!(r.beyond(r.rest, t), "{kind:?} rest_target");
                }
                assert!(r.min_rep_ms > 0);
                if r.eccentric == Eccentric::None {
                    assert_eq!(r.min_eccentric_ms, 0, "{kind:?}");
                }
            }
        }
    }

    #[test]
    fn every_exercise_has_info_and_messages() {
        for kind in ALL {
            let i = info(kind);
            assert!(!i.name.is_empty());
            assert!(!i.steps.is_empty());
            assert!(i.default_target > 0);
            assert!(i.met > 1.0);
            assert!(!cue_message(kind, CueKind::GetIntoPosition).is_empty());
            assert!(!cue_message(kind, CueKind::NotDeepEnough).is_empty());
        }
        assert!(info(ExerciseKind::Plank).is_timed);
        assert!(info(ExerciseKind::WallSit).is_timed);
        assert!(!info(ExerciseKind::Squat).is_timed);
        assert!(info(ExerciseKind::HighKnees).counts_per_side);
        assert!(!info(ExerciseKind::Squat).counts_per_side);
        // Names are unique.
        let mut names: Vec<String> = ALL.iter().map(|k| info(*k).name).collect();
        names.sort();
        names.dedup();
        assert_eq!(names.len(), ALL.len());
    }

    #[test]
    fn progress_direction() {
        let Mode::Reps(squat) = spec(ExerciseKind::Squat).mode else {
            panic!()
        };
        assert_eq!(squat.progress(170.0), 0.0);
        assert_eq!(squat.progress(90.0), 1.0);
        assert!(squat.progress(125.0) > 0.4 && squat.progress(125.0) < 0.6);
        let Mode::Reps(press) = spec(ExerciseKind::ShoulderPress).mode else {
            panic!()
        };
        assert_eq!(press.progress(90.0), 0.0);
        assert_eq!(press.progress(175.0), 1.0);
    }

    #[test]
    fn only_arm_channels_merge() {
        let Mode::Reps(curl) = spec(ExerciseKind::BicepCurl).mode else {
            panic!()
        };
        let Mode::Reps(knees) = spec(ExerciseKind::HighKnees).mode else {
            panic!()
        };
        assert!(curl.merge_channels);
        assert!(!knees.merge_channels);
    }
}
