import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:intl/date_symbol_data_local.dart' show initializeDateFormatting;
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart'
    show
        BuildContext,
        StatelessWidget,
        Text,
        TextAlign,
        TextOverflow,
        TextStyle,
        Widget;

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

/// "1 day" / "3 days" style plurals: [one] and [many] are templates where
/// {0} is [n]; [more] fills {1}, {2}…
String tp(int n, String one, String many, [List<Object?> more = const []]) =>
    tf(n == 1 ? one : many, [n, ...more]);

bool _dateSymbolsLoaded = false;

String get _dateLocale {
  if (!_dateSymbolsLoaded) {
    // Loads the bundled date names for every locale; synchronous despite
    // the Future.
    initializeDateFormatting();
    _dateSymbolsLoaded = true;
  }
  return _current.name;
}

/// "Monday, 3 March" in the current language.
String formatDayDate(DateTime d) => DateFormat.MMMMEEEEd(_dateLocale).format(d);

/// "Mon, 3 Mar 18:30" in the current language.
String formatShortDateTime(DateTime d) =>
    DateFormat.MMMEd(_dateLocale).add_Hm().format(d);

/// "3 Mar 2026" in the current language.
String formatDate(DateTime d) => DateFormat.yMMMd(_dateLocale).format(d);

/// A [Text] that shows [en] in the current language.
///
/// Const-friendly: `const T('Save')` stays const, and translates when built.
class T extends StatelessWidget {
  const T(
    this.en, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
  });

  final String en;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;

  @override
  Widget build(BuildContext context) => Text(
    t(en),
    style: style,
    textAlign: textAlign,
    maxLines: maxLines,
    overflow: overflow,
    softWrap: softWrap,
  );
}
