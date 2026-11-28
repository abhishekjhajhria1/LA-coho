//! Rep Coach core: camera-pose based repetition counting and form coaching.
//!
//! * [`engine`] — pure Rust analysis (geometry, filtering, rep state machine,
//!   form checks, synthetic poses). Fully unit tested with `cargo test`.
//! * [`api`] — the thin surface exposed to Flutter via flutter_rust_bridge.

pub mod api;
pub mod engine;
mod frb_generated;
