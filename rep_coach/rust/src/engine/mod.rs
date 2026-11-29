//! Pure-Rust exercise analysis engine (no Flutter dependencies).
//!
//! Pipeline per camera frame:
//! `Pose` → [`metrics::Metrics`] (joint angles, body line, view) →
//! One-Euro smoothed signal → [`counter::RepCounter`] state machine →
//! form checks + cue rate limiting in [`session::Session`].

pub mod counter;
pub mod exercises;
pub mod filter;
pub mod geometry;
pub mod health;
pub mod i18n;
pub mod metrics;
pub mod pose;
pub mod progress;
pub mod session;
pub mod synth;

#[cfg(test)]
mod tests;
