//! Language of the engine's text (guides, spoken cues, readiness, badges).

use crate::engine::i18n::{self, Lang};

/// Languages the engine can speak, as language codes.
#[flutter_rust_bridge::frb(sync)]
pub fn supported_languages() -> Vec<String> {
    vec!["en".into(), "hi".into(), "es".into(), "fr".into(), "de".into()]
}

/// Sets the engine language from a code such as `hi` or `es-MX`. Unknown
/// codes fall back to English.
#[flutter_rust_bridge::frb(sync)]
pub fn set_language(code: String) {
    i18n::set_language(Lang::from_code(&code));
}
