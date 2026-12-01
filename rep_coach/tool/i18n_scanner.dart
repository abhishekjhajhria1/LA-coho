/// Finds the strings RepUp translates: the English literals passed to
/// `t()`, `tf()`, `tp()` and the `T` widget. Shared by
/// `tool/gen_strings.dart` and the translation coverage test.
library;

/// A string literal in Dart source; adjacent literals are merged.
class Literal {
  const Literal(this.start, this.end, this.value, this.interpolated);
  final int start;
  final int end;
  final String value;
  final bool interpolated;
}

const _escapes = {
  'n': '\n',
  't': '\t',
  "'": "'",
  '"': '"',
  r'\': r'\',
  r'$': r'$',
};

final _ident = RegExp(r'\$[A-Za-z_]\w*');
final _space = RegExp(r'^\s*$');

(int, String, bool) _stringAt(String src, int i) {
  var raw = false;
  if (src[i] == 'r' || src[i] == 'R') {
    raw = true;
    i++;
  }
  final q = src[i];
  final delim = src.startsWith(q * 3, i) ? q * 3 : q;
  i += delim.length;
  final out = StringBuffer();
  var interp = false;
  while (i < src.length) {
    if (src.startsWith(delim, i)) return (i + delim.length, '$out', interp);
    final c = src[i];
    if (!raw && c == r'\') {
      final n = src[i + 1];
      out.write(_escapes[n] ?? '\\$n');
      i += 2;
      continue;
    }
    if (!raw && c == r'$') {
      interp = true;
      if (src[i + 1] == '{') {
        var depth = 1;
        var j = i + 2;
        while (depth > 0) {
          if (src[j] == "'" || src[j] == '"') {
            j = _stringAt(src, j).$1;
            continue;
          }
          if (src[j] == '{') depth++;
          if (src[j] == '}') depth--;
          j++;
        }
        out.write(src.substring(i, j));
        i = j;
      } else {
        final m = _ident.matchAsPrefix(src, i)!;
        out.write(m[0]);
        i = m.end;
      }
      continue;
    }
    out.write(c);
    i++;
  }
  throw FormatException('Unterminated string', src, i);
}

bool _isWordChar(String c) => RegExp(r'[\w$]').hasMatch(c);

/// Every string literal in [src], skipping comments.
List<Literal> literals(String src) {
  final res = <Literal>[];
  var i = 0;
  while (i < src.length) {
    final c = src[i];
    if (src.startsWith('//', i)) {
      final e = src.indexOf('\n', i);
      i = e < 0 ? src.length : e;
    } else if (src.startsWith('/*', i)) {
      i = src.indexOf('*/', i) + 2;
    } else if (c == "'" ||
        c == '"' ||
        ((c == 'r' || c == 'R') &&
            i + 1 < src.length &&
            (src[i + 1] == "'" || src[i + 1] == '"') &&
            (i == 0 || !_isWordChar(src[i - 1])))) {
      final (end, value, interp) = _stringAt(src, i);
      if (res.isNotEmpty && _space.hasMatch(src.substring(res.last.end, i))) {
        final prev = res.removeLast();
        res.add(
          Literal(
            prev.start,
            end,
            prev.value + value,
            prev.interpolated || interp,
          ),
        );
      } else {
        res.add(Literal(i, end, value, interp));
      }
      i = end;
    } else if (_isWordChar(c)) {
      // Skip identifiers so a trailing r of a name isn't read as a raw string.
      while (i < src.length && _isWordChar(src[i])) {
        i++;
      }
    } else {
      i++;
    }
  }
  return res;
}

final _direct = RegExp(r'(?<![\w.$])(t|tf|T)\(\s*$');
final _pluralOne = RegExp(r'(?<![\w.$])tp\(\s*[^,()]+(?:\([^()]*\))?\s*,\s*$');
final _pluralMany = RegExp(
  r'''(?<![\w.$])tp\(\s*[^,()]+(?:\([^()]*\))?\s*,\s*(?:'[^']*'|"[^"]*")\s*,\s*$''',
);

/// True when [lit] is a translatable argument of t/tf/tp/T.
bool isTranslated(String src, Literal lit) {
  final from = lit.start > 400 ? lit.start - 400 : 0;
  final before = src.substring(from, lit.start);
  return _direct.hasMatch(before) ||
      _pluralOne.hasMatch(before) ||
      _pluralMany.hasMatch(before);
}

/// Translation keys used in [src].
Iterable<String> translationKeys(String src) sync* {
  for (final lit in literals(src)) {
    if (isTranslated(src, lit)) yield lit.value;
  }
}

/// `{0}`, `{1}`… in [s], sorted.
List<String> placeholders(String s) =>
    (RegExp(r'\{\d+\}').allMatches(s).map((m) => m[0]!).toSet().toList()
      ..sort());

/// Reads strings.tsv: key → [hi, es, fr, de]. `\n` and `\t` are escaped.
Map<String, List<String>> readTsv(String text) {
  String unescape(String s) => s.replaceAllMapped(
    RegExp(r'\\(.)'),
    (m) => switch (m[1]) {
      'n' => '\n',
      't' => '\t',
      _ => m[1]!,
    },
  );
  final rows = <String, List<String>>{};
  for (final line in text.split('\n').skip(1)) {
    if (line.trim().isEmpty) continue;
    final cols = line.split('\t').map(unescape).toList();
    while (cols.length < 5) {
      cols.add('');
    }
    rows[cols[0]] = cols.sublist(1, 5);
  }
  return rows;
}

/// The translation problems with [rows] for the [used] keys.
List<String> problems(Map<String, List<String>> rows, Set<String> used) {
  const langs = ['hi', 'es', 'fr', 'de'];
  final out = <String>[];
  for (final key in used) {
    final row = rows[key];
    if (row == null) {
      out.add('missing: ${key.replaceAll('\n', r'\n')}');
      continue;
    }
    final want = placeholders(key);
    for (var i = 0; i < 4; i++) {
      if (row[i].trim().isEmpty) {
        out.add('blank ${langs[i]}: $key');
      } else if (placeholders(row[i]).join() != want.join()) {
        out.add('placeholders ${langs[i]}: $key');
      }
    }
  }
  return out;
}
