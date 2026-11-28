//! Pose representation following the 33-landmark BlazePose topology used by
//! Google ML Kit pose detection (and MediaPipe Pose).

use super::geometry::Vec2;

pub const LANDMARK_COUNT: usize = 33;
pub const VALUES_PER_LANDMARK: usize = 4;
pub const FLAT_LEN: usize = LANDMARK_COUNT * VALUES_PER_LANDMARK;

/// Landmark indices (same order as ML Kit's `PoseLandmarkType`).
pub mod lm {
    pub const NOSE: usize = 0;
    pub const LEFT_EYE_INNER: usize = 1;
    pub const LEFT_EYE: usize = 2;
    pub const LEFT_EYE_OUTER: usize = 3;
    pub const RIGHT_EYE_INNER: usize = 4;
    pub const RIGHT_EYE: usize = 5;
    pub const RIGHT_EYE_OUTER: usize = 6;
    pub const LEFT_EAR: usize = 7;
    pub const RIGHT_EAR: usize = 8;
    pub const MOUTH_LEFT: usize = 9;
    pub const MOUTH_RIGHT: usize = 10;
    pub const LEFT_SHOULDER: usize = 11;
    pub const RIGHT_SHOULDER: usize = 12;
    pub const LEFT_ELBOW: usize = 13;
    pub const RIGHT_ELBOW: usize = 14;
    pub const LEFT_WRIST: usize = 15;
    pub const RIGHT_WRIST: usize = 16;
    pub const LEFT_PINKY: usize = 17;
    pub const RIGHT_PINKY: usize = 18;
    pub const LEFT_INDEX: usize = 19;
    pub const RIGHT_INDEX: usize = 20;
    pub const LEFT_THUMB: usize = 21;
    pub const RIGHT_THUMB: usize = 22;
    pub const LEFT_HIP: usize = 23;
    pub const RIGHT_HIP: usize = 24;
    pub const LEFT_KNEE: usize = 25;
    pub const RIGHT_KNEE: usize = 26;
    pub const LEFT_ANKLE: usize = 27;
    pub const RIGHT_ANKLE: usize = 28;
    pub const LEFT_HEEL: usize = 29;
    pub const RIGHT_HEEL: usize = 30;
    pub const LEFT_FOOT_INDEX: usize = 31;
    pub const RIGHT_FOOT_INDEX: usize = 32;
}

#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct Landmark {
    pub pos: Vec2,
    pub z: f32,
    pub likelihood: f32,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Pose {
    pub landmarks: [Landmark; LANDMARK_COUNT],
}

/// Joint indices for one side of the body.
#[derive(Debug, Clone, Copy)]
pub struct SideIdx {
    pub shoulder: usize,
    pub elbow: usize,
    pub wrist: usize,
    pub hip: usize,
    pub knee: usize,
    pub ankle: usize,
}

pub const LEFT: SideIdx = SideIdx {
    shoulder: lm::LEFT_SHOULDER,
    elbow: lm::LEFT_ELBOW,
    wrist: lm::LEFT_WRIST,
    hip: lm::LEFT_HIP,
    knee: lm::LEFT_KNEE,
    ankle: lm::LEFT_ANKLE,
};

pub const RIGHT: SideIdx = SideIdx {
    shoulder: lm::RIGHT_SHOULDER,
    elbow: lm::RIGHT_ELBOW,
    wrist: lm::RIGHT_WRIST,
    hip: lm::RIGHT_HIP,
    knee: lm::RIGHT_KNEE,
    ankle: lm::RIGHT_ANKLE,
};

impl Pose {
    /// Parses `[x, y, z, likelihood] * 33`. Returns `None` if the slice is too
    /// short or contains non-finite coordinates.
    pub fn from_flat(data: &[f32]) -> Option<Pose> {
        if data.len() < FLAT_LEN {
            return None;
        }
        let mut landmarks = [Landmark::default(); LANDMARK_COUNT];
        for (i, l) in landmarks.iter_mut().enumerate() {
            let o = i * VALUES_PER_LANDMARK;
            let (x, y, z, p) = (data[o], data[o + 1], data[o + 2], data[o + 3]);
            if !x.is_finite() || !y.is_finite() {
                return None;
            }
            *l = Landmark {
                pos: Vec2::new(x, y),
                z: if z.is_finite() { z } else { 0.0 },
                likelihood: if p.is_finite() {
                    p.clamp(0.0, 1.0)
                } else {
                    0.0
                },
            };
        }
        Some(Pose { landmarks })
    }

    pub fn to_flat(&self) -> Vec<f32> {
        let mut out = Vec::with_capacity(FLAT_LEN);
        for l in &self.landmarks {
            out.extend_from_slice(&[l.pos.x, l.pos.y, l.z, l.likelihood]);
        }
        out
    }

    pub fn p(&self, i: usize) -> Vec2 {
        self.landmarks[i].pos
    }

    pub fn likelihood(&self, i: usize) -> f32 {
        self.landmarks[i].likelihood
    }

    /// Minimum likelihood over a set of landmarks.
    pub fn min_likelihood(&self, idx: &[usize]) -> f32 {
        idx.iter()
            .map(|&i| self.likelihood(i))
            .fold(1.0_f32, f32::min)
    }

    pub fn all_visible(&self, idx: &[usize], threshold: f32) -> bool {
        self.min_likelihood(idx) >= threshold
    }

    /// Mean likelihood of all landmarks: a rough "is anyone there" score.
    pub fn overall_likelihood(&self) -> f32 {
        self.landmarks.iter().map(|l| l.likelihood).sum::<f32>() / LANDMARK_COUNT as f32
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flat_roundtrip() {
        let data: Vec<f32> = (0..FLAT_LEN).map(|i| (i % 4) as f32 * 0.25).collect();
        let pose = Pose::from_flat(&data).unwrap();
        assert_eq!(pose.to_flat(), data);
    }

    #[test]
    fn rejects_short_or_nan() {
        assert!(Pose::from_flat(&[0.0; 10]).is_none());
        let mut data = vec![0.5; FLAT_LEN];
        data[4] = f32::NAN;
        assert!(Pose::from_flat(&data).is_none());
    }
}
