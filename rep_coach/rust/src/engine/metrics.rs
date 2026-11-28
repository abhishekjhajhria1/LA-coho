//! Per-frame biomechanical measurements derived from a pose.

use super::geometry::{angle_at, angle_from_vertical, offset_below_line, Vec2};
use super::pose::{Pose, SideIdx, LEFT, RIGHT};
use crate::api::types::CameraView;

/// Shoulder separation / torso length below which we call the view "side".
const SIDE_VIEW_RATIO: f32 = 0.35;
/// Shoulder separation / torso length above which we call the view "front".
const FRONT_VIEW_RATIO: f32 = 0.55;

/// A measurement taken on both sides of the body. Each side carries the
/// value and a confidence weight (the minimum likelihood of the joints used).
#[derive(Debug, Clone, Copy, Default, PartialEq)]
pub struct Bilateral {
    pub left: Option<(f32, f32)>,
    pub right: Option<(f32, f32)>,
}

impl Bilateral {
    pub fn left(&self) -> Option<f32> {
        self.left.map(|v| v.0)
    }

    pub fn right(&self) -> Option<f32> {
        self.right.map(|v| v.0)
    }

    /// Confidence-weighted mean of the visible sides.
    pub fn avg(&self) -> Option<f32> {
        match (self.left, self.right) {
            (Some((l, wl)), Some((r, wr))) => {
                let w = wl + wr;
                if w <= f32::EPSILON {
                    Some((l + r) / 2.0)
                } else {
                    Some((l * wl + r * wr) / w)
                }
            }
            (Some((l, _)), None) => Some(l),
            (None, Some((r, _))) => Some(r),
            (None, None) => None,
        }
    }

    pub fn min(&self) -> Option<f32> {
        match (self.left(), self.right()) {
            (Some(l), Some(r)) => Some(l.min(r)),
            (l, r) => l.or(r),
        }
    }

    pub fn max(&self) -> Option<f32> {
        match (self.left(), self.right()) {
            (Some(l), Some(r)) => Some(l.max(r)),
            (l, r) => l.or(r),
        }
    }

    /// Absolute left/right difference, only when both sides are visible.
    pub fn diff(&self) -> Option<f32> {
        Some((self.left()? - self.right()?).abs())
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Metrics {
    /// Hip–knee–ankle angle (180 = straight leg).
    pub knee: Bilateral,
    /// Shoulder–hip–knee angle (180 = standing straight).
    pub hip: Bilateral,
    /// Shoulder–elbow–wrist angle (180 = straight arm).
    pub elbow: Bilateral,
    /// Hip–shoulder–elbow angle: 0 = arm by the side, 90 = arm horizontal,
    /// 180 = arm overhead.
    pub shoulder: Bilateral,
    /// Shoulder–hip–ankle angle (180 = straight body line).
    pub body_line: Bilateral,
    /// Hip distance from the shoulder–ankle line relative to body length.
    /// Positive = hips below the line (sagging), negative = above (piking).
    pub hip_offset: Option<f32>,
    /// Torso angle from vertical (0 = upright, 90 = horizontal).
    pub torso_lean: Option<f32>,
    /// Shoulder-centre to hip-centre distance in pixels (body scale).
    pub torso_len: Option<f32>,
    pub view: CameraView,
    /// Knee separation / ankle separation (front view). < 1 means knees
    /// are closer together than the feet.
    pub knee_width_ratio: Option<f32>,
    /// Ankle separation / shoulder separation (front view).
    pub feet_width_ratio: Option<f32>,
    /// Vertical wrist difference / torso length.
    pub wrist_height_diff: Option<f32>,
    /// How far the nose is above the hands, relative to torso length
    /// (positive = chin over the bar in a pull-up).
    pub chin_above_hands: Option<f32>,
    /// Every visible wrist is above its shoulder (hanging, pressing overhead).
    pub wrists_above_shoulders: Option<bool>,
}

fn joint_angle(pose: &Pose, a: usize, b: usize, c: usize, thr: f32) -> Option<(f32, f32)> {
    let w = pose.min_likelihood(&[a, b, c]);
    if w < thr {
        return None;
    }
    angle_at(pose.p(a), pose.p(b), pose.p(c)).map(|v| (v, w))
}

fn bilateral(pose: &Pose, thr: f32, f: impl Fn(&SideIdx) -> [usize; 3]) -> Bilateral {
    let [a, b, c] = f(&LEFT);
    let [d, e, g] = f(&RIGHT);
    Bilateral {
        left: joint_angle(pose, a, b, c, thr),
        right: joint_angle(pose, d, e, g, thr),
    }
}

/// Midpoint of a left/right pair, falling back to whichever side is visible.
fn center(pose: &Pose, l: usize, r: usize, thr: f32) -> Option<Vec2> {
    match (pose.likelihood(l) >= thr, pose.likelihood(r) >= thr) {
        (true, true) => Some(pose.p(l).mid(pose.p(r))),
        (true, false) => Some(pose.p(l)),
        (false, true) => Some(pose.p(r)),
        (false, false) => None,
    }
}

impl Metrics {
    pub fn compute(pose: &Pose, thr: f32) -> Metrics {
        let knee = bilateral(pose, thr, |s| [s.hip, s.knee, s.ankle]);
        let hip = bilateral(pose, thr, |s| [s.shoulder, s.hip, s.knee]);
        let elbow = bilateral(pose, thr, |s| [s.shoulder, s.elbow, s.wrist]);
        let shoulder = bilateral(pose, thr, |s| [s.hip, s.shoulder, s.elbow]);
        let body_line = bilateral(pose, thr, |s| [s.shoulder, s.hip, s.ankle]);

        let mut offsets = Vec::with_capacity(2);
        for s in [&LEFT, &RIGHT] {
            if pose.all_visible(&[s.shoulder, s.hip, s.ankle], thr) {
                if let Some(o) =
                    offset_below_line(pose.p(s.hip), pose.p(s.shoulder), pose.p(s.ankle))
                {
                    offsets.push(o);
                }
            }
        }
        let hip_offset = if offsets.is_empty() {
            None
        } else {
            Some(offsets.iter().sum::<f32>() / offsets.len() as f32)
        };

        let sh_c = center(pose, LEFT.shoulder, RIGHT.shoulder, thr);
        let hip_c = center(pose, LEFT.hip, RIGHT.hip, thr);
        let (torso_lean, torso_len) = match (sh_c, hip_c) {
            (Some(s), Some(h)) => {
                let len = s.dist(h);
                if len > 1e-3 {
                    (angle_from_vertical(s - h), Some(len))
                } else {
                    (None, None)
                }
            }
            _ => (None, None),
        };

        let both = |a: usize, b: usize| pose.likelihood(a) >= thr && pose.likelihood(b) >= thr;
        let shoulders_visible = both(LEFT.shoulder, RIGHT.shoulder);

        let view = match torso_len {
            Some(len) if shoulders_visible && both(LEFT.hip, RIGHT.hip) => {
                let ratio = pose.p(LEFT.shoulder).dist(pose.p(RIGHT.shoulder)) / len;
                if ratio < SIDE_VIEW_RATIO {
                    CameraView::Side
                } else if ratio > FRONT_VIEW_RATIO {
                    CameraView::Front
                } else {
                    CameraView::Angled
                }
            }
            _ => CameraView::Unknown,
        };

        let x_dist = |a: usize, b: usize| (pose.p(a).x - pose.p(b).x).abs();
        let min_sep = torso_len.unwrap_or(0.0) * 0.05;

        let knee_width_ratio = if both(LEFT.knee, RIGHT.knee) && both(LEFT.ankle, RIGHT.ankle) {
            let ankles = x_dist(LEFT.ankle, RIGHT.ankle);
            (ankles > min_sep.max(1e-3)).then(|| x_dist(LEFT.knee, RIGHT.knee) / ankles)
        } else {
            None
        };

        let feet_width_ratio = if both(LEFT.ankle, RIGHT.ankle) && shoulders_visible {
            let shoulders = x_dist(LEFT.shoulder, RIGHT.shoulder);
            (shoulders > min_sep.max(1e-3)).then(|| x_dist(LEFT.ankle, RIGHT.ankle) / shoulders)
        } else {
            None
        };

        let wrist_height_diff = match torso_len {
            Some(len) if both(LEFT.wrist, RIGHT.wrist) => {
                Some((pose.p(LEFT.wrist).y - pose.p(RIGHT.wrist).y).abs() / len)
            }
            _ => None,
        };

        let wrists: Vec<f32> = [LEFT.wrist, RIGHT.wrist]
            .into_iter()
            .filter(|&w| pose.likelihood(w) >= thr)
            .map(|w| pose.p(w).y)
            .collect();
        let chin_above_hands = match torso_len {
            Some(len) if !wrists.is_empty() && pose.likelihood(super::pose::lm::NOSE) >= thr => {
                let hands = wrists.iter().sum::<f32>() / wrists.len() as f32;
                Some((hands - pose.p(super::pose::lm::NOSE).y) / len)
            }
            _ => None,
        };
        let mut seen = false;
        let mut all_above = true;
        for s in [&LEFT, &RIGHT] {
            if pose.all_visible(&[s.wrist, s.shoulder], thr) {
                seen = true;
                all_above &= pose.p(s.wrist).y < pose.p(s.shoulder).y;
            }
        }
        let wrists_above_shoulders = seen.then_some(all_above);

        Metrics {
            knee,
            hip,
            elbow,
            shoulder,
            body_line,
            hip_offset,
            torso_lean,
            torso_len,
            view,
            knee_width_ratio,
            feet_width_ratio,
            wrist_height_diff,
            chin_above_hands,
            wrists_above_shoulders,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::engine::pose::{lm, Landmark, LANDMARK_COUNT};

    fn standing_front() -> Pose {
        let mut landmarks = [Landmark {
            pos: Vec2::new(0.0, 0.0),
            z: 0.0,
            likelihood: 0.99,
        }; LANDMARK_COUNT];
        let mut set = |i: usize, x: f32, y: f32| landmarks[i].pos = Vec2::new(x, y);
        set(lm::LEFT_SHOULDER, 400.0, 300.0);
        set(lm::RIGHT_SHOULDER, 200.0, 300.0);
        set(lm::LEFT_ELBOW, 410.0, 450.0);
        set(lm::RIGHT_ELBOW, 190.0, 450.0);
        set(lm::LEFT_WRIST, 415.0, 600.0);
        set(lm::RIGHT_WRIST, 185.0, 600.0);
        set(lm::LEFT_HIP, 360.0, 600.0);
        set(lm::RIGHT_HIP, 240.0, 600.0);
        set(lm::LEFT_KNEE, 360.0, 840.0);
        set(lm::RIGHT_KNEE, 240.0, 840.0);
        set(lm::LEFT_ANKLE, 360.0, 1080.0);
        set(lm::RIGHT_ANKLE, 240.0, 1080.0);
        Pose { landmarks }
    }

    #[test]
    fn standing_person_metrics() {
        let m = Metrics::compute(&standing_front(), 0.5);
        assert!(m.knee.avg().unwrap() > 179.0);
        assert!(m.hip.avg().unwrap() > 170.0);
        assert!(m.elbow.avg().unwrap() > 170.0);
        assert!(m.shoulder.avg().unwrap() < 20.0);
        assert!(m.torso_lean.unwrap() < 1.0);
        assert_eq!(m.view, CameraView::Front);
        assert!((m.knee_width_ratio.unwrap() - 1.0).abs() < 1e-3);
        assert!(m.wrist_height_diff.unwrap() < 1e-3);
    }

    #[test]
    fn invisible_joints_are_skipped() {
        let mut pose = standing_front();
        pose.landmarks[lm::LEFT_KNEE].likelihood = 0.1;
        let m = Metrics::compute(&pose, 0.5);
        assert!(m.knee.left.is_none());
        assert!(m.knee.right.is_some());
        assert!(m.knee_width_ratio.is_none());
    }

    #[test]
    fn bilateral_helpers() {
        let b = Bilateral {
            left: Some((100.0, 1.0)),
            right: Some((140.0, 3.0)),
        };
        assert_eq!(b.avg(), Some(130.0));
        assert_eq!(b.min(), Some(100.0));
        assert_eq!(b.max(), Some(140.0));
        assert_eq!(b.diff(), Some(40.0));
        let one = Bilateral {
            left: None,
            right: Some((90.0, 1.0)),
        };
        assert_eq!(one.avg(), Some(90.0));
        assert_eq!(one.diff(), None);
    }
}
