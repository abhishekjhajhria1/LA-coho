//! Synthetic, physically plausible stick-figure poses performing each
//! exercise. Used by the unit tests and by the app's demo mode (so the coach
//! can be tried without a camera, e.g. on an emulator).
//!
//! All geometry is built in "body units" (standing height ≈ 1) with y
//! pointing down, then scaled into a virtual camera image.

use super::geometry::Vec2;
use super::pose::{lm, Landmark, Pose, LANDMARK_COUNT};
use crate::api::types::ExerciseKind;

// Segment lengths in body units.
const TORSO: f32 = 0.30;
const THIGH: f32 = 0.245;
const SHIN: f32 = 0.245;
const UPPER_ARM: f32 = 0.175;
const FOREARM: f32 = 0.155;
const NECK: f32 = 0.11;
const SHOULDER_W: f32 = 0.21;
const HIP_W: f32 = 0.14;
/// Offset of the far-side joints in a side view (gives the detector's
/// slight left/right separation).
const FAR_SIDE: Vec2 = Vec2::new(0.012, -0.006);

/// A deliberate technique mistake to render.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Flaw {
    None,
    /// Only part of the range of motion.
    Shallow,
    /// The exercise's main form fault (sagging hips, elbows drifting, ...).
    Primary,
    /// A second form fault, where the exercise has one.
    Secondary,
}

/// How mistakes are scheduled across reps.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum FlawPlan {
    None,
    /// Every rep uses this flaw.
    Always(Flaw),
    /// Every n-th rep is a mistake, cycling through the exercise's flaws.
    EveryNth(u32),
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct SynthOptions {
    /// Duration of one repetition.
    pub period_ms: i64,
    /// Time spent standing still in the start position before the first rep.
    pub lead_in_ms: i64,
    /// Uniform landmark jitter in pixels.
    pub noise_px: f32,
    pub seed: u64,
    pub flaws: FlawPlan,
    /// Bicep curls: alternate arms instead of curling both together.
    pub alternate_arms: bool,
}

impl SynthOptions {
    pub fn clean(kind: ExerciseKind) -> Self {
        Self {
            period_ms: default_period_ms(kind),
            lead_in_ms: 1500,
            noise_px: 0.0,
            seed: 7,
            flaws: FlawPlan::None,
            alternate_arms: false,
        }
    }

    /// What the in-app demo uses: light jitter and an occasional mistake.
    pub fn demo(kind: ExerciseKind) -> Self {
        Self {
            noise_px: 1.5,
            flaws: FlawPlan::EveryNth(4),
            ..Self::clean(kind)
        }
    }
}

pub fn default_period_ms(kind: ExerciseKind) -> i64 {
    use ExerciseKind::*;
    match kind {
        Squat => 2600,
        PushUp => 2200,
        BicepCurl => 2200,
        ShoulderPress => 2400,
        Lunge => 2800,
        JumpingJack => 1100,
        SitUp => 2400,
        LateralRaise => 2600,
        Plank | WallSit => 24_000,
        PullUp => 3000,
        TricepDip => 2200,
        GluteBridge => 2400,
        HighKnees => 700,
        Burpee => 3200,
        MountainClimber => 900,
    }
}

fn flaws_for(kind: ExerciseKind) -> &'static [Flaw] {
    use ExerciseKind::*;
    match kind {
        Squat | PushUp | BicepCurl | LateralRaise => {
            &[Flaw::Shallow, Flaw::Primary, Flaw::Secondary]
        }
        ShoulderPress | Lunge | JumpingJack | PullUp | TricepDip => &[Flaw::Shallow, Flaw::Primary],
        SitUp | GluteBridge | HighKnees | Burpee | MountainClimber => &[Flaw::Shallow],
        Plank | WallSit => &[Flaw::Primary, Flaw::Secondary],
    }
}

fn lerp(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}

fn ease(x: f32) -> f32 {
    0.5 - 0.5 * (std::f32::consts::PI * x.clamp(0.0, 1.0)).cos()
}

/// Depth (0 = start position, 1 = full range) at a point within a rep.
fn rep_depth(u: f32) -> f32 {
    match u {
        u if u < 0.15 => 0.0,
        u if u < 0.50 => ease((u - 0.15) / 0.35),
        u if u < 0.60 => 1.0,
        u if u < 0.95 => 1.0 - ease((u - 0.60) / 0.35),
        _ => 0.0,
    }
}

/// Unit vector `deg` degrees clockwise from straight up.
fn up_dir(deg: f32) -> Vec2 {
    Vec2::from_up_angle(deg)
}

/// Unit vector `deg` degrees from straight down, rotated outwards towards
/// `side` (+1 = image right, -1 = image left).
fn down_dir(deg: f32, side: f32) -> Vec2 {
    let r = deg.to_radians();
    Vec2::new(side * r.sin(), r.cos())
}

fn normalized(v: Vec2) -> Vec2 {
    let l = v.len();
    if l < 1e-6 {
        Vec2::new(0.0, -1.0)
    } else {
        v * (1.0 / l)
    }
}

/// Body joints in body units. Index 0 = left, 1 = right.
struct Joints {
    shoulder: [Vec2; 2],
    elbow: [Vec2; 2],
    wrist: [Vec2; 2],
    hip: [Vec2; 2],
    knee: [Vec2; 2],
    ankle: [Vec2; 2],
    head: Vec2,
    /// Direction the head "up" points.
    head_up: Vec2,
    /// Side view: direction the face points. `None` = facing the camera.
    facing: Option<Vec2>,
    /// Direction the toes point.
    foot_dir: Vec2,
}

impl Joints {
    /// Builds both sides of a side-view figure from one set of joints.
    #[allow(clippy::too_many_arguments)]
    fn side(
        shoulder: Vec2,
        elbow: Vec2,
        wrist: Vec2,
        hip: Vec2,
        knee: Vec2,
        ankle: Vec2,
        facing: Vec2,
        foot_dir: Vec2,
    ) -> Joints {
        let up = normalized(shoulder - hip);
        Joints {
            shoulder: [shoulder, shoulder + FAR_SIDE],
            elbow: [elbow, elbow + FAR_SIDE],
            wrist: [wrist, wrist + FAR_SIDE],
            hip: [hip, hip + FAR_SIDE],
            knee: [knee, knee + FAR_SIDE],
            ankle: [ankle, ankle + FAR_SIDE],
            head: shoulder + up * NECK,
            head_up: up,
            facing: Some(facing),
            foot_dir,
        }
    }

    fn assemble(&self) -> [Vec2; LANDMARK_COUNT] {
        let mut p = [Vec2::default(); LANDMARK_COUNT];
        let up = self.head_up;
        match self.facing {
            Some(f) => {
                p[lm::NOSE] = self.head + f * 0.05;
                for (i, idx) in [
                    lm::LEFT_EYE_INNER,
                    lm::LEFT_EYE,
                    lm::LEFT_EYE_OUTER,
                    lm::RIGHT_EYE_INNER,
                    lm::RIGHT_EYE,
                    lm::RIGHT_EYE_OUTER,
                ]
                .into_iter()
                .enumerate()
                {
                    let depth = 0.042 - (i % 3) as f32 * 0.008;
                    let far = if i >= 3 {
                        FAR_SIDE * 0.5
                    } else {
                        Vec2::default()
                    };
                    p[idx] = self.head + f * depth + up * 0.025 + far;
                }
                p[lm::LEFT_EAR] = self.head - f * 0.015 + up * 0.012;
                p[lm::RIGHT_EAR] = p[lm::LEFT_EAR] + FAR_SIDE;
                p[lm::MOUTH_LEFT] = self.head + f * 0.04 - up * 0.03;
                p[lm::MOUTH_RIGHT] = p[lm::MOUTH_LEFT] + FAR_SIDE * 0.5;
            }
            None => {
                // Facing the camera: the person's left appears on image right.
                let right = Vec2::new(-up.y, up.x); // perpendicular to up, image +x when upright
                p[lm::NOSE] = self.head - up * 0.005;
                let eye = |s: f32, d: f32| self.head + up * 0.025 + right * (s * d);
                p[lm::LEFT_EYE_INNER] = eye(1.0, 0.015);
                p[lm::LEFT_EYE] = eye(1.0, 0.028);
                p[lm::LEFT_EYE_OUTER] = eye(1.0, 0.04);
                p[lm::RIGHT_EYE_INNER] = eye(-1.0, 0.015);
                p[lm::RIGHT_EYE] = eye(-1.0, 0.028);
                p[lm::RIGHT_EYE_OUTER] = eye(-1.0, 0.04);
                p[lm::LEFT_EAR] = self.head + right * 0.065 + up * 0.01;
                p[lm::RIGHT_EAR] = self.head - right * 0.065 + up * 0.01;
                p[lm::MOUTH_LEFT] = self.head - up * 0.035 + right * 0.02;
                p[lm::MOUTH_RIGHT] = self.head - up * 0.035 - right * 0.02;
            }
        }

        let sides = [
            (
                0usize,
                lm::LEFT_SHOULDER,
                lm::LEFT_ELBOW,
                lm::LEFT_WRIST,
                lm::LEFT_PINKY,
                lm::LEFT_INDEX,
                lm::LEFT_THUMB,
            ),
            (
                1,
                lm::RIGHT_SHOULDER,
                lm::RIGHT_ELBOW,
                lm::RIGHT_WRIST,
                lm::RIGHT_PINKY,
                lm::RIGHT_INDEX,
                lm::RIGHT_THUMB,
            ),
        ];
        for (s, sh, el, wr, pinky, index, thumb) in sides {
            p[sh] = self.shoulder[s];
            p[el] = self.elbow[s];
            p[wr] = self.wrist[s];
            let d = normalized(self.wrist[s] - self.elbow[s]);
            let n = Vec2::new(-d.y, d.x);
            p[pinky] = self.wrist[s] + d * 0.045 - n * 0.012;
            p[index] = self.wrist[s] + d * 0.055 + n * 0.008;
            p[thumb] = self.wrist[s] + d * 0.03 + n * 0.02;
        }

        let legs = [
            (
                0usize,
                lm::LEFT_HIP,
                lm::LEFT_KNEE,
                lm::LEFT_ANKLE,
                lm::LEFT_HEEL,
                lm::LEFT_FOOT_INDEX,
            ),
            (
                1,
                lm::RIGHT_HIP,
                lm::RIGHT_KNEE,
                lm::RIGHT_ANKLE,
                lm::RIGHT_HEEL,
                lm::RIGHT_FOOT_INDEX,
            ),
        ];
        for (s, hip, knee, ankle, heel, toe) in legs {
            p[hip] = self.hip[s];
            p[knee] = self.knee[s];
            p[ankle] = self.ankle[s];
            p[heel] = self.ankle[s] - self.foot_dir * 0.03 + Vec2::new(0.0, 0.02);
            p[toe] = self.ankle[s] + self.foot_dir * 0.08 + Vec2::new(0.0, 0.02);
        }
        p
    }
}

/// Front-view standing figure with per-side arm angles (degrees from
/// straight down, outwards) and leg spread.
fn front_figure(arms: [(f32, f32); 2], leg_spread: f32, lift: f32) -> Joints {
    let leg = THIGH + SHIN;
    let hip_y = -leg * leg_spread.to_radians().cos() - lift;
    let mut j = Joints {
        shoulder: [Vec2::default(); 2],
        elbow: [Vec2::default(); 2],
        wrist: [Vec2::default(); 2],
        hip: [Vec2::default(); 2],
        knee: [Vec2::default(); 2],
        ankle: [Vec2::default(); 2],
        head: Vec2::new(0.0, hip_y - TORSO - NECK),
        head_up: Vec2::new(0.0, -1.0),
        facing: None,
        foot_dir: Vec2::new(0.0, 0.3),
    };
    for (s, sign) in [(0usize, 1.0f32), (1, -1.0)] {
        let hip = Vec2::new(sign * HIP_W / 2.0, hip_y);
        let sh = Vec2::new(sign * SHOULDER_W / 2.0, hip_y - TORSO);
        let (upper, fore) = arms[s];
        j.hip[s] = hip;
        j.knee[s] = hip + down_dir(leg_spread, sign) * THIGH;
        j.ankle[s] = j.knee[s] + down_dir(leg_spread, sign) * SHIN;
        j.shoulder[s] = sh;
        j.elbow[s] = sh + down_dir(upper, sign) * UPPER_ARM;
        j.wrist[s] = j.elbow[s] + down_dir(fore, sign) * FOREARM;
    }
    j
}

/// Standing side-view figure (facing +x) with straight legs.
fn standing_side(torso: f32, upper_arm: f32, forearm: f32) -> Joints {
    let ankle = Vec2::new(0.0, 0.0);
    let knee = ankle + up_dir(1.0) * SHIN;
    let hip = knee + up_dir(-1.0) * THIGH;
    let shoulder = hip + up_dir(torso) * TORSO;
    let elbow = shoulder + up_dir(upper_arm) * UPPER_ARM;
    let wrist = elbow + up_dir(forearm) * FOREARM;
    Joints::side(
        shoulder,
        elbow,
        wrist,
        hip,
        knee,
        ankle,
        up_dir(torso + 90.0),
        Vec2::new(1.0, 0.0),
    )
}

/// High-plank / push-up figure (facing +x, hands at the origin).
fn push_up_figure(elbow_angle: f32, hip_offset: f32) -> Joints {
    let wrist = Vec2::new(0.0, 0.0);
    let elbow = wrist + Vec2::new(0.0, -FOREARM);
    let shoulder = elbow + up_dir(180.0 - elbow_angle) * UPPER_ARM;
    let body = TORSO + THIGH + SHIN;
    let toe_y = -0.03;
    let h = toe_y - shoulder.y;
    let dx = (body * body - h * h).max(0.0).sqrt();
    let ankle = Vec2::new(shoulder.x - dx, toe_y);
    let along = shoulder - ankle;
    let mut down = normalized(Vec2::new(-along.y, along.x));
    if down.y < 0.0 {
        down = down * -1.0;
    }
    let hip = ankle.lerp(shoulder, (THIGH + SHIN) / body) + down * hip_offset;
    let knee = ankle.lerp(hip, 0.5);
    Joints::side(
        shoulder,
        elbow,
        wrist,
        hip,
        knee,
        ankle,
        down,
        normalized(Vec2::new(0.3, 1.0)),
    )
}

/// Places the middle joint of a two-segment limb running from `a` to `b`
/// (segment lengths `l1` then `l2`), bending towards `bend`.
fn two_link(a: Vec2, b: Vec2, l1: f32, l2: f32, bend: Vec2) -> Vec2 {
    let d = b - a;
    let len = d.len().max(1e-6);
    let u = d * (1.0 / len);
    let dist = len.clamp((l1 - l2).abs() + 1e-4, l1 + l2 - 1e-4);
    let x = (l1 * l1 - l2 * l2 + dist * dist) / (2.0 * dist);
    let h = (l1 * l1 - x * x).max(0.0).sqrt();
    let mut n = Vec2::new(-u.y, u.x);
    if n.dot(bend) < 0.0 {
        n = n * -1.0;
    }
    a + u * x + n * h
}

/// Shoulder-to-wrist distance for a given elbow angle (law of cosines).
fn arm_span(elbow_deg: f32) -> f32 {
    let c = elbow_deg.to_radians().cos();
    (UPPER_ARM * UPPER_ARM + FOREARM * FOREARM - 2.0 * UPPER_ARM * FOREARM * c).sqrt()
}

/// Front view, hanging from a bar at y = 0 with hands wider than shoulders.
fn pull_up_figure(elbow_deg: f32) -> Joints {
    let grip = 0.22;
    let dx = grip - SHOULDER_W / 2.0;
    let span = arm_span(elbow_deg);
    let ys = (span * span - dx * dx).max(0.0).sqrt();
    let mut j = front_figure([(0.0, 0.0), (0.0, 0.0)], 2.0, 0.0);
    for (s, sign) in [(0usize, 1.0f32), (1, -1.0)] {
        let shoulder = Vec2::new(sign * SHOULDER_W / 2.0, ys);
        let wrist = Vec2::new(sign * grip, 0.0);
        j.shoulder[s] = shoulder;
        j.wrist[s] = wrist;
        j.elbow[s] = two_link(shoulder, wrist, UPPER_ARM, FOREARM, Vec2::new(sign, 0.0));
        j.hip[s] = Vec2::new(sign * HIP_W / 2.0, ys + TORSO);
        j.knee[s] = j.hip[s] + Vec2::new(sign * 0.01, THIGH);
        j.ankle[s] = j.knee[s] + Vec2::new(0.0, SHIN);
    }
    j.head = Vec2::new(0.0, ys - NECK);
    j
}

/// Side view of a bench dip: hands on the bench edge, feet on the floor
/// (ground at y = 0, bench 0.40 high).
fn dip_figure(elbow_deg: f32, lean: f32) -> Joints {
    let wrist = Vec2::new(0.0, -0.40);
    let shoulder = wrist + Vec2::new(0.03, -arm_span(elbow_deg));
    // Elbows bend backwards (towards -x).
    let elbow = two_link(shoulder, wrist, UPPER_ARM, FOREARM, Vec2::new(-1.0, 0.0));
    let hip = shoulder - up_dir(lean) * TORSO;
    let ankle = Vec2::new(0.26, 0.0);
    let knee = two_link(hip, ankle, THIGH, SHIN, Vec2::new(0.3, -1.0));
    Joints::side(
        shoulder,
        elbow,
        wrist,
        hip,
        knee,
        ankle,
        up_dir(lean + 90.0),
        Vec2::new(1.0, 0.0),
    )
}

/// Side view, lying on the back with knees bent; `theta` lifts the hips
/// (degrees of torso elevation from the floor).
fn bridge_figure(theta: f32) -> Joints {
    let t = theta.to_radians();
    let shoulder = Vec2::new(-0.30, -0.05);
    let hip = shoulder + Vec2::new(t.cos(), -t.sin()) * TORSO;
    let ankle = Vec2::new(0.22, -0.02);
    let knee = two_link(hip, ankle, THIGH, SHIN, Vec2::new(0.0, -1.0));
    let torso_dir = normalized(shoulder - hip);
    let face = Vec2::new(0.0, -1.0);
    // Arms resting on the floor alongside the body.
    let elbow = shoulder - torso_dir * UPPER_ARM + Vec2::new(0.0, 0.03);
    let wrist = elbow - torso_dir * FOREARM + Vec2::new(0.0, 0.01);
    let mut j = Joints::side(
        shoulder,
        elbow,
        wrist,
        hip,
        knee,
        ankle,
        face,
        Vec2::new(1.0, 0.0),
    );
    j.head = shoulder + torso_dir * NECK;
    j.head_up = torso_dir;
    j
}

/// Standing side view with one knee driven up (`thigh` degrees forward of
/// straight down) on leg `leg`.
fn high_knee_figure(thigh: f32, leg: usize) -> Joints {
    let swing = thigh / 95.0 * 40.0;
    let mut j = standing_side(3.0, 180.0 - swing, 120.0 - swing);
    let hip = j.hip[leg];
    j.knee[leg] = hip + down_dir(thigh, 1.0) * THIGH;
    j.ankle[leg] = j.knee[leg] + Vec2::new(0.0, SHIN);
    j
}

/// Plank with one knee driven towards the chest by `drive` degrees.
fn mountain_climber_figure(drive: f32, leg: usize) -> Joints {
    let mut j = push_up_figure(170.0, 0.0);
    let hip = j.hip[leg];
    let back = normalized(j.ankle[leg] - hip);
    let base = back.y.atan2(back.x);
    let a = base - drive.to_radians();
    j.knee[leg] = hip + Vec2::new(a.cos(), a.sin()) * THIGH;
    // The shin folds back so the foot trails behind the knee, off the floor.
    let t = (drive / 105.0).clamp(0.0, 1.0);
    let fold = base + (200f32.to_radians() - base) * t;
    j.ankle[leg] = j.knee[leg] + Vec2::new(fold.cos(), fold.sin()) * SHIN;
    j
}

/// Side view wall sit (ground at y = 0, back against a wall behind).
fn wall_sit_figure(knee_deg: f32, lean: f32) -> Joints {
    let ankle = Vec2::new(0.0, 0.0);
    let knee = ankle + Vec2::new(0.0, -SHIN);
    let hip = knee + up_dir(-(180.0 - knee_deg)) * THIGH;
    let shoulder = hip + up_dir(lean) * TORSO;
    let elbow = shoulder + up_dir(170.0) * UPPER_ARM;
    let wrist = elbow + up_dir(150.0) * FOREARM;
    Joints::side(
        shoulder,
        elbow,
        wrist,
        hip,
        knee,
        ankle,
        up_dir(lean + 90.0),
        Vec2::new(1.0, 0.0),
    )
}

/// Linear blend of two figures (used for multi-stage moves like burpees).
fn blend(a: &Joints, b: &Joints, t: f32) -> Joints {
    let l = |x: [Vec2; 2], y: [Vec2; 2]| [x[0].lerp(y[0], t), x[1].lerp(y[1], t)];
    Joints {
        shoulder: l(a.shoulder, b.shoulder),
        elbow: l(a.elbow, b.elbow),
        wrist: l(a.wrist, b.wrist),
        hip: l(a.hip, b.hip),
        knee: l(a.knee, b.knee),
        ankle: l(a.ankle, b.ankle),
        head: a.head.lerp(b.head, t),
        head_up: normalized(a.head_up.lerp(b.head_up, t)),
        facing: match (a.facing, b.facing) {
            (Some(x), Some(y)) => Some(normalized(x.lerp(y, t))),
            (x, y) => x.or(y),
        },
        foot_dir: normalized(a.foot_dir.lerp(b.foot_dir, t)),
    }
}

fn translate(mut j: Joints, by: Vec2) -> Joints {
    for arr in [
        &mut j.shoulder,
        &mut j.elbow,
        &mut j.wrist,
        &mut j.hip,
        &mut j.knee,
        &mut j.ankle,
    ] {
        arr[0] = arr[0] + by;
        arr[1] = arr[1] + by;
    }
    j.head = j.head + by;
    j
}

/// Burpee: standing (d = 0) → deep squat with hands down (0.5) → plank (1).
fn burpee_figure(d: f32) -> Joints {
    let stand = standing_side(3.0, 178.0, 178.0);
    let squat = {
        let ankle = Vec2::new(0.0, 0.0);
        let shin = 35.0;
        let knee = ankle + up_dir(shin) * SHIN;
        let hip = knee + up_dir(shin - 115.0) * THIGH;
        let torso = 55.0;
        let shoulder = hip + up_dir(torso) * TORSO;
        let elbow = shoulder + up_dir(168.0) * UPPER_ARM;
        let wrist = elbow + up_dir(168.0) * FOREARM;
        Joints::side(
            shoulder,
            elbow,
            wrist,
            hip,
            knee,
            ankle,
            up_dir(torso + 90.0),
            Vec2::new(1.0, 0.0),
        )
    };
    let plank = push_up_figure(170.0, 0.0);
    // Put the plank's hands where the squat's hands are.
    let plank = translate(plank, Vec2::new(squat.wrist[0].x, 0.0));
    if d < 0.5 {
        blend(&stand, &squat, d / 0.5)
    } else {
        blend(&squat, &plank, (d - 0.5) / 0.5)
    }
}

/// Builds the joints for `kind` at depth `d` (0..1).
fn figure(
    kind: ExerciseKind,
    d: f32,
    flaw: Flaw,
    rep: i64,
    t_in_cycle: f32,
    alternate: bool,
) -> (Joints, bool) {
    use ExerciseKind::*;
    let shallow = flaw == Flaw::Shallow;
    let horizontal = matches!(
        kind,
        PushUp | Plank | SitUp | GluteBridge | Burpee | MountainClimber
    );
    let j = match kind {
        Squat => {
            let dd = if shallow { d * 0.45 } else { d };
            let knee_angle = lerp(175.0, 85.0, dd);
            let shin = lerp(2.0, 30.0, dd);
            let thigh = shin - (180.0 - knee_angle);
            let torso = lerp(3.0, if flaw == Flaw::Primary { 68.0 } else { 40.0 }, dd);
            let ankle = Vec2::new(0.0, 0.0);
            let knee = ankle + up_dir(shin) * SHIN;
            let hip = knee + up_dir(thigh) * THIGH;
            let shoulder = hip + up_dir(torso) * TORSO;
            let arm = lerp(178.0, 95.0, dd);
            let elbow = shoulder + up_dir(arm) * UPPER_ARM;
            let wrist = elbow + up_dir(arm) * FOREARM;
            let mut j = Joints::side(
                shoulder,
                elbow,
                wrist,
                hip,
                knee,
                ankle,
                up_dir(torso + 90.0),
                Vec2::new(1.0, 0.0),
            );
            if flaw == Flaw::Secondary {
                // Rushed rep: handled by the timeline; geometry is clean.
                j.foot_dir = Vec2::new(1.0, 0.0);
            }
            j
        }
        PushUp => {
            let dd = if shallow { d * 0.5 } else { d };
            let offset = match flaw {
                Flaw::Primary => 0.09,
                Flaw::Secondary => -0.10,
                _ => 0.0,
            };
            push_up_figure(lerp(170.0, 85.0, dd), offset)
        }
        Plank => {
            // A plank cycle: good, sagging, good, piking.
            let offset = match t_in_cycle {
                u if (0.33..0.46).contains(&u) && flaw != Flaw::None => 0.09,
                u if (0.75..0.88).contains(&u) && flaw != Flaw::None => -0.10,
                _ => 0.0,
            };
            push_up_figure(170.0, offset)
        }
        BicepCurl => {
            // Alternating: even reps use the left arm, odd reps the right.
            let (dl, dr) = match (alternate, rep % 2 == 0) {
                (false, _) => (d, d),
                (true, true) => (d, 0.0),
                (true, false) => (0.0, d),
            };
            let scale = if shallow { 0.55 } else { 1.0 };
            let drift = if flaw == Flaw::Primary { 45.0 } else { 0.0 };
            let swing = if flaw == Flaw::Secondary {
                -20.0 * d
            } else {
                0.0
            };
            let torso = 2.0 + swing;
            let arm = |dd: f32| {
                let ua = 180.0 - drift * dd;
                let e = lerp(165.0, 40.0, dd * scale);
                (ua, ua - 180.0 + e)
            };
            let (ual, fal) = arm(dl);
            let (uar, far) = arm(dr);
            let mut j = standing_side(torso, ual, fal);
            let sh = j.shoulder[1];
            j.elbow[1] = sh + up_dir(uar) * UPPER_ARM;
            j.wrist[1] = j.elbow[1] + up_dir(far) * FOREARM;
            j
        }
        ShoulderPress => {
            let dd = if shallow { d * 0.5 } else { d };
            let dr = if flaw == Flaw::Primary { dd * 0.55 } else { dd };
            let arm = |x: f32| (lerp(95.0, 165.0, x), lerp(180.0, 172.0, x));
            front_figure([arm(dd), arm(dr)], 4.0, 0.0)
        }
        LateralRaise => {
            let dd = if shallow { d * 0.5 } else { d };
            let top = if flaw == Flaw::Primary { 122.0 } else { 88.0 };
            let dr = if flaw == Flaw::Secondary {
                dd * 0.6
            } else {
                dd
            };
            let arm = |x: f32| {
                let a = lerp(12.0, top, x);
                (a, a - 6.0)
            };
            front_figure([arm(dd), arm(dr)], 4.0, 0.0)
        }
        JumpingJack => {
            let arms = if shallow { d * 0.5 } else { d };
            let spread = lerp(3.0, if flaw == Flaw::Primary { 6.0 } else { 17.0 }, d);
            let a = lerp(15.0, 165.0, arms);
            let lift = 0.04 * (std::f32::consts::PI * d).sin();
            front_figure([(a, a), (a, a)], spread, lift)
        }
        Lunge => {
            let dd = if shallow { d * 0.45 } else { d };
            let kf = lerp(175.0, 92.0, dd);
            let kb = lerp(175.0, 95.0, dd);
            let shin_f = lerp(2.0, 8.0, dd);
            let thigh_f = shin_f - (180.0 - kf);
            let ankle_f = Vec2::new(0.12, 0.0);
            let knee_f = ankle_f + up_dir(shin_f) * SHIN;
            let hip = knee_f + up_dir(thigh_f) * THIGH;
            let theta = lerp(12.0, 8.0, dd);
            let knee_b = hip + down_dir(theta, -1.0) * THIGH;
            let psi = theta + (180.0 - kb);
            let ankle_b = knee_b + down_dir(psi, -1.0) * SHIN;
            let torso = lerp(2.0, if flaw == Flaw::Primary { 40.0 } else { 5.0 }, dd);
            let shoulder = hip + up_dir(torso) * TORSO;
            let elbow = shoulder + up_dir(176.0) * UPPER_ARM;
            let wrist = elbow + up_dir(178.0) * FOREARM;
            let mut j = Joints::side(
                shoulder,
                elbow,
                wrist,
                hip,
                knee_f,
                ankle_f,
                up_dir(torso + 90.0),
                Vec2::new(1.0, 0.0),
            );
            // Alternate the front leg every rep.
            let (front, back) = if rep % 2 == 0 { (0, 1) } else { (1, 0) };
            let far = |i: usize| if i == 1 { FAR_SIDE } else { Vec2::default() };
            j.knee[front] = knee_f + far(front);
            j.ankle[front] = ankle_f + far(front);
            j.knee[back] = knee_b + far(back);
            j.ankle[back] = ankle_b + far(back);
            j
        }
        PullUp => {
            let e_min = match flaw {
                Flaw::Primary => 75.0,
                _ => 45.0,
            };
            let dd = if shallow { d * 0.45 } else { d };
            pull_up_figure(lerp(170.0, e_min, dd))
        }
        TricepDip => {
            let dd = if shallow { d * 0.5 } else { d };
            let lean = if flaw == Flaw::Primary {
                lerp(5.0, 42.0, dd)
            } else {
                5.0
            };
            dip_figure(lerp(170.0, 85.0, dd), lean)
        }
        GluteBridge => {
            let dd = if shallow { d * 0.5 } else { d };
            bridge_figure(lerp(3.0, 23.0, dd))
        }
        HighKnees => {
            let dd = if shallow { d * 0.55 } else { d };
            high_knee_figure(lerp(0.0, 95.0, dd), (rep % 2) as usize)
        }
        Burpee => burpee_figure(if shallow { d * 0.55 } else { d }),
        MountainClimber => {
            let dd = if shallow { d * 0.5 } else { d };
            mountain_climber_figure(lerp(0.0, 105.0, dd), (rep % 2) as usize)
        }
        WallSit => {
            let (knee, lean) = match t_in_cycle {
                u if (0.33..0.46).contains(&u) && flaw != Flaw::None => (125.0, 3.0),
                u if (0.75..0.88).contains(&u) && flaw != Flaw::None => (92.0, 32.0),
                _ => (92.0, 3.0),
            };
            wall_sit_figure(knee, lean)
        }
        SitUp => {
            let dd = if shallow { d * 0.5 } else { d };
            let phi = lerp(5.0, 78.0, dd).to_radians();
            let hip = Vec2::new(0.0, -0.06);
            let thigh_a = 50.0f32.to_radians();
            let knee = hip + Vec2::new(thigh_a.cos(), -thigh_a.sin()) * THIGH;
            let ankle_y = -0.02;
            let dy = ankle_y - knee.y;
            let dx = (SHIN * SHIN - dy * dy).max(0.0).sqrt();
            let ankle = Vec2::new(knee.x + dx, ankle_y);
            let torso_dir = Vec2::new(-phi.cos(), -phi.sin());
            let shoulder = hip + torso_dir * TORSO;
            let face = Vec2::new(phi.sin(), -phi.cos());
            // Arms crossed over the chest.
            let elbow = shoulder - torso_dir * 0.09 + face * 0.06;
            let wrist = shoulder - torso_dir * 0.02 + face * 0.08;
            Joints::side(
                shoulder,
                elbow,
                wrist,
                hip,
                knee,
                ankle,
                face,
                Vec2::new(1.0, 0.0),
            )
        }
    };
    (j, horizontal)
}

/// Deterministic pseudo-random value in [-1, 1].
fn noise(seed: u64, t: i64, i: usize, axis: u64) -> f32 {
    let mut z = seed
        ^ (t as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)
        ^ (i as u64).wrapping_mul(0xBF58_476D_1CE4_E5B9)
        ^ axis.wrapping_mul(0x94D0_49BB_1331_11EB);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^= z >> 31;
    (z >> 11) as f32 / (1u64 << 53) as f32 * 2.0 - 1.0
}

/// Which flaw a given rep uses.
pub fn flaw_for_rep(kind: ExerciseKind, plan: FlawPlan, rep: i64) -> Flaw {
    match plan {
        FlawPlan::None => Flaw::None,
        FlawPlan::Always(f) => f,
        FlawPlan::EveryNth(n) => {
            let n = n.max(1) as i64;
            if matches!(kind, ExerciseKind::Plank | ExerciseKind::WallSit) {
                return Flaw::Primary;
            }
            if rep % n == n - 1 {
                let list = flaws_for(kind);
                list[((rep / n) as usize) % list.len()]
            } else {
                Flaw::None
            }
        }
    }
}

/// Virtual camera for each exercise so the whole movement stays in frame:
/// `(width, height, pixels per body unit, origin of body coordinates)`.
fn framing(kind: ExerciseKind, horizontal: bool) -> (f32, f32, f32, Vec2) {
    use ExerciseKind::*;
    match kind {
        // Bar at the top of the picture.
        PullUp => (720.0, 1280.0, 950.0, Vec2::new(360.0, 140.0)),
        SitUp | GluteBridge => (1280.0, 720.0, 1000.0, Vec2::new(600.0, 600.0)),
        Burpee => (1280.0, 720.0, 600.0, Vec2::new(450.0, 665.0)),
        // Knee drives dip below the hands' level, so frame a little higher.
        MountainClimber => (1280.0, 720.0, 1000.0, Vec2::new(950.0, 540.0)),
        _ if horizontal => (1280.0, 720.0, 1000.0, Vec2::new(950.0, 600.0)),
        // Arms-out moves need the person further from the camera to fit.
        JumpingJack | LateralRaise => (720.0, 1280.0, 700.0, Vec2::new(360.0, 1235.0)),
        Squat => (720.0, 1280.0, 950.0, Vec2::new(150.0, 1235.0)), // hips back, arms forward
        Lunge => (720.0, 1280.0, 950.0, Vec2::new(380.0, 1235.0)), // back leg behind
        BicepCurl | HighKnees => (720.0, 1280.0, 950.0, Vec2::new(280.0, 1235.0)),
        TricepDip => (720.0, 1280.0, 950.0, Vec2::new(300.0, 1235.0)),
        WallSit => (720.0, 1280.0, 950.0, Vec2::new(380.0, 1235.0)),
        _ => (720.0, 1280.0, 950.0, Vec2::new(360.0, 1235.0)),
    }
}

/// Renders the figure at time `t_ms`. Returns the pose and the virtual image
/// size `(width, height)`.
pub fn synth_pose(kind: ExerciseKind, t_ms: i64, opts: &SynthOptions) -> (Pose, f32, f32) {
    let t = t_ms.max(0);
    let (rep, d, u) = if t < opts.lead_in_ms {
        (-1, 0.0, 0.0)
    } else {
        let tt = t - opts.lead_in_ms;
        let rep = tt / opts.period_ms;
        let u = (tt % opts.period_ms) as f32 / opts.period_ms as f32;
        (rep, rep_depth(u), u)
    };
    let flaw = if rep < 0 {
        Flaw::None
    } else {
        flaw_for_rep(kind, opts.flaws, rep)
    };
    let (joints, horizontal) = figure(kind, d, flaw, rep.max(0), u, opts.alternate_arms);
    let pts = joints.assemble();

    let (w, h, scale, origin) = framing(kind, horizontal);
    let mut landmarks = [Landmark::default(); LANDMARK_COUNT];
    for (i, l) in landmarks.iter_mut().enumerate() {
        let jitter =
            Vec2::new(noise(opts.seed, t, i, 1), noise(opts.seed, t, i, 2)) * opts.noise_px;
        *l = Landmark {
            pos: origin + pts[i] * scale + jitter,
            z: 0.0,
            likelihood: 0.98,
        };
    }
    (Pose { landmarks }, w, h)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::types::CameraView;
    use crate::engine::metrics::Metrics;

    fn metrics_at(kind: ExerciseKind, t: i64) -> Metrics {
        let (pose, _, _) = synth_pose(kind, t, &SynthOptions::clean(kind));
        Metrics::compute(&pose, 0.5)
    }

    /// Time of the deepest point of the first rep.
    fn peak_time(kind: ExerciseKind) -> i64 {
        let o = SynthOptions::clean(kind);
        o.lead_in_ms + (o.period_ms as f32 * 0.55) as i64
    }

    #[test]
    fn squat_angles() {
        let rest = metrics_at(ExerciseKind::Squat, 0);
        let bottom = metrics_at(ExerciseKind::Squat, peak_time(ExerciseKind::Squat));
        assert!((rest.knee.avg().unwrap() - 175.0).abs() < 1.0);
        assert!((bottom.knee.avg().unwrap() - 85.0).abs() < 1.0);
        assert_eq!(rest.view, CameraView::Side);
    }

    #[test]
    fn push_up_angles() {
        let top = metrics_at(ExerciseKind::PushUp, 0);
        let bottom = metrics_at(ExerciseKind::PushUp, peak_time(ExerciseKind::PushUp));
        assert!((top.elbow.avg().unwrap() - 170.0).abs() < 1.0);
        assert!((bottom.elbow.avg().unwrap() - 85.0).abs() < 1.0);
        assert!(top.body_line.avg().unwrap() > 178.0);
        assert!(top.torso_lean.unwrap() > 60.0);
        assert_eq!(top.view, CameraView::Side);
    }

    #[test]
    fn front_view_exercises_face_camera() {
        for kind in [
            ExerciseKind::ShoulderPress,
            ExerciseKind::JumpingJack,
            ExerciseKind::LateralRaise,
        ] {
            assert_eq!(metrics_at(kind, 0).view, CameraView::Front, "{kind:?}");
        }
    }

    #[test]
    fn sit_up_hip_angle_range() {
        let rest = metrics_at(ExerciseKind::SitUp, 0);
        let top = metrics_at(ExerciseKind::SitUp, peak_time(ExerciseKind::SitUp));
        assert!(rest.hip.avg().unwrap() > 120.0, "{:?}", rest.hip);
        assert!(top.hip.avg().unwrap() < 60.0, "{:?}", top.hip);
    }

    #[test]
    fn deterministic_noise() {
        let o = SynthOptions::demo(ExerciseKind::Squat);
        let a = synth_pose(ExerciseKind::Squat, 1234, &o).0;
        let b = synth_pose(ExerciseKind::Squat, 1234, &o).0;
        assert_eq!(a, b);
        assert!((-1.0..=1.0).contains(&noise(1, 2, 3, 4)));
    }

    #[test]
    fn landmarks_stay_inside_image() {
        for kind in crate::engine::exercises::ALL {
            // The demo plan includes every flaw variant.
            let o = SynthOptions::demo(kind);
            for t in (0..o.lead_in_ms + o.period_ms * 8).step_by(50) {
                let (pose, w, h) = synth_pose(kind, t, &o);
                for l in pose.landmarks.iter() {
                    assert!(
                        l.pos.x >= 0.0 && l.pos.x <= w && l.pos.y >= 0.0 && l.pos.y <= h,
                        "{kind:?} t={t} {l:?}"
                    );
                }
            }
        }
    }
}
