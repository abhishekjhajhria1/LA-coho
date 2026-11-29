import 'dart:ui' show Locale, PlatformDispatcher;

import '../rust/api/i18n.dart' as engine;
import 'strings.g.dart';

/// Languages RepUp speaks. The app's own text is translated here; the Rust
/// engine translates its guides, cues and readiness text itself.
enum AppLanguage {
  en('English', 'en-US'),
  hi('हिन्दी', 'hi-IN'),
  es('Español', 'es-ES'),
  fr('Français', 'fr-FR'),
  de('Deutsch', 'de-DE');

  const AppLanguage(this.nativeName, this.speechLocale);

  /// The language's name in that language, for the picker.
  final String nativeName;

  /// Text-to-speech voice locale.
  final String speechLocale;

  Locale get locale => Locale(name);

  static AppLanguage? fromCode(String? code) {
    if (code == null || code.isEmpty) return null;
    final short = code.split(RegExp('[-_]')).first.toLowerCase();
    for (final l in values) {
      if (l.name == short) return l;
    }
    return null;
  }

  /// The phone's language if RepUp supports it, otherwise English.
  static AppLanguage get system {
    for (final l in PlatformDispatcher.instance.locales) {
      final match = fromCode(l.languageCode);
      if (match != null) return match;
    }
    return AppLanguage.en;
  }

  /// [code] from the profile ('' = follow the phone).
  static AppLanguage resolve(String code) => fromCode(code) ?? system;
}

AppLanguage _current = AppLanguage.en;

/// The language strings are translated into right now.
AppLanguage get currentLanguage => _current;

/// Switches the app and the engine to [language].
void setAppLanguage(AppLanguage language) {
  _current = language;
  try {
    engine.setLanguage(code: language.name);
  } catch (_) {
    // The engine isn't loaded (some tests): only the app text changes.
  }
}

/// [en] in the current language. English text is the key; untranslated
/// strings fall back to English.
String t(String en) {
  if (_current == AppLanguage.en) return en;
  final row = kStrings[en];
  if (row == null) return en;
  final s = row[_current.index - 1];
  return s.isEmpty ? en : s;
}

/// Translates [template] and fills `{0}`, `{1}`… with [args].
String tf(String template, List<Object?> args) {
  var s = t(template);
  for (var i = 0; i < args.length; i++) {
    s = s.replaceAll('{$i}', '${args[i]}');
  }
  return s;
}

/// "1 day" / "3 days" style plurals: [one] and [many] are templates with {0}.
String tp(int n, String one, String many) => tf(n == 1 ? one : many, [n]);
