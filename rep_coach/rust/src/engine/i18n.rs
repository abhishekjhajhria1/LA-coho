//! Translations for every user-facing string the engine produces (exercise
//! guides, spoken form cues, readiness, badges, levels, suggestions).
//!
//! Strings are written in English in the code and looked up in
//! `strings.tsv` (en, hi, es, fr, de); missing entries fall back to English.
//! Templates use `{0}`, `{1}`… placeholders, filled by [`trf`].

use std::cell::Cell;
use std::collections::HashMap;
use std::sync::atomic::{AtomicU8, Ordering};
use std::sync::OnceLock;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Lang {
    En,
    Hi,
    Es,
    Fr,
    De,
}

impl Lang {
    pub const ALL: [Lang; 5] = [Lang::En, Lang::Hi, Lang::Es, Lang::Fr, Lang::De];

    /// From a language code such as `hi` or `es-MX`. Unknown codes are English.
    pub fn from_code(code: &str) -> Lang {
        match code
            .split(['-', '_'])
            .next()
            .unwrap_or("")
            .to_ascii_lowercase()
            .as_str()
        {
            "hi" => Lang::Hi,
            "es" => Lang::Es,
            "fr" => Lang::Fr,
            "de" => Lang::De,
            _ => Lang::En,
        }
    }

    fn column(self) -> usize {
        self as usize
    }
}

static GLOBAL: AtomicU8 = AtomicU8::new(0);

thread_local! {
    /// Overrides the global language on one thread (used by tests).
    static OVERRIDE: Cell<Option<Lang>> = const { Cell::new(None) };
}

/// Sets the language for the whole engine.
pub fn set_language(lang: Lang) {
    GLOBAL.store(lang as u8, Ordering::Relaxed);
}

/// Sets the language for the current thread only (`None` clears it).
pub fn set_thread_language(lang: Option<Lang>) {
    OVERRIDE.with(|o| o.set(lang));
}

pub fn language() -> Lang {
    OVERRIDE
        .with(|o| o.get())
        .unwrap_or_else(|| Lang::ALL[GLOBAL.load(Ordering::Relaxed) as usize % Lang::ALL.len()])
}

type Table = HashMap<&'static str, [&'static str; 5]>;

fn table() -> &'static Table {
    static TABLE: OnceLock<Table> = OnceLock::new();
    TABLE.get_or_init(|| {
        include_str!("strings.tsv")
            .lines()
            .filter(|l| !l.is_empty() && !l.starts_with('#'))
            .filter_map(|l| {
                let cols: Vec<&'static str> = l.split('\t').collect();
                (cols.len() == 5).then(|| (cols[0], [cols[0], cols[1], cols[2], cols[3], cols[4]]))
            })
            .collect()
    })
}

/// Whether [`en`] has an entry in the translation table.
pub fn has_translation(en: &str) -> bool {
    table().contains_key(en)
}

/// The current language's version of an English string.
pub fn tr(en: &str) -> &str {
    match language() {
        Lang::En => en,
        lang => table().get(en).map(|row| row[lang.column()]).unwrap_or(en),
    }
}

/// Owned translation, for struct fields.
pub fn tr_s(en: &str) -> String {
    tr(en).to_string()
}

/// Translates a template and fills `{0}`, `{1}`… with `args`.
pub fn trf(template: &str, args: &[String]) -> String {
    let mut out = tr(template).to_string();
    for (i, a) in args.iter().enumerate() {
        out = out.replace(&format!("{{{i}}}"), a);
    }
    out
}

/// Every table row (en, hi, es, fr, de), for consistency checks.
pub fn rows() -> impl Iterator<Item = &'static [&'static str; 5]> {
    table().values()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::types::{CueKind, ExerciseKind, ReadinessInput, WorkoutStat};
    use crate::engine::{exercises, health, progress};

    fn all_cues() -> Vec<CueKind> {
        use CueKind::*;
        vec![
            StepIntoFrame,
            FullBodyNotVisible,
            TurnSideways,
            FaceCamera,
            GetIntoPosition,
            Ready,
            NotDeepEnough,
            NotFullyExtended,
            TooFast,
            LoweringTooFast,
            ChestDropping,
            KneesCaving,
            HipsSagging,
            HipsPiking,
            ElbowsDrifting,
            BodySwinging,
            UnevenArms,
            RaisedTooHigh,
            TorsoLeaning,
            FeetTooNarrow,
            ChinBelowBar,
            GreatForm,
        ]
    }

    fn placeholders(s: &str) -> Vec<String> {
        let mut v: Vec<String> = (0..5)
            .map(|i| format!("{{{i}}}"))
            .filter(|p| s.contains(p.as_str()))
            .collect();
        v.sort();
        v
    }

    #[test]
    fn every_engine_string_has_a_translation() {
        set_thread_language(Some(Lang::En));
        let mut missing = Vec::new();
        let mut check = |s: &str| {
            if !has_translation(s) {
                missing.push(s.to_string());
            }
        };
        for kind in exercises::ALL {
            let info = exercises::info(kind);
            check(&info.name);
            check(&info.tagline);
            check(&info.camera_tip);
            info.muscles
                .iter()
                .chain(&info.steps)
                .chain(&info.tips)
                .for_each(|s| check(s));
            for cue in all_cues() {
                check(&exercises::cue_message(kind, cue));
                if let Some(t) = exercises::tip(kind, cue) {
                    check(&t);
                }
            }
        }
        for level in 0..30 {
            check(&progress::level_name(level));
        }
        for b in progress::progress_report(&[], 0).badges {
            check(&b.name);
            check(&b.description);
        }
        set_thread_language(None);
        assert!(missing.is_empty(), "untranslated: {missing:#?}");
    }

    #[test]
    fn translations_keep_their_placeholders_and_are_not_blank() {
        for row in rows() {
            let want = placeholders(row[0]);
            for (i, t) in row.iter().enumerate() {
                assert!(!t.trim().is_empty(), "blank column {i} for {:?}", row[0]);
                assert_eq!(
                    placeholders(t),
                    want,
                    "placeholders differ in column {i} for {:?}",
                    row[0]
                );
            }
        }
    }

    #[test]
    fn engine_speaks_the_chosen_language() {
        set_thread_language(Some(Lang::Hi));
        assert_eq!(exercises::info(ExerciseKind::Squat).name, "स्क्वाट");
        assert_eq!(
            exercises::cue_message(ExerciseKind::Squat, CueKind::GreatForm),
            "बेहतरीन फ़ॉर्म, ऐसे ही जारी रखिए!"
        );
        set_thread_language(Some(Lang::Es));
        let r = health::readiness(&ReadinessInput {
            resting_hr: Some(52.0),
            resting_hr_baseline: Some(56.0),
            hrv_ms: Some(75.0),
            hrv_baseline_ms: Some(65.0),
            sleep_hours: Some(8.2),
            load_7d: 0.0,
            load_28d_weekly_avg: 0.0,
        });
        assert_eq!(r.headline, "Listo para darlo todo");
        assert!(
            r.factors.contains(&"Gran descanso (8.2 h)".to_string()),
            "{:?}",
            r.factors
        );
        set_thread_language(Some(Lang::De));
        let history = vec![WorkoutStat {
            exercise: ExerciseKind::Squat,
            local_day: 0,
            local_hour: 9,
            reps: 20,
            hold_ms: 0,
            average_quality: 92.0,
            duration_ms: 60_000,
            calories: 10.0,
            target: 20,
        }];
        let s = progress::suggest_target(&history, ExerciseKind::Squat);
        assert_eq!(
            s.reason,
            "Du hast 20 Wiederholungen mit 92 % Technik geschafft. Zeit, um 2 zu steigern."
        );
        set_thread_language(None);
    }

    #[test]
    fn language_codes() {
        assert_eq!(Lang::from_code("hi-IN"), Lang::Hi);
        assert_eq!(Lang::from_code("es_MX"), Lang::Es);
        assert_eq!(Lang::from_code("pt"), Lang::En);
    }
}
