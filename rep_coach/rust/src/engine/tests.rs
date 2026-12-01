//! End-to-end tests: synthetic videos of each exercise run through a session.

use super::exercises::{spec, Mode, ALL};
use super::pose::{lm, Pose};
use super::session::{default_config, Session};
use super::synth::{synth_pose, Flaw, FlawPlan, SynthOptions};
use crate::api::types::*;

const FPS_MS: i64 = 33;

struct Run {
    session: Session,
    cues: Vec<CueKind>,
    rep_events: Vec<RepEvent>,
    last: Option<FrameFeedback>,
}

fn run_with(
    kind: ExerciseKind,
    opts: SynthOptions,
    duration_ms: i64,
    mut tweak: impl FnMut(&mut Pose),
) -> Run {
    let mut session = Session::new(kind, default_config());
    let mut cues = vec![];
    let mut rep_events = vec![];
    let mut last = None;
    let mut t = 0;
    while t <= duration_ms {
        let (mut pose, _, _) = synth_pose(kind, t, &opts);
        tweak(&mut pose);
        let fb = session.process(Some(&pose), t);
        cues.extend(fb.cues.iter().map(|c| c.kind));
        if let Some(e) = &fb.rep_event {
            rep_events.push(e.clone());
        }
        last = Some(fb);
        t += FPS_MS;
    }
    Run {
        session,
        cues,
        rep_events,
        last,
    }
}

fn run(kind: ExerciseKind, opts: SynthOptions, reps: i64) -> Run {
    // A short tail lets the last rep finish without starting another one.
    let tail = (opts.period_ms / 5).min(600);
    let duration = opts.lead_in_ms + opts.period_ms * reps + tail;
    run_with(kind, opts, duration, |_| {})
}

fn is_hold(kind: ExerciseKind) -> bool {
    matches!(spec(kind).mode, Mode::Hold(_))
}

fn rep_exercises() -> impl Iterator<Item = ExerciseKind> {
    ALL.into_iter().filter(|k| !is_hold(*k))
}

fn noisy(kind: ExerciseKind) -> SynthOptions {
    SynthOptions {
        noise_px: 3.0,
        ..SynthOptions::clean(kind)
    }
}

fn always(kind: ExerciseKind, flaw: Flaw) -> SynthOptions {
    SynthOptions {
        flaws: FlawPlan::Always(flaw),
        ..noisy(kind)
    }
}

#[test]
fn counts_clean_reps_for_every_exercise() {
    for kind in rep_exercises() {
        let r = run(kind, noisy(kind), 5);
        let s = r.session.summary();
        assert_eq!(s.reps, 5, "{kind:?}: {s:?}");
        assert_eq!(s.full_range_reps, 5, "{kind:?}");
        assert_eq!(s.partial_reps, 0, "{kind:?}");
        assert!(s.average_quality >= 85.0, "{kind:?}: {s:?}");
        assert!(r.cues.contains(&CueKind::Ready), "{kind:?}: {:?}", r.cues);
        let warnings: Vec<_> = r
            .cues
            .iter()
            .filter(|c| crate::engine::exercises::severity(**c) == CueSeverity::Warning)
            .collect();
        assert!(
            warnings.is_empty(),
            "{kind:?} unexpected warnings {warnings:?}"
        );
        // Rep numbers are sequential.
        let numbers: Vec<u32> = r.rep_events.iter().map(|e| e.rep_number).collect();
        assert_eq!(numbers, vec![1, 2, 3, 4, 5], "{kind:?}");
    }
}

#[test]
fn great_form_after_clean_streak() {
    let r = run(ExerciseKind::Squat, noisy(ExerciseKind::Squat), 5);
    assert!(r.cues.contains(&CueKind::GreatForm), "{:?}", r.cues);
}

#[test]
fn shallow_reps_are_not_counted_and_get_coached() {
    for kind in rep_exercises() {
        let r = run(kind, always(kind, Flaw::Shallow), 4);
        let s = r.session.summary();
        assert_eq!(s.reps, 0, "{kind:?}: {s:?}");
        assert_eq!(s.partial_reps, 4, "{kind:?}: {s:?}");
        assert!(
            r.cues.contains(&CueKind::NotDeepEnough),
            "{kind:?}: {:?}",
            r.cues
        );
        assert_eq!(
            s.issues.first().map(|i| i.kind),
            Some(CueKind::NotDeepEnough),
            "{kind:?}"
        );
        assert!(!s.tips.is_empty());
    }
}

fn assert_flaw(kind: ExerciseKind, flaw: Flaw, expected: CueKind) {
    let r = run(kind, always(kind, flaw), 4);
    let s = r.session.summary();
    assert!(
        r.cues.contains(&expected),
        "{kind:?} {flaw:?}: cues {:?}",
        r.cues
    );
    assert!(
        s.issues.iter().any(|i| i.kind == expected && i.count >= 3),
        "{kind:?} {flaw:?}: {:?}",
        s.issues
    );
    assert!(
        s.average_quality < 90.0,
        "{kind:?} {flaw:?}: {}",
        s.average_quality
    );
}

#[test]
fn detects_form_faults() {
    use CueKind::*;
    use ExerciseKind::*;
    assert_flaw(Squat, Flaw::Primary, ChestDropping);
    assert_flaw(PushUp, Flaw::Primary, HipsSagging);
    assert_flaw(PushUp, Flaw::Secondary, HipsPiking);
    assert_flaw(BicepCurl, Flaw::Primary, ElbowsDrifting);
    assert_flaw(BicepCurl, Flaw::Secondary, BodySwinging);
    assert_flaw(ShoulderPress, Flaw::Primary, UnevenArms);
    assert_flaw(Lunge, Flaw::Primary, TorsoLeaning);
    assert_flaw(JumpingJack, Flaw::Primary, FeetTooNarrow);
    assert_flaw(LateralRaise, Flaw::Primary, RaisedTooHigh);
    assert_flaw(LateralRaise, Flaw::Secondary, UnevenArms);
    assert_flaw(PullUp, Flaw::Primary, ChinBelowBar);
    assert_flaw(TricepDip, Flaw::Primary, TorsoLeaning);
}

#[test]
fn form_faults_still_count_reps() {
    let r = run(
        ExerciseKind::PushUp,
        always(ExerciseKind::PushUp, Flaw::Primary),
        4,
    );
    assert_eq!(r.session.summary().reps, 4);
    assert!(r
        .rep_events
        .iter()
        .all(|e| e.issues.contains(&CueKind::HipsSagging)));
}

#[test]
fn rushed_reps_get_slow_down_cue() {
    let kind = ExerciseKind::Squat;
    let opts = SynthOptions {
        period_ms: 1250,
        ..noisy(kind)
    };
    let r = run(kind, opts, 4);
    assert_eq!(r.session.summary().reps, 4);
    assert!(r.cues.contains(&CueKind::TooFast), "{:?}", r.cues);
    assert!(r
        .rep_events
        .iter()
        .all(|e| e.issues.contains(&CueKind::TooFast)));
}

#[test]
fn curls_together_count_once_alternating_count_each() {
    let kind = ExerciseKind::BicepCurl;
    let together = run(kind, noisy(kind), 4);
    assert_eq!(together.session.summary().reps, 4);
    let alt = run(
        kind,
        SynthOptions {
            alternate_arms: true,
            ..noisy(kind)
        },
        6,
    );
    assert_eq!(alt.session.summary().reps, 6);
}

#[test]
fn plank_hold_time_and_coaching() {
    let kind = ExerciseKind::Plank;
    // Clean 10 s plank.
    let clean = run_with(kind, SynthOptions::clean(kind), 10_000, |_| {});
    let s = clean.session.summary();
    assert!(s.hold_ms > 9_000 && s.hold_ms <= 10_000, "{s:?}");
    assert_eq!(s.best_hold_ms, s.hold_ms);
    assert_eq!(clean.last.unwrap().phase, RepPhase::Holding);
    assert!(clean.cues.contains(&CueKind::Ready));

    // Demo plank sags then pikes: the clock pauses and the coach speaks up.
    let flawed = run_with(kind, SynthOptions::demo(kind), 24_000, |_| {});
    let s = flawed.session.summary();
    assert!(
        flawed.cues.contains(&CueKind::HipsSagging),
        "{:?}",
        flawed.cues
    );
    assert!(
        flawed.cues.contains(&CueKind::HipsPiking),
        "{:?}",
        flawed.cues
    );
    assert!(s.hold_ms < 20_000 && s.hold_ms > 12_000, "{s:?}");
    assert!(s.best_hold_ms < s.hold_ms);
}

#[test]
fn no_person_asks_to_step_into_frame() {
    let mut s = Session::new(ExerciseKind::Squat, default_config());
    let mut cues = vec![];
    for i in 0..60 {
        let fb = s.process(None, i * FPS_MS);
        assert_eq!(fb.tracking, TrackingState::NoPerson);
        cues.extend(fb.cues.into_iter().map(|c| c.kind));
    }
    assert_eq!(cues, vec![CueKind::StepIntoFrame]);
}

#[test]
fn hidden_legs_ask_to_move_back() {
    let kind = ExerciseKind::Squat;
    let r = run_with(kind, SynthOptions::clean(kind), 3000, |p| {
        for i in [
            lm::LEFT_KNEE,
            lm::RIGHT_KNEE,
            lm::LEFT_ANKLE,
            lm::RIGHT_ANKLE,
        ] {
            p.landmarks[i].likelihood = 0.1;
        }
    });
    assert_eq!(r.last.unwrap().tracking, TrackingState::PartialBody);
    assert!(
        r.cues.contains(&CueKind::FullBodyNotVisible),
        "{:?}",
        r.cues
    );
    assert_eq!(r.session.summary().reps, 0);
}

#[test]
fn wrong_camera_orientation_is_flagged() {
    // A front-facing person in a side-view exercise.
    let front = SynthOptions::clean(ExerciseKind::LateralRaise);
    let mut s = Session::new(ExerciseKind::BicepCurl, default_config());
    let mut cues = vec![];
    for i in 0..120 {
        let (pose, _, _) = synth_pose(ExerciseKind::LateralRaise, 0, &front);
        cues.extend(
            s.process(Some(&pose), i * FPS_MS)
                .cues
                .into_iter()
                .map(|c| c.kind),
        );
    }
    assert!(cues.contains(&CueKind::TurnSideways), "{cues:?}");

    // A side-on person in a front-view exercise.
    let side = SynthOptions::clean(ExerciseKind::BicepCurl);
    let mut s = Session::new(ExerciseKind::JumpingJack, default_config());
    let mut cues = vec![];
    for i in 0..120 {
        let (pose, _, _) = synth_pose(ExerciseKind::BicepCurl, 0, &side);
        cues.extend(
            s.process(Some(&pose), i * FPS_MS)
                .cues
                .into_iter()
                .map(|c| c.kind),
        );
    }
    assert!(cues.contains(&CueKind::FaceCamera), "{cues:?}");
}

#[test]
fn standing_person_is_not_counted_as_push_ups() {
    // Curls performed while a push-up session is running must not count.
    let curls = noisy(ExerciseKind::BicepCurl);
    let mut s = Session::new(ExerciseKind::PushUp, default_config());
    let mut cues = vec![];
    let mut t = 0;
    while t < curls.lead_in_ms + curls.period_ms * 4 {
        let (pose, _, _) = synth_pose(ExerciseKind::BicepCurl, t, &curls);
        cues.extend(s.process(Some(&pose), t).cues.into_iter().map(|c| c.kind));
        t += FPS_MS;
    }
    assert_eq!(s.summary().reps, 0);
    assert!(cues.contains(&CueKind::GetIntoPosition), "{cues:?}");
}

#[test]
fn walking_into_frame_mid_movement_does_not_count() {
    // Start the video in the middle of a squat: nothing counts until the
    // person has been seen standing in the start position.
    let kind = ExerciseKind::Squat;
    let opts = SynthOptions {
        lead_in_ms: 0,
        ..noisy(kind)
    };
    let mut s = Session::new(kind, default_config());
    let start = (opts.period_ms as f32 * 0.4) as i64;
    let mut t = start;
    while t < start + opts.period_ms * 3 {
        let (pose, _, _) = synth_pose(kind, t, &opts);
        s.process(Some(&pose), t);
        t += FPS_MS;
    }
    // The interrupted first rep is ignored; the following full reps count.
    assert_eq!(s.summary().reps, 2);
}

#[test]
fn cues_are_rate_limited() {
    let kind = ExerciseKind::PushUp;
    let opts = always(kind, Flaw::Primary);
    let mut session = Session::new(kind, default_config());
    let mut times = vec![];
    let mut t = 0;
    while t < opts.lead_in_ms + opts.period_ms * 6 {
        let (pose, _, _) = synth_pose(kind, t, &opts);
        for c in session.process(Some(&pose), t).cues {
            if c.kind == CueKind::HipsSagging {
                times.push(t);
            }
        }
        t += FPS_MS;
    }
    assert!(times.len() >= 2, "{times:?}");
    assert!(times.windows(2).all(|w| w[1] - w[0] >= 4000), "{times:?}");
}

#[test]
fn summary_statistics() {
    let kind = ExerciseKind::Squat;
    let r = run(
        kind,
        SynthOptions {
            flaws: FlawPlan::EveryNth(3),
            ..noisy(kind)
        },
        6,
    );
    let s = r.session.summary();
    // Reps 3 and 6 are mistakes: rep 3 shallow (not counted), rep 6 chest drop.
    assert_eq!(s.reps, 5, "{s:?}");
    assert_eq!(s.partial_reps, 1);
    assert_eq!(s.rep_qualities.len(), 5);
    assert!(
        s.fastest_rep_ms > 0
            && s.fastest_rep_ms <= s.average_rep_ms
            && s.average_rep_ms <= s.slowest_rep_ms
    );
    assert!(s.active_ms > 6 * 2000);
    assert!(s.issues.iter().any(|i| i.kind == CueKind::ChestDropping));
    assert!(s.tips.len() >= 2);
    assert_eq!(s.exercise, kind);
}

#[test]
fn reset_clears_everything() {
    let kind = ExerciseKind::Squat;
    let mut r = run(kind, noisy(kind), 2);
    assert_eq!(r.session.summary().reps, 2);
    r.session.reset();
    let s = r.session.summary();
    assert_eq!(s.reps, 0);
    assert_eq!(s.active_ms, 0);
    assert!(s.issues.is_empty());
}

#[test]
fn demo_mode_runs_for_every_exercise() {
    for kind in ALL {
        let r = run(kind, SynthOptions::demo(kind), 8);
        let s = r.session.summary();
        if is_hold(kind) {
            assert!(s.hold_ms > 0, "{s:?}");
        } else {
            // Every 4th demo rep is a deliberate mistake (some are shallow and don't count).
            assert!(s.reps >= 6, "{kind:?}: {s:?}");
        }
    }
}

#[test]
fn robust_to_heavy_landmark_jitter() {
    // Real detectors jitter several pixels per frame; counts must not change.
    for noise_px in [6.0, 10.0] {
        for kind in rep_exercises() {
            for seed in 1..4 {
                let opts = SynthOptions {
                    noise_px,
                    seed,
                    ..SynthOptions::clean(kind)
                };
                let s = run(kind, opts, 5).session.summary();
                assert_eq!(s.reps, 5, "{kind:?} noise={noise_px} seed={seed}: {s:?}");
            }
        }
    }
}

#[test]
fn rushed_lowering_gets_control_cue() {
    let kind = ExerciseKind::Squat;
    let opts = SynthOptions {
        period_ms: 1100,
        ..noisy(kind)
    };
    let r = run(kind, opts, 4);
    assert!(r.cues.contains(&CueKind::LoweringTooFast), "{:?}", r.cues);
    assert!(
        r.rep_events.iter().all(|e| e.out_ms < 350),
        "{:?}",
        r.rep_events
    );
}

#[test]
fn reports_tempo_and_range_per_rep() {
    let kind = ExerciseKind::PushUp;
    let r = run(kind, noisy(kind), 3);
    for e in &r.rep_events {
        assert!(e.out_ms > 300 && e.out_ms < 1500, "{e:?}");
        assert!(e.return_ms > 200 && e.return_ms < 1500, "{e:?}");
        assert_eq!(e.range_pct, 100, "{e:?}");
        assert_eq!(e.limb, Limb::Both);
    }
    let s = r.session.summary();
    assert!(s.average_out_ms > 0 && s.average_return_ms > 0);
    assert!(s.average_range_pct > 99.0);
    assert_eq!((s.left_reps, s.right_reps), (0, 0));
}

#[test]
fn counts_each_side_for_per_side_exercises() {
    // High knees alternate legs: every knee drive is a rep.
    let kind = ExerciseKind::HighKnees;
    let r = run(kind, noisy(kind), 6);
    let s = r.session.summary();
    assert_eq!(s.reps, 6, "{s:?}");
    assert_eq!((s.left_reps, s.right_reps), (3, 3));
    let limbs: Vec<Limb> = r.rep_events.iter().map(|e| e.limb).collect();
    assert_eq!(
        limbs,
        [
            Limb::Left,
            Limb::Right,
            Limb::Left,
            Limb::Right,
            Limb::Left,
            Limb::Right
        ]
    );

    // Mountain climbers too.
    let kind = ExerciseKind::MountainClimber;
    let s = run(kind, noisy(kind), 6).session.summary();
    assert_eq!((s.reps, s.left_reps, s.right_reps), (6, 3, 3), "{s:?}");

    // Curling both arms together is one rep but works both sides.
    let kind = ExerciseKind::BicepCurl;
    let r = run(kind, noisy(kind), 4);
    let s = r.session.summary();
    assert_eq!((s.reps, s.left_reps, s.right_reps), (4, 4, 4), "{s:?}");
    assert!(r.session.summary().reps == 4);

    // Alternating curls: one side per rep.
    let alt = SynthOptions {
        alternate_arms: true,
        ..noisy(kind)
    };
    let s = run(kind, alt, 6).session.summary();
    assert_eq!((s.reps, s.left_reps, s.right_reps), (6, 3, 3), "{s:?}");
}

#[test]
fn wall_sit_hold_and_coaching() {
    let kind = ExerciseKind::WallSit;
    let clean = run_with(kind, SynthOptions::clean(kind), 10_000, |_| {});
    let s = clean.session.summary();
    assert!(s.hold_ms > 9_000 && s.hold_ms <= 10_000, "{s:?}");
    assert_eq!(clean.last.unwrap().phase, RepPhase::Holding);

    let flawed = run_with(kind, SynthOptions::demo(kind), 24_000, |_| {});
    let s = flawed.session.summary();
    assert!(
        flawed.cues.contains(&CueKind::NotDeepEnough),
        "{:?}",
        flawed.cues
    );
    assert!(
        flawed.cues.contains(&CueKind::TorsoLeaning),
        "{:?}",
        flawed.cues
    );
    assert!(s.hold_ms < 20_000 && s.hold_ms > 12_000, "{s:?}");
}

#[test]
fn pull_ups_need_to_be_hanging() {
    // Standing curls must not count as pull-ups.
    let curls = noisy(ExerciseKind::BicepCurl);
    let mut s = Session::new(ExerciseKind::PullUp, default_config());
    let mut t = 0;
    while t < curls.lead_in_ms + curls.period_ms * 4 {
        let (pose, _, _) = synth_pose(ExerciseKind::BicepCurl, t, &curls);
        s.process(Some(&pose), t);
        t += FPS_MS;
    }
    assert_eq!(s.summary().reps, 0);
}

#[test]
fn burpees_count_stand_to_plank_cycles() {
    let kind = ExerciseKind::Burpee;
    let r = run(kind, noisy(kind), 4);
    assert_eq!(r.session.summary().reps, 4);
}
