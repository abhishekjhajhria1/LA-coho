//! Exercise catalogue: counting thresholds, camera placement, coaching text.
//!
//! Thresholds are joint angles in degrees measured in the 2D image plane.
//! They were chosen to be forgiving for beginners while still rejecting
//! obviously partial reps; tweak them here if you want a stricter coach.

use crate::api::types::{CameraView, CueKind, CueSeverity, ExerciseInfo, ExerciseKind};

pub const ALL: [ExerciseKind; 9] = [
    ExerciseKind::Squat,
    ExerciseKind::PushUp,
    ExerciseKind::BicepCurl,
    ExerciseKind::ShoulderPress,
    ExerciseKind::Lunge,
    ExerciseKind::JumpingJack,
    ExerciseKind::SitUp,
    ExerciseKind::LateralRaise,
    ExerciseKind::Plank,
];

/// Which joint angle drives the rep counter.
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
    /// Mean hip–shoulder–elbow angle (arm elevation).
    ShoulderAvg,
}

/// Rep counting parameters. "Rest" is the start position of the movement and
/// "peak" the far end (bottom of a squat, top of a press).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct RepSpec {
    pub signal: Signal,
    /// True when the start position has the *larger* angle (e.g. standing
    /// in a squat, straight arms in a push-up).
    pub rest_high: bool,
    /// Coming back past this angle finishes a rep.
    pub rest: f32,
    /// Passing this angle counts as an attempt (used for "go deeper").
    pub partial: f32,
    /// Passing this angle makes the rep count.
    pub peak: f32,
    /// Full range of motion at the peak end.
    pub target: f32,
    /// Full range of motion at the start end (lockout), if checked.
    pub rest_target: Option<f32>,
    /// Shorter "reps" are treated as noise.
    pub min_rep_ms: u32,
    /// Reps faster than this get a "slow down" cue (0 = never).
    pub fast_rep_ms: u32,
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
pub struct HoldSpec {
    /// Shoulder–hip–ankle angle needed for the hold to count.
    pub min_body_line: f32,
    /// Torso angle from vertical above which the body counts as horizontal.
    pub min_torso_lean: f32,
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

const fn reps(
    signal: Signal,
    rest_high: bool,
    [rest, partial, peak, target]: [f32; 4],
    rest_target: Option<f32>,
    min_rep_ms: u32,
    fast_rep_ms: u32,
) -> Mode {
    Mode::Reps(RepSpec {
        signal,
        rest_high,
        rest,
        partial,
        peak,
        target,
        rest_target,
        min_rep_ms,
        fast_rep_ms,
    })
}

pub fn spec(kind: ExerciseKind) -> ExerciseSpec {
    use CameraView::*;
    use ExerciseKind::*;
    let (mode, view, view_strict) = match kind {
        Squat => (
            reps(
                Signal::KneeAvg,
                true,
                [155.0, 140.0, 110.0, 95.0],
                Some(165.0),
                600,
                1000,
            ),
            Side,
            false,
        ),
        PushUp => (
            reps(
                Signal::ElbowAvg,
                true,
                [150.0, 135.0, 105.0, 90.0],
                Some(160.0),
                500,
                800,
            ),
            Side,
            true,
        ),
        BicepCurl => (
            reps(
                Signal::ElbowPerArm,
                true,
                [140.0, 110.0, 70.0, 55.0],
                Some(150.0),
                500,
                900,
            ),
            Side,
            true,
        ),
        ShoulderPress => (
            reps(
                Signal::ElbowAvg,
                false,
                [110.0, 130.0, 150.0, 162.0],
                Some(100.0),
                500,
                900,
            ),
            Front,
            false,
        ),
        Lunge => (
            reps(
                Signal::KneeMin,
                true,
                [155.0, 140.0, 115.0, 100.0],
                Some(165.0),
                600,
                1000,
            ),
            Side,
            true,
        ),
        JumpingJack => (
            reps(
                Signal::ShoulderAvg,
                false,
                [50.0, 85.0, 120.0, 140.0],
                None,
                300,
                0,
            ),
            Front,
            true,
        ),
        SitUp => (
            reps(
                Signal::HipAvg,
                true,
                [115.0, 100.0, 75.0, 60.0],
                None,
                600,
                900,
            ),
            Side,
            true,
        ),
        LateralRaise => (
            reps(
                Signal::ShoulderAvg,
                false,
                [30.0, 50.0, 70.0, 80.0],
                None,
                600,
                1000,
            ),
            Front,
            true,
        ),
        Plank => (
            Mode::Hold(HoldSpec {
                min_body_line: 160.0,
                min_torso_lean: 50.0,
            }),
            Side,
            true,
        ),
    };
    ExerciseSpec {
        kind,
        mode,
        view,
        view_strict,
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
        (FullBodyNotVisible, _) => "Move back so your whole body is in view",
        (TurnSideways, _) => "Turn sideways to the camera",
        (FaceCamera, _) => "Face the camera",
        (GetIntoPosition, Squat) => "Stand tall with your feet shoulder-width apart",
        (GetIntoPosition, PushUp) => "Get into a high plank to start",
        (GetIntoPosition, BicepCurl) => "Stand tall with your arms straight down",
        (GetIntoPosition, ShoulderPress) => "Bring the weights up to shoulder height",
        (GetIntoPosition, Lunge) => "Stand tall to begin",
        (GetIntoPosition, JumpingJack) => "Stand with your feet together and arms by your sides",
        (GetIntoPosition, SitUp) => "Lie on your back with your knees bent",
        (GetIntoPosition, LateralRaise) => "Stand tall with your arms by your sides",
        (GetIntoPosition, Plank) => "Get into a plank position",
        (Ready, Plank) => "Good position. Hold it!",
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
        (NotFullyExtended, Squat | Lunge) => "Stand all the way up between reps",
        (NotFullyExtended, PushUp) => "Lock out your arms at the top",
        (NotFullyExtended, BicepCurl) => "Straighten your arms fully at the bottom",
        (NotFullyExtended, ShoulderPress) => "Lower the weights to your shoulders each rep",
        (NotFullyExtended, _) => "Use the full range of motion",
        (TooFast, _) => "Slow down and control each rep",
        (ChestDropping, _) => "Keep your chest up",
        (KneesCaving, _) => "Push your knees out over your toes",
        (HipsSagging, _) => "Lift your hips, keep a straight line",
        (HipsPiking, _) => "Lower your hips, keep a straight line",
        (ElbowsDrifting, _) => "Keep your elbows pinned to your sides",
        (BodySwinging, _) => "Don't swing, keep your body still",
        (UnevenArms, _) => "Keep both arms moving evenly",
        (RaisedTooHigh, _) => "Stop at shoulder height",
        (TorsoLeaning, _) => "Keep your torso upright",
        (FeetTooNarrow, _) => "Jump your feet wider",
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
        (NotFullyExtended, Squat | Lunge) => "Fully straighten your hips and knees at the top of every rep.",
        (NotFullyExtended, PushUp) => "Press until your arms are straight before starting the next rep.",
        (NotFullyExtended, BicepCurl) => "Let your arms straighten completely at the bottom to work the full muscle.",
        (NotFullyExtended, ShoulderPress) => "Bring the weights back to shoulder level so each press uses the full range.",
        (TooFast, _) => "Try a 2-second lowering phase. Slower reps build more strength and are safer.",
        (ChestDropping, _) => "Keep your chest proud and eyes forward. Bracing your core helps keep the torso upright.",
        (KneesCaving, _) => "Actively push your knees outwards in line with your toes, especially as you stand up.",
        (HipsSagging, _) => "Squeeze your glutes and brace your abs to keep your body in one straight line.",
        (HipsPiking, _) => "Lower your hips until your shoulders, hips and ankles line up.",
        (ElbowsDrifting, _) => "Keep your upper arms still and only move your forearms. Lighter weights make this easier.",
        (BodySwinging, _) => "Stand tall and brace your core. If you need momentum, reduce the weight.",
        (UnevenArms, _) => "Move both arms together. Focus on your weaker side and match its speed.",
        (RaisedTooHigh, _) => "Stop at shoulder height to keep tension on the shoulders and protect the joint.",
        (TorsoLeaning, _) => "Keep your chest up and shoulders over your hips as you lower down.",
        (FeetTooNarrow, _) => "Jump your feet out wider than your shoulders on every rep.",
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
                "Place your phone on the floor about 2 m away, side-on to your body.",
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
                "Place your phone on the floor about 2 m away, side-on to your body.",
                &[
                    "Place your hands (or forearms) under your shoulders.",
                    "Step your feet back so your body forms a straight line.",
                    "Brace your abs and squeeze your glutes.",
                    "Hold. The timer only runs while your form is good.",
                ],
                &["Don't let your hips sag or pike up.", "Breathe steadily."],
                30,
            ),
        };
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
            assert!(!cue_message(kind, CueKind::GetIntoPosition).is_empty());
            assert!(!cue_message(kind, CueKind::NotDeepEnough).is_empty());
        }
        assert!(info(ExerciseKind::Plank).is_timed);
        assert!(!info(ExerciseKind::Squat).is_timed);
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
}
