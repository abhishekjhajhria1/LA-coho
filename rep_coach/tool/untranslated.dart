// Lists string literals in lib/ that look like user-facing English but are
// not passed to t(), tf(), tp() or T. Review the output by hand: ids, keys,
// brand names and log messages are expected to stay untranslated.
//
//   dart run tool/untranslated.dart
import 'dart:io';

import 'i18n_scanner.dart';

final _looksLikeText = RegExp(r'^[A-Z][a-z]+[a-z ,.!?…’\x27]*');
final _ignoredBefore = RegExp(
  r'(Key\(|ValueKey\(|MethodChannel\(|RegExp\(|\bcase|==|!=|'
  r'Exception\(|Error\(|getString\(|setString\(|fontFamily:|'
  r"\bj(son)?\[|named\(|static const \w+ =|\bconst \w+ =)\s*$",
);

void main() {
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File ||
        !f.path.endsWith('.dart') ||
        f.path.contains('/rust/') ||
        f.path.endsWith('.g.dart')) {
      continue;
    }
    final src = f.readAsStringSync();
    for (final lit in literals(src)) {
      if (isTranslated(src, lit) || !_looksLikeText.hasMatch(lit.value)) {
        continue;
      }
      final from = lit.start > 60 ? lit.start - 60 : 0;
      final before = src.substring(from, lit.start);
      if (_ignoredBefore.hasMatch(before)) continue;
      final line = '\n'.allMatches(src.substring(0, lit.start)).length + 1;
      stdout.writeln('${f.path}:$line: ${lit.value.replaceAll('\n', r'\n')}');
    }
  }
}
