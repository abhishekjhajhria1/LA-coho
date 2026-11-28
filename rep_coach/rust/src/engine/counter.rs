//! Hysteresis state machine that turns a smoothed joint-angle signal into
//! repetitions.
//!
//! ```text
//!            leave rest           pass peak         retreat 10°
//!  Rest ───────────────► Moving ───────────► Peak ─────────────► Returning
//!   ▲                      │                  │                     │
//!   │ back in rest zone    │ back in rest     │ back in rest        │ back in rest
//!   │ (partial attempt)    │ (partial)        │ (REP!)              │ (REP!)
//!   └──────────────────────┴──────────────────┴─────────────────────┘
//! ```
//!
//! `Waiting` precedes `Rest`: the user must hold the start position briefly
//! before anything is counted, which prevents counting while walking into
//! the frame.

use super::exercises::RepSpec;
use crate::api::types::RepPhase;

/// Time the start position must be held before counting begins.
pub const READY_HOLD_MS: i64 = 400;
/// After this long without a usable signal the counter re-arms.
pub const LOST_TRACKING_MS: i64 = 1500;
/// A single rep taking longer than this is abandoned.
pub const MAX_REP_MS: i64 = 15_000;
/// Hysteresis margin (degrees) for leaving the rest zone.
const LEAVE_MARGIN: f32 = 5.0;
/// Retreat from the deepest point (degrees) that marks the way back.
const RETURN_MARGIN: f32 = 10.0;
/// Samples within this many degrees of the deepest point count as "at the
/// far end" when splitting a rep into its outward and return halves.
const NEAR_DEEPEST: f32 = 6.0;

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum CounterEvent {
    /// The user became ready (start position held).
    Ready,
    /// A new rep started. `lockout_ok` tells whether the start position was
    /// fully reached before it (e.g. arms locked out in a push-up).
    Started { lockout_ok: bool },
    /// A counted repetition.
    Rep {
        duration_ms: u32,
        deepest: f32,
        full_range: bool,
        too_fast: bool,
        /// Start of the rep until the far end was first reached.
        out_ms: u32,
        /// Last moment at the far end until back in the start position.
        return_ms: u32,
        /// Range of motion reached, 100 = target depth.
        range_pct: u8,
    },
    /// The user moved but turned back before the rep counted.
    Partial { deepest: f32 },
}

#[derive(Debug, Clone)]
pub struct RepCounter {
    spec: RepSpec,
    phase: RepPhase,
    ready_since: Option<i64>,
    rep_start: i64,
    deepest: f32,
    rest_extreme: f32,
    last_value: Option<f32>,
    last_valid_ts: Option<i64>,
    reps: u32,
    /// Trajectory of the current rep, for tempo analysis.
    samples: Vec<(i64, f32)>,
}

impl RepCounter {
    pub fn new(spec: RepSpec) -> Self {
        Self {
            spec,
            phase: RepPhase::Waiting,
            ready_since: None,
            rep_start: 0,
            deepest: spec.rest,
            rest_extreme: spec.rest,
            last_value: None,
            last_valid_ts: None,
            reps: 0,
            samples: Vec::with_capacity(256),
        }
    }

    pub fn phase(&self) -> RepPhase {
        self.phase
    }

    pub fn reps(&self) -> u32 {
        self.reps
    }

    pub fn last_value(&self) -> Option<f32> {
        self.last_value
    }

    pub fn progress(&self) -> f32 {
        match (self.phase, self.last_value) {
            (RepPhase::Waiting, _) | (_, None) => 0.0,
            (_, Some(v)) => self.spec.progress(v),
        }
    }

    pub fn is_active_rep(&self) -> bool {
        matches!(
            self.phase,
            RepPhase::Moving | RepPhase::Peak | RepPhase::Returning
        )
    }

    fn rearm(&mut self) {
        self.phase = RepPhase::Waiting;
        self.ready_since = None;
    }

    fn enter_rest(&mut self, v: f32) {
        self.phase = RepPhase::Rest;
        self.rest_extreme = v;
    }

    /// Feeds one (smoothed) sample. `None` means the joints were not visible.
    pub fn update(&mut self, value: Option<f32>, ts: i64) -> Option<CounterEvent> {
        let Some(v) = value else {
            self.last_value = None;
            if let Some(last) = self.last_valid_ts {
                if ts - last > LOST_TRACKING_MS && self.phase != RepPhase::Waiting {
                    self.rearm();
                }
            }
            self.ready_since = None;
            return None;
        };
        self.last_value = Some(v);
        self.last_valid_ts = Some(ts);
        let s = self.spec;

        if self.is_active_rep() && ts - self.rep_start > MAX_REP_MS {
            self.rearm();
        }

        match self.phase {
            RepPhase::Waiting => {
                if s.in_rest(v) {
                    let since = *self.ready_since.get_or_insert(ts);
                    if ts - since >= READY_HOLD_MS {
                        self.enter_rest(v);
                        return Some(CounterEvent::Ready);
                    }
                } else {
                    self.ready_since = None;
                }
                None
            }
            RepPhase::Rest => {
                self.rest_extreme = s.shallower(self.rest_extreme, v);
                let leave_at = if s.rest_high {
                    s.rest - LEAVE_MARGIN
                } else {
                    s.rest + LEAVE_MARGIN
                };
                if s.beyond(v, leave_at) {
                    self.phase = RepPhase::Moving;
                    self.rep_start = ts;
                    self.deepest = v;
                    self.samples.clear();
                    self.samples.push((ts, v));
                    let lockout_ok = s
                        .rest_target
                        .is_none_or(|t| !s.beyond(self.rest_extreme, t));
                    return Some(CounterEvent::Started { lockout_ok });
                }
                None
            }
            RepPhase::Moving | RepPhase::Peak | RepPhase::Returning => {
                self.deepest = s.deeper(self.deepest, v);
                self.samples.push((ts, v));
                if s.in_rest(v) {
                    return self.finish(v, ts);
                }
                match self.phase {
                    RepPhase::Moving if s.beyond(v, s.peak) => self.phase = RepPhase::Peak,
                    RepPhase::Peak if (v - self.deepest).abs() > RETURN_MARGIN => {
                        self.phase = RepPhase::Returning
                    }
                    _ => {}
                }
                None
            }
            RepPhase::Holding | RepPhase::HoldPaused => None,
        }
    }

    fn finish(&mut self, v: f32, ts: i64) -> Option<CounterEvent> {
        let s = self.spec;
        let counted = self.phase != RepPhase::Moving;
        let duration = (ts - self.rep_start).max(0);
        let deepest = self.deepest;
        self.enter_rest(v);
        if !counted {
            return s
                .beyond(deepest, s.partial)
                .then_some(CounterEvent::Partial { deepest });
        }
        if duration < s.min_rep_ms as i64 {
            // Too quick to be a real rep: treat as tracking noise.
            return None;
        }
        self.reps += 1;
        let near = |&&(_, x): &&(i64, f32)| (x - deepest).abs() <= NEAR_DEEPEST;
        let first_near = self.samples.iter().find(near).map_or(ts, |p| p.0);
        let last_near = self.samples.iter().rev().find(near).map_or(ts, |p| p.0);
        Some(CounterEvent::Rep {
            duration_ms: duration as u32,
            deepest,
            full_range: s.reached(deepest, s.target),
            too_fast: s.fast_rep_ms > 0 && duration < s.fast_rep_ms as i64,
            out_ms: (first_near - self.rep_start).max(0) as u32,
            return_ms: (ts - last_near).max(0) as u32,
            range_pct: (s.progress(deepest) * 100.0).round() as u8,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::types::ExerciseKind;
    use crate::engine::exercises::{spec, Mode};

    fn squat_counter() -> RepCounter {
        let Mode::Reps(r) = spec(ExerciseKind::Squat).mode else {
            panic!()
        };
        RepCounter::new(r)
    }

    /// Feeds a piecewise-linear angle trajectory sampled at 30 fps.
    fn feed(c: &mut RepCounter, t0: i64, points: &[(i64, f32)]) -> (Vec<CounterEvent>, i64) {
        let mut events = vec![];
        let mut t = t0;
        for w in points.windows(2) {
            let ((d0, a0), (d1, a1)) = (w[0], w[1]);
            let _ = d0;
            let steps = (d1 / 33).max(1);
            for i in 0..steps {
                let v = a0 + (a1 - a0) * (i as f32 / steps as f32);
                if let Some(e) = c.update(Some(v), t) {
                    events.push(e);
                }
                t += 33;
            }
        }
        (events, t)
    }

    #[test]
    fn needs_ready_hold_before_counting() {
        let mut c = squat_counter();
        assert_eq!(c.update(Some(175.0), 0), None);
        assert_eq!(c.phase(), RepPhase::Waiting);
        assert_eq!(c.update(Some(175.0), 450), Some(CounterEvent::Ready));
        assert_eq!(c.phase(), RepPhase::Rest);
    }

    #[test]
    fn counts_full_squats() {
        let mut c = squat_counter();
        let (_, mut t) = feed(&mut c, 0, &[(0, 175.0), (600, 175.0)]);
        for _ in 0..3 {
            let (ev, t2) = feed(
                &mut c,
                t,
                &[(0, 175.0), (1000, 85.0), (1000, 175.0), (300, 175.0)],
            );
            t = t2;
            assert!(ev.iter().any(|e| matches!(
                e,
                CounterEvent::Rep {
                    full_range: true,
                    too_fast: false,
                    ..
                }
            )));
        }
        assert_eq!(c.reps(), 3);
    }

    #[test]
    fn shallow_attempt_is_partial_not_counted() {
        let mut c = squat_counter();
        let (_, t) = feed(&mut c, 0, &[(0, 175.0), (600, 175.0)]);
        let (ev, _) = feed(
            &mut c,
            t,
            &[(0, 175.0), (800, 130.0), (800, 175.0), (300, 175.0)],
        );
        assert_eq!(c.reps(), 0);
        assert!(ev.iter().any(|e| matches!(e, CounterEvent::Partial { .. })));
    }

    #[test]
    fn quick_rep_flagged_too_fast() {
        let mut c = squat_counter();
        let (_, t) = feed(&mut c, 0, &[(0, 175.0), (600, 175.0)]);
        let (ev, _) = feed(
            &mut c,
            t,
            &[(0, 175.0), (500, 90.0), (500, 175.0), (200, 175.0)],
        );
        assert!(
            ev.iter()
                .any(|e| matches!(e, CounterEvent::Rep { too_fast: true, .. })),
            "{ev:?}"
        );
    }

    #[test]
    fn jitter_in_rest_zone_does_not_count() {
        let mut c = squat_counter();
        let (_, mut t) = feed(&mut c, 0, &[(0, 175.0), (600, 175.0)]);
        for i in 0..100 {
            let v = 165.0 + if i % 2 == 0 { 6.0 } else { -6.0 };
            assert!(!matches!(
                c.update(Some(v), t),
                Some(CounterEvent::Rep { .. })
            ));
            t += 33;
        }
        assert_eq!(c.reps(), 0);
    }

    #[test]
    fn lost_tracking_rearms() {
        let mut c = squat_counter();
        let (_, t) = feed(&mut c, 0, &[(0, 175.0), (600, 175.0)]);
        assert_eq!(c.phase(), RepPhase::Rest);
        c.update(None, t + 100);
        assert_eq!(c.phase(), RepPhase::Rest);
        c.update(None, t + 2000);
        assert_eq!(c.phase(), RepPhase::Waiting);
    }

    #[test]
    fn splits_rep_into_out_and_return() {
        let mut c = squat_counter();
        let (_, t) = feed(&mut c, 0, &[(0, 175.0), (600, 175.0)]);
        // Slow 1.5 s descent, 0.5 s pause, fast 0.6 s ascent.
        let (ev, _) = feed(
            &mut c,
            t,
            &[
                (0, 175.0),
                (1500, 85.0),
                (500, 85.0),
                (600, 175.0),
                (300, 175.0),
            ],
        );
        let Some(CounterEvent::Rep {
            out_ms,
            return_ms,
            range_pct,
            ..
        }) = ev
            .iter()
            .copied()
            .find(|e| matches!(e, CounterEvent::Rep { .. }))
        else {
            panic!("{ev:?}")
        };
        // Leaves the start zone ~0.4 s into the 1.5 s descent.
        assert!(out_ms > 800 && out_ms < 1300, "out {out_ms}");
        assert!(return_ms > 300 && return_ms < 600, "return {return_ms}");
        assert_eq!(range_pct, 100);
    }

    #[test]
    fn lockout_detection() {
        let Mode::Reps(r) = spec(ExerciseKind::PushUp).mode else {
            panic!()
        };
        let mut c = RepCounter::new(r);
        // Only reaching 152 degrees at the top: in the rest zone, but not locked out.
        let (ev, _) = feed(&mut c, 0, &[(0, 152.0), (600, 152.0), (800, 85.0)]);
        assert!(
            ev.contains(&CounterEvent::Started { lockout_ok: false }),
            "{ev:?}"
        );
    }
}
