//! A workout session: turns a stream of poses into rep counts, form
//! feedback and rate-limited coaching cues.

use super::i18n::{tr_s, trf};
use std::collections::{BTreeMap, BTreeSet};

use super::counter::{CounterEvent, RepCounter};
use super::exercises::{self, Eccentric, ExerciseSpec, HoldSpec, Mode, RepSpec, Signal};
use super::filter::OneEuroFilter;
use super::metrics::Metrics;
use super::pose::Pose;
use crate::api::types::*;

/// Two arm channels finishing within this window count as one rep.
const MERGE_WINDOW_MS: i64 = 700;
/// Minimum gap between two "level" (ongoing) cues of any kind.
const GLOBAL_CUE_GAP_MS: i64 = 1500;
/// No pose / no usable joints for this long triggers a setup cue.
const SETUP_DELAY_MS: i64 = 1000;
/// Wrong camera orientation for this long triggers a setup cue.
const VIEW_DELAY_MS: i64 = 1500;
/// Waiting in a tracked state for this long triggers "get into position".
const POSITION_DELAY_MS: i64 = 2500;
/// Holds: in posture this long before the clock starts.
const HOLD_READY_MS: i64 = 500;
/// Clean reps in a row that earn a "great form" cue.
const CLEAN_STREAK: u32 = 5;
const CLEAN_QUALITY: u8 = 85;

pub fn default_config() -> SessionConfig {
    SessionConfig {
        min_likelihood: 0.5,
        cue_cooldown_ms: 4000,
        count_shallow_reps: true,
    }
}

/// Tracks how long each form condition has held, so a single noisy frame
/// never triggers a cue.
#[derive(Debug, Default, Clone)]
struct IssueTracker {
    onset: BTreeMap<CueKind, i64>,
    active: BTreeSet<CueKind>,
}

impl IssueTracker {
    /// Returns true when the issue becomes active on this frame.
    fn observe(
        &mut self,
        kind: CueKind,
        condition: Option<bool>,
        ts: i64,
        persist_ms: i64,
    ) -> bool {
        if condition == Some(true) {
            let onset = *self.onset.entry(kind).or_insert(ts);
            ts - onset >= persist_ms && self.active.insert(kind)
        } else {
            self.onset.remove(&kind);
            self.active.remove(&kind);
            false
        }
    }

    fn clear(&mut self) {
        self.onset.clear();
        self.active.clear();
    }
}

#[derive(Debug, Default, Clone)]
struct HoldState {
    posture_since: Option<i64>,
    total_ms: i64,
    streak_ms: i64,
    best_ms: i64,
    was_ready: bool,
}

#[derive(Debug, Clone)]
pub struct Session {
    spec: ExerciseSpec,
    cfg: SessionConfig,
    filters: [OneEuroFilter; 2],
    counters: Vec<RepCounter>,
    reps: u32,
    partial_reps: u32,
    last_ts: Option<i64>,
    first_ready_ts: Option<i64>,

    tracker: IssueTracker,
    last_cue: BTreeMap<CueKind, i64>,
    last_any_cue: Option<i64>,
    rep_issues: BTreeSet<CueKind>,
    rep_in_progress: bool,
    /// Smoothed feet width (jumping jacks) and its maximum during the rep.
    rep_feet_ema: Option<f32>,
    rep_max_feet_ratio: Option<f32>,
    lean_baseline: Option<f32>,
    clean_streak: u32,
    last_rep_arm: Option<(usize, i64)>,
    last_partial_arm: Option<(usize, i64)>,
    /// Pull-ups: highest the chin got relative to the hands this rep.
    rep_max_chin: Option<f32>,
    /// Reps per side for two-channel exercises.
    limb_reps: [u32; 2],

    rep_events: Vec<RepEvent>,
    issue_counts: BTreeMap<CueKind, u32>,

    no_pose_since: Option<i64>,
    no_signal_since: Option<i64>,
    view_mismatch_since: Option<i64>,
    waiting_since: Option<i64>,
    hold: HoldState,
    hold_filter: OneEuroFilter,
}

fn signal_values(signal: Signal, m: &Metrics) -> [Option<f32>; 2] {
    match signal {
        Signal::KneeAvg => [m.knee.avg(), None],
        Signal::KneeMin => [m.knee.min(), None],
        Signal::ElbowAvg => [m.elbow.avg(), None],
        Signal::ElbowPerArm => [m.elbow.left(), m.elbow.right()],
        Signal::HipAvg => [m.hip.avg(), None],
        Signal::HipPerLeg => [m.hip.left(), m.hip.right()],
        Signal::ShoulderAvg => [m.shoulder.avg(), None],
        Signal::PlankDepth => {
            let legs_straight = m.knee.avg().is_some_and(|k| k > 140.0);
            let lean = m
                .torso_lean
                .map(|l| if legs_straight { l } else { l.min(45.0) });
            [lean, None]
        }
    }
}

/// Exercise-specific posture gate: when false the person is visible but not
/// doing the exercise (e.g. standing up during push-ups, or weights lowered
/// to the hips during a press), so nothing is counted.
fn posture_ok(kind: ExerciseKind, pose: &Pose, m: &Metrics, thr: f32) -> bool {
    use super::pose::{LEFT, RIGHT};
    match kind {
        // Push-ups happen with the body roughly horizontal.
        ExerciseKind::PushUp => m.torso_lean.is_some_and(|l| l > 45.0),
        // Sit-ups happen with the knees bent (rules out bending over while standing).
        ExerciseKind::SitUp => m.knee.avg().is_some_and(|k| k < 130.0),
        // Lying on the back with bent knees.
        ExerciseKind::GluteBridge => {
            m.knee.avg().is_some_and(|k| k < 130.0) && m.torso_lean.is_some_and(|l| l > 45.0)
        }
        // Plank position.
        ExerciseKind::MountainClimber => m.torso_lean.is_some_and(|l| l > 45.0),
        // Upright torso (not a push-up).
        ExerciseKind::TricepDip => m.torso_lean.is_some_and(|l| l < 40.0),
        // Standing up.
        ExerciseKind::HighKnees => m.torso_lean.is_some_and(|l| l < 35.0),
        // Hanging from a bar: hands above the shoulders.
        ExerciseKind::PullUp => m.wrists_above_shoulders == Some(true),
        ExerciseKind::ShoulderPress => {
            // Wrists must be above the elbows (forearms pointing up).
            let mut seen = false;
            for s in [&LEFT, &RIGHT] {
                if pose.all_visible(&[s.elbow, s.wrist], thr) {
                    seen = true;
                    if pose.p(s.wrist).y > pose.p(s.elbow).y {
                        return false;
                    }
                }
            }
            seen
        }
        _ => true,
    }
}

fn quality(issues: &BTreeSet<CueKind>) -> u8 {
    let mut q: i32 = 100;
    for i in issues {
        q -= match i {
            CueKind::NotDeepEnough => 25,
            CueKind::TooFast | CueKind::NotFullyExtended | CueKind::LoweringTooFast => 10,
            _ => 15,
        };
    }
    q.clamp(0, 100) as u8
}

fn is_setup_cue(kind: CueKind) -> bool {
    matches!(
        kind,
        CueKind::StepIntoFrame
            | CueKind::FullBodyNotVisible
            | CueKind::TurnSideways
            | CueKind::FaceCamera
            | CueKind::GetIntoPosition
            | CueKind::Ready
            | CueKind::GreatForm
    )
}

impl Session {
    pub fn new(kind: ExerciseKind, cfg: SessionConfig) -> Self {
        let spec = exercises::spec(kind);
        let channels = match spec.mode {
            Mode::Reps(r) => r.signal.channels(),
            Mode::Hold(_) => 0,
        };
        let counters = match spec.mode {
            Mode::Reps(r) => (0..channels).map(|_| RepCounter::new(r)).collect(),
            Mode::Hold(_) => vec![],
        };
        Session {
            spec,
            cfg,
            filters: [OneEuroFilter::for_angles(), OneEuroFilter::for_angles()],
            counters,
            reps: 0,
            partial_reps: 0,
            last_ts: None,
            first_ready_ts: None,
            tracker: IssueTracker::default(),
            last_cue: BTreeMap::new(),
            last_any_cue: None,
            rep_issues: BTreeSet::new(),
            rep_in_progress: false,
            rep_feet_ema: None,
            rep_max_feet_ratio: None,
            lean_baseline: None,
            clean_streak: 0,
            last_rep_arm: None,
            last_partial_arm: None,
            rep_max_chin: None,
            limb_reps: [0, 0],
            rep_events: vec![],
            issue_counts: BTreeMap::new(),
            no_pose_since: None,
            no_signal_since: None,
            view_mismatch_since: None,
            waiting_since: None,
            hold: HoldState::default(),
            hold_filter: OneEuroFilter::for_angles(),
        }
    }

    pub fn kind(&self) -> ExerciseKind {
        self.spec.kind
    }

    pub fn reset(&mut self) {
        *self = Session::new(self.spec.kind, self.cfg.clone());
    }

    /// Processes one frame. `pose` is `None` when no person was detected.
    pub fn process(&mut self, pose: Option<&Pose>, ts: i64) -> FrameFeedback {
        // Guard against non-monotonic timestamps from the camera pipeline.
        let ts = match self.last_ts {
            Some(last) if ts <= last => last + 1,
            _ => ts,
        };
        let dt = self.last_ts.map_or(0, |l| (ts - l).clamp(0, 250));
        self.last_ts = Some(ts);

        let thr = self.cfg.min_likelihood;
        let metrics = pose.map(|p| Metrics::compute(p, thr));
        match self.no_pose_since {
            None if pose.is_none() => self.no_pose_since = Some(ts),
            Some(_) if pose.is_some() => self.no_pose_since = None,
            _ => {}
        }

        let mut fb = match self.spec.mode {
            Mode::Reps(r) => self.process_reps(r, pose, metrics.as_ref(), ts),
            Mode::Hold(h) => self.process_hold(h, metrics.as_ref(), ts, dt),
        };
        fb.view = metrics.as_ref().map_or(CameraView::Unknown, |m| m.view);

        // Setup cues (only when nothing more important was said this frame).
        if fb.cues.is_empty() {
            if let Some(cue) = self.setup_cue(&fb, metrics.as_ref(), ts) {
                fb.cues.push(cue);
            }
        }
        fb
    }

    fn feedback(
        &self,
        phase: RepPhase,
        progress: f32,
        tracking: TrackingState,
        signal: Option<f32>,
    ) -> FrameFeedback {
        FrameFeedback {
            reps: self.reps,
            phase,
            progress,
            tracking,
            view: CameraView::Unknown,
            signal_angle: signal,
            rep_event: None,
            cues: vec![],
            active_issues: self.tracker.active.iter().copied().collect(),
            hold_ms: self.hold.total_ms as u32,
        }
    }

    fn process_reps(
        &mut self,
        spec: RepSpec,
        pose: Option<&Pose>,
        metrics: Option<&Metrics>,
        ts: i64,
    ) -> FrameFeedback {
        let kind = self.spec.kind;
        let thr = self.cfg.min_likelihood;
        let raw = metrics.map_or([None, None], |m| signal_values(spec.signal, m));
        let gate = match (pose, metrics) {
            (Some(p), Some(m)) => posture_ok(kind, p, m, thr),
            _ => false,
        };

        let mut events = Vec::new();
        for (i, counter) in self.counters.iter_mut().enumerate() {
            let v = raw[i]
                .filter(|_| gate)
                .map(|v| self.filters[i].filter(v, ts));
            if let Some(e) = counter.update(v, ts) {
                events.push((i, e));
            }
        }

        let visible = raw.iter().take(self.counters.len()).any(Option::is_some);
        let tracking = match (pose, visible) {
            (None, _) => TrackingState::NoPerson,
            (Some(_), false) => TrackingState::PartialBody,
            (Some(_), true) => TrackingState::Tracking,
        };
        if tracking == TrackingState::PartialBody {
            self.no_signal_since.get_or_insert(ts);
        } else {
            self.no_signal_since = None;
        }

        // The most advanced channel drives the displayed phase.
        let primary = self
            .counters
            .iter()
            .filter(|c| c.phase() != RepPhase::Waiting)
            .max_by(|a, b| a.progress().total_cmp(&b.progress()))
            .or_else(|| self.counters.first());
        let (phase, progress, signal) = primary.map_or((RepPhase::Waiting, 0.0, None), |c| {
            (c.phase(), c.progress(), c.last_value())
        });

        if phase == RepPhase::Waiting && tracking == TrackingState::Tracking {
            self.waiting_since.get_or_insert(ts);
        } else {
            self.waiting_since = None;
        }

        // Per-rep context.
        if let Some(m) = metrics {
            if matches!(phase, RepPhase::Rest | RepPhase::Waiting) {
                if let Some(lean) = m.torso_lean {
                    let b = self.lean_baseline.get_or_insert(lean);
                    *b += 0.2 * (lean - *b);
                }
            }
            if self.rep_in_progress {
                if let Some(c) = m.chin_above_hands {
                    self.rep_max_chin = Some(self.rep_max_chin.map_or(c, |x| x.max(c)));
                }
                if let Some(r) = m.feet_width_ratio {
                    let ema = self.rep_feet_ema.map_or(r, |e| e + 0.35 * (r - e));
                    self.rep_feet_ema = Some(ema);
                    self.rep_max_feet_ratio =
                        Some(self.rep_max_feet_ratio.map_or(ema, |x| x.max(ema)));
                }
            }
        }

        let mut fb = self.feedback(phase, progress, tracking, signal);
        let mut event_cues: Vec<CueKind> = Vec::new();

        for (arm, event) in events {
            match event {
                CounterEvent::Ready => {
                    self.first_ready_ts.get_or_insert(ts);
                    event_cues.push(CueKind::Ready);
                }
                CounterEvent::Started { lockout_ok } => {
                    if !self.rep_in_progress {
                        self.rep_in_progress = true;
                        self.rep_issues.clear();
                        self.rep_feet_ema = None;
                        self.rep_max_feet_ratio = None;
                        self.rep_max_chin = None;
                        self.tracker.clear();
                    }
                    if !lockout_ok && self.reps > 0 {
                        self.rep_issues.insert(CueKind::NotFullyExtended);
                        event_cues.push(CueKind::NotFullyExtended);
                    }
                }
                CounterEvent::Partial { .. } => {
                    let duplicate = spec.merge_channels
                        && matches!(self.last_partial_arm, Some((a, t)) if a != arm && ts - t <= MERGE_WINDOW_MS);
                    self.last_partial_arm = Some((arm, ts));
                    if !duplicate {
                        self.partial_reps += 1;
                        let mut issues = std::mem::take(&mut self.rep_issues);
                        issues.insert(CueKind::NotDeepEnough);
                        self.count_issues(&issues);
                        event_cues.push(CueKind::NotDeepEnough);
                        self.clean_streak = 0;
                    }
                }
                CounterEvent::Rep {
                    duration_ms,
                    full_range,
                    too_fast,
                    out_ms,
                    return_ms,
                    range_pct,
                    ..
                } => {
                    let merged = spec.merge_channels
                        && matches!(self.last_rep_arm, Some((a, t)) if a != arm && ts - t <= MERGE_WINDOW_MS);
                    if merged {
                        // Second arm of a two-arm rep: same rep, both sides.
                        self.last_rep_arm = None;
                        self.limb_reps[arm] += 1;
                        if let Some(last) = self.rep_events.last_mut() {
                            last.limb = Limb::Both;
                        }
                        continue;
                    }
                    self.last_rep_arm = Some((arm, ts));
                    let limb = match (self.counters.len(), arm) {
                        (1, _) => Limb::Both,
                        (_, 0) => Limb::Left,
                        _ => Limb::Right,
                    };
                    let mut issues = std::mem::take(&mut self.rep_issues);
                    // Issues still active at the end of the rep belong to it too.
                    issues.extend(self.tracker.active.iter().copied());
                    if kind == ExerciseKind::JumpingJack {
                        if let Some(r) = self.rep_max_feet_ratio {
                            // Feet should land clearly wider than the shoulders.
                            if r < 1.35 {
                                issues.insert(CueKind::FeetTooNarrow);
                                event_cues.push(CueKind::FeetTooNarrow);
                            }
                        }
                    }
                    if !full_range {
                        issues.insert(CueKind::NotDeepEnough);
                        event_cues.push(CueKind::NotDeepEnough);
                    }
                    if too_fast {
                        issues.insert(CueKind::TooFast);
                        event_cues.push(CueKind::TooFast);
                    }
                    let lowering_ms = match spec.eccentric {
                        Eccentric::Out => Some(out_ms),
                        Eccentric::Return => Some(return_ms),
                        Eccentric::None => None,
                    };
                    if spec.min_eccentric_ms > 0
                        && lowering_ms.is_some_and(|ms| ms < spec.min_eccentric_ms)
                    {
                        issues.insert(CueKind::LoweringTooFast);
                        event_cues.push(CueKind::LoweringTooFast);
                    }
                    if kind == ExerciseKind::PullUp && self.rep_max_chin.is_some_and(|c| c < 0.0) {
                        issues.insert(CueKind::ChinBelowBar);
                        event_cues.push(CueKind::ChinBelowBar);
                    }
                    self.count_issues(&issues);
                    if !full_range && !self.cfg.count_shallow_reps {
                        self.partial_reps += 1;
                        self.clean_streak = 0;
                        continue;
                    }
                    self.reps += 1;
                    if limb != Limb::Both || self.counters.len() == 2 {
                        self.limb_reps[arm] += 1;
                    }
                    let q = quality(&issues);
                    if q >= CLEAN_QUALITY {
                        self.clean_streak += 1;
                        if self.clean_streak.is_multiple_of(CLEAN_STREAK) {
                            event_cues.push(CueKind::GreatForm);
                        }
                    } else {
                        self.clean_streak = 0;
                    }
                    let ev = RepEvent {
                        rep_number: self.reps,
                        duration_ms,
                        quality: q,
                        full_range,
                        issues: issues.into_iter().collect(),
                        out_ms,
                        return_ms,
                        range_pct,
                        limb,
                    };
                    self.rep_events.push(ev.clone());
                    fb.rep_event = Some(ev);
                }
            }
        }
        self.rep_in_progress = self.counters.iter().any(RepCounter::is_active_rep);
        fb.reps = self.reps;

        // Ongoing form checks.
        match metrics {
            Some(m) => {
                for (cue, condition, persist) in self.form_conditions(m, phase) {
                    self.tracker.observe(cue, condition, ts, persist);
                }
            }
            None => self.tracker.clear(),
        }
        if self.rep_in_progress {
            self.rep_issues.extend(self.tracker.active.iter().copied());
        }
        fb.active_issues = self.tracker.active.iter().copied().collect();

        fb.cues = self.select_cues(&event_cues, ts);
        fb
    }

    fn count_issues(&mut self, issues: &BTreeSet<CueKind>) {
        for i in issues {
            *self.issue_counts.entry(*i).or_insert(0) += 1;
        }
    }

    /// `(cue, condition, persist_ms)` for every ongoing form check.
    fn form_conditions(&self, m: &Metrics, phase: RepPhase) -> Vec<(CueKind, Option<bool>, i64)> {
        use CueKind::*;
        let active = matches!(
            phase,
            RepPhase::Moving | RepPhase::Peak | RepPhase::Returning
        );
        let deep = matches!(phase, RepPhase::Peak | RepPhase::Returning);
        let only = |cond: bool, v: Option<bool>| if cond { v } else { Some(false) };
        let swing = |limit: f32| match (m.torso_lean, self.lean_baseline) {
            (Some(l), Some(b)) => Some((l - b).abs() > limit),
            _ => None,
        };
        let body_line = |sag: bool| match (m.body_line.avg(), m.hip_offset) {
            (Some(angle), Some(off)) => {
                Some(angle < 160.0 && if sag { off > 0.0 } else { off < 0.0 })
            }
            _ => None,
        };
        match self.spec.kind {
            ExerciseKind::Squat => vec![
                (
                    ChestDropping,
                    only(
                        active && m.view != CameraView::Front,
                        m.torso_lean.map(|l| l > 55.0),
                    ),
                    300,
                ),
                (
                    KneesCaving,
                    only(
                        deep && m.view == CameraView::Front,
                        m.knee_width_ratio.map(|r| r < 0.75),
                    ),
                    250,
                ),
            ],
            ExerciseKind::PushUp => {
                let on = phase != RepPhase::Waiting;
                vec![
                    (HipsSagging, only(on, body_line(true)), 400),
                    (HipsPiking, only(on, body_line(false)), 400),
                ]
            }
            ExerciseKind::Plank => vec![
                (HipsSagging, body_line(true), 400),
                (HipsPiking, body_line(false), 400),
            ],
            ExerciseKind::BicepCurl => vec![
                (
                    ElbowsDrifting,
                    only(active, m.shoulder.max().map(|a| a > 35.0)),
                    300,
                ),
                (BodySwinging, only(active, swing(12.0)), 150),
            ],
            ExerciseKind::ShoulderPress => {
                let uneven = match (m.elbow.diff(), m.wrist_height_diff) {
                    (None, None) => None,
                    (e, w) => Some(e.is_some_and(|e| e > 30.0) || w.is_some_and(|w| w > 0.25)),
                };
                vec![(UnevenArms, only(active, uneven), 300)]
            }
            ExerciseKind::Lunge => vec![(
                TorsoLeaning,
                only(active, m.torso_lean.map(|l| l > 30.0)),
                300,
            )],
            ExerciseKind::LateralRaise => vec![
                (
                    RaisedTooHigh,
                    only(active, m.shoulder.max().map(|a| a > 110.0)),
                    150,
                ),
                (
                    UnevenArms,
                    only(active, m.shoulder.diff().map(|d| d > 20.0)),
                    300,
                ),
                (BodySwinging, only(active, swing(10.0)), 150),
            ],
            ExerciseKind::PullUp => vec![(BodySwinging, only(active, swing(15.0)), 200)],
            ExerciseKind::TricepDip => vec![(
                TorsoLeaning,
                only(active, m.torso_lean.map(|l| l > 35.0)),
                300,
            )],
            ExerciseKind::WallSit => vec![
                (NotDeepEnough, m.knee.avg().map(|k| k > 112.0), 400),
                (TorsoLeaning, m.torso_lean.map(|l| l > 25.0), 400),
            ],
            ExerciseKind::JumpingJack
            | ExerciseKind::SitUp
            | ExerciseKind::GluteBridge
            | ExerciseKind::HighKnees
            | ExerciseKind::Burpee
            | ExerciseKind::MountainClimber => vec![],
        }
    }

    fn cooldown_ok(&self, kind: CueKind, ts: i64, cooldown: i64) -> bool {
        self.last_cue.get(&kind).is_none_or(|&t| ts - t >= cooldown)
    }

    fn emit(&mut self, kind: CueKind, ts: i64) -> CoachCue {
        self.last_cue.insert(kind, ts);
        self.last_any_cue = Some(ts);
        CoachCue {
            kind,
            message: exercises::cue_message(self.spec.kind, kind),
            severity: exercises::severity(kind),
        }
    }

    /// Event cues (rep feedback) bypass the global gap; ongoing issues are
    /// rate limited so the coach never talks over itself.
    fn select_cues(&mut self, event_cues: &[CueKind], ts: i64) -> Vec<CoachCue> {
        let base = self.cfg.cue_cooldown_ms as i64;
        let mut out = Vec::new();
        let mut seen = BTreeSet::new();
        let mut ordered: Vec<CueKind> = event_cues
            .iter()
            .copied()
            .filter(|k| seen.insert(*k))
            .collect();
        ordered.sort_by_key(|k| match exercises::severity(*k) {
            CueSeverity::Warning => 0,
            CueSeverity::Info => 1,
            CueSeverity::Positive => 2,
        });
        for kind in ordered {
            if out.len() >= 2 {
                break;
            }
            if self.cooldown_ok(kind, ts, base / 2) {
                out.push(self.emit(kind, ts));
            }
        }
        if out.is_empty()
            && self
                .last_any_cue
                .is_none_or(|t| ts - t >= GLOBAL_CUE_GAP_MS)
        {
            let candidates: Vec<CueKind> = self.tracker.active.iter().copied().collect();
            if let Some(kind) = candidates
                .into_iter()
                .find(|k| self.cooldown_ok(*k, ts, base))
            {
                out.push(self.emit(kind, ts));
            }
        }
        out
    }

    fn setup_cue(
        &mut self,
        fb: &FrameFeedback,
        metrics: Option<&Metrics>,
        ts: i64,
    ) -> Option<CoachCue> {
        if self
            .last_any_cue
            .is_some_and(|t| ts - t < GLOBAL_CUE_GAP_MS)
        {
            return None;
        }
        let since = |s: Option<i64>, d: i64| s.is_some_and(|t| ts - t >= d);
        let not_moving = matches!(
            fb.phase,
            RepPhase::Waiting | RepPhase::Rest | RepPhase::HoldPaused
        );

        let wrong_view = match (self.spec.view_strict, metrics.map(|m| m.view)) {
            (true, Some(CameraView::Front)) if self.spec.view == CameraView::Side => {
                Some(CueKind::TurnSideways)
            }
            (true, Some(CameraView::Side)) if self.spec.view == CameraView::Front => {
                Some(CueKind::FaceCamera)
            }
            _ => None,
        };
        match wrong_view {
            Some(_) if not_moving => {
                self.view_mismatch_since.get_or_insert(ts);
            }
            _ => self.view_mismatch_since = None,
        }

        let candidate = if since(self.no_pose_since, SETUP_DELAY_MS) {
            Some(CueKind::StepIntoFrame)
        } else if since(self.no_signal_since, SETUP_DELAY_MS) {
            Some(CueKind::FullBodyNotVisible)
        } else if since(self.view_mismatch_since, VIEW_DELAY_MS) {
            wrong_view
        } else if since(self.waiting_since, POSITION_DELAY_MS) {
            Some(CueKind::GetIntoPosition)
        } else {
            None
        }?;
        let cooldown = (self.cfg.cue_cooldown_ms as i64 * 2).max(6000);
        self.cooldown_ok(candidate, ts, cooldown)
            .then(|| self.emit(candidate, ts))
    }

    fn process_hold(
        &mut self,
        spec: HoldSpec,
        metrics: Option<&Metrics>,
        ts: i64,
        dt: i64,
    ) -> FrameFeedback {
        // The measurement that defines the hold, whether the person is in the
        // hold position at all, and whether the clock may run.
        let (signal, in_posture, form_ok) = match (spec, metrics) {
            (_, None) => (None, false, false),
            (
                HoldSpec::Plank {
                    min_body_line,
                    min_torso_lean,
                },
                Some(m),
            ) => {
                let line = m.body_line.avg();
                let horizontal = m.torso_lean.is_some_and(|l| l > min_torso_lean);
                (
                    line,
                    horizontal && line.is_some(),
                    line.is_some_and(|a| a >= min_body_line),
                )
            }
            (
                HoldSpec::WallSit {
                    posture_knee,
                    max_knee,
                    max_torso_lean,
                },
                Some(m),
            ) => {
                let knee = m.knee.avg();
                let upright = m.torso_lean.is_some_and(|l| l < 45.0);
                (
                    knee,
                    upright && knee.is_some_and(|k| k < posture_knee),
                    knee.is_some_and(|k| k <= max_knee)
                        && m.torso_lean.is_some_and(|l| l <= max_torso_lean),
                )
            }
        };
        let tracking = match (metrics, signal) {
            (None, _) => TrackingState::NoPerson,
            (Some(_), None) => TrackingState::PartialBody,
            (Some(_), Some(_)) => TrackingState::Tracking,
        };
        if tracking == TrackingState::PartialBody {
            self.no_signal_since.get_or_insert(ts);
        } else {
            self.no_signal_since = None;
        }

        if in_posture {
            self.hold.posture_since.get_or_insert(ts);
        } else {
            self.hold.posture_since = None;
        }
        let ready = self
            .hold
            .posture_since
            .is_some_and(|t| ts - t >= HOLD_READY_MS);

        match (metrics, ready) {
            (Some(m), true) => {
                for (cue, condition, persist) in self.form_conditions(m, RepPhase::Holding) {
                    if self.tracker.observe(cue, condition, ts, persist) {
                        *self.issue_counts.entry(cue).or_insert(0) += 1;
                    }
                }
            }
            _ => self.tracker.clear(),
        }

        let mut event_cues = vec![];
        if ready && !self.hold.was_ready {
            self.first_ready_ts.get_or_insert(ts);
            event_cues.push(CueKind::Ready);
        }
        self.hold.was_ready = ready;

        let good = ready && form_ok && self.tracker.active.is_empty();
        if good {
            self.hold.total_ms += dt;
            self.hold.streak_ms += dt;
            self.hold.best_ms = self.hold.best_ms.max(self.hold.streak_ms);
        } else {
            self.hold.streak_ms = 0;
        }

        let phase = match (ready, good) {
            (false, _) => RepPhase::Waiting,
            (true, true) => RepPhase::Holding,
            (true, false) => RepPhase::HoldPaused,
        };
        if phase == RepPhase::Waiting && tracking == TrackingState::Tracking {
            self.waiting_since.get_or_insert(ts);
        } else {
            self.waiting_since = None;
        }

        let smoothed = signal.map(|a| self.hold_filter.filter(a, ts));
        // Progress shows how close the position is to ideal.
        let progress = smoothed.map_or(0.0, |a| {
            let p = match spec {
                HoldSpec::Plank { .. } => (a - 140.0) / (175.0 - 140.0),
                HoldSpec::WallSit { .. } => (170.0 - a) / (170.0 - 95.0),
            };
            p.clamp(0.0, 1.0)
        });
        let mut fb = self.feedback(phase, progress, tracking, smoothed);
        fb.cues = self.select_cues(&event_cues, ts);
        fb
    }

    pub fn summary(&self) -> SessionSummary {
        let kind = self.spec.kind;
        let durations: Vec<u32> = self.rep_events.iter().map(|e| e.duration_ms).collect();
        let n = durations.len() as u32;
        let average_rep_ms = durations.iter().sum::<u32>().checked_div(n).unwrap_or(0);
        let average_quality = if n > 0 {
            self.rep_events
                .iter()
                .map(|e| e.quality as f32)
                .sum::<f32>()
                / n as f32
        } else {
            0.0
        };

        let mut issues: Vec<IssueCount> = self
            .issue_counts
            .iter()
            .filter(|(k, _)| !is_setup_cue(**k))
            .map(|(k, c)| IssueCount {
                kind: *k,
                count: *c,
                message: exercises::cue_message(kind, *k),
            })
            .collect();
        issues.sort_by(|a, b| b.count.cmp(&a.count).then(a.kind.cmp(&b.kind)));

        let mut tips: Vec<String> = issues
            .iter()
            .filter_map(|i| exercises::tip(kind, i.kind))
            .take(3)
            .collect();
        let info = exercises::info(kind);
        let did_work = n > 0 || self.hold.total_ms > 0;
        if !did_work {
            tips.push(trf(
                "Nothing was counted this time. Camera tip: {0}",
                std::slice::from_ref(&info.camera_tip),
            ));
        } else if tips.is_empty() {
            tips.push(if info.is_timed {
                tr_s("Rock-solid form! Next time try holding 10 seconds longer.")
            } else {
                tr_s("Excellent form throughout. Next time try a slower tempo or a couple more reps.")
            });
        }

        SessionSummary {
            exercise: kind,
            reps: self.reps,
            full_range_reps: self.rep_events.iter().filter(|e| e.full_range).count() as u32,
            partial_reps: self.partial_reps,
            average_quality,
            average_rep_ms,
            fastest_rep_ms: durations.iter().copied().min().unwrap_or(0),
            slowest_rep_ms: durations.iter().copied().max().unwrap_or(0),
            hold_ms: self.hold.total_ms as u32,
            best_hold_ms: self.hold.best_ms as u32,
            active_ms: match (self.first_ready_ts, self.last_ts) {
                (Some(a), Some(b)) => (b - a).max(0) as u32,
                _ => 0,
            },
            issues,
            rep_qualities: self.rep_events.iter().map(|e| e.quality).collect(),
            tips,
            left_reps: if self.counters.len() == 2 {
                self.limb_reps[0]
            } else {
                0
            },
            right_reps: if self.counters.len() == 2 {
                self.limb_reps[1]
            } else {
                0
            },
            average_out_ms: self
                .rep_events
                .iter()
                .map(|e| e.out_ms)
                .sum::<u32>()
                .checked_div(n)
                .unwrap_or(0),
            average_return_ms: self
                .rep_events
                .iter()
                .map(|e| e.return_ms)
                .sum::<u32>()
                .checked_div(n)
                .unwrap_or(0),
            average_range_pct: if n > 0 {
                self.rep_events
                    .iter()
                    .map(|e| e.range_pct as f32)
                    .sum::<f32>()
                    / n as f32
            } else {
                0.0
            },
        }
    }
}
