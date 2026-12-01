//! The Dart-facing API. Every public function and type in this module tree is
//! exposed to Flutter by `flutter_rust_bridge_codegen generate`.

pub mod exercises;
pub mod health;
pub mod i18n;
pub mod progress;
pub mod session;
pub mod types;

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}
