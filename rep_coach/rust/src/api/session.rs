use flutter_rust_bridge::frb;

use crate::api::types::*;
use crate::engine::pose::{Pose, FLAT_LEN};
use crate::engine::session::{default_config, Session};
use crate::engine::synth::{synth_pose, SynthOptions};

/// A live workout session. Feed it one pose per camera frame.
#[frb(opaque)]
pub struct RepSession {
    inner: Session,
}

impl RepSession {
    #[frb(sync)]
    pub fn new(exercise: ExerciseKind, config: SessionConfig) -> RepSession {
        RepSession {
            inner: Session::new(exercise, config),
        }
    }

    /// `landmarks` holds 33 x (x, y, z, likelihood) in image pixels, in ML Kit
    /// `PoseLandmarkType` order. `timestamp_ms` must be monotonic.
    #[frb(sync)]
    pub fn process_pose(&mut self, landmarks: Vec<f32>, timestamp_ms: i64) -> FrameFeedback {
        let pose = Pose::from_flat(&landmarks);
        self.inner.process(pose.as_ref(), timestamp_ms)
    }

    /// Call when the detector found nobody in the frame.
    #[frb(sync)]
    pub fn process_empty_frame(&mut self, timestamp_ms: i64) -> FrameFeedback {
        self.inner.process(None, timestamp_ms)
    }

    #[frb(sync)]
    pub fn summary(&self) -> SessionSummary {
        self.inner.summary()
    }

    #[frb(sync)]
    pub fn reset(&mut self) {
        self.inner.reset();
    }

    #[frb(sync, getter)]
    pub fn exercise(&self) -> ExerciseKind {
        self.inner.kind()
    }
}

#[frb(sync)]
pub fn default_session_config() -> SessionConfig {
    default_config()
}

/// Number of floats expected by [`RepSession::process_pose`].
#[frb(sync)]
pub fn landmark_values_len() -> u32 {
    FLAT_LEN as u32
}

/// A synthetic person performing `exercise` at `timestamp_ms`, with an
/// occasional deliberate mistake, for trying the coach without a camera.
#[frb(sync)]
pub fn demo_frame(exercise: ExerciseKind, timestamp_ms: i64) -> DemoFrame {
    let (pose, w, h) = synth_pose(exercise, timestamp_ms, &SynthOptions::demo(exercise));
    DemoFrame {
        landmarks: pose.to_flat(),
        image_width: w,
        image_height: h,
    }
}
