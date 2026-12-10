import 'package:unorm_dart/unorm_dart.dart' as unorm;

final _nonAscii = RegExp(r'[^\x00-\x7f]');

String normalizeProfileSearchText(String value) =>
    _nonAscii.hasMatch(value) ? unorm.nfkc(value) : value;

class ProfileSearchPattern {
  ProfileSearchPattern._(this._raw, this._folded);

  final RegExp _raw;
  final RegExp _folded;

  static ProfileSearchPattern? tryParse(String query) {
    RegExp compile(String source) =>
        RegExp(source, caseSensitive: false, unicode: true);
    try {
      final raw = compile(query);
      final source = _nonAscii.hasMatch(query) ? _foldPattern(query) : query;
      var folded = raw;
      if (source != query) {
        try {
          folded = compile(source);
        } on FormatException {
          // Folding can reverse the endpoints of a valid character range.
        }
      }
      return ProfileSearchPattern._(raw, folded);
    } on FormatException {
      return null;
    }
  }

  bool hasMatch(String label) {
    if (_raw.hasMatch(label)) return true;
    final text = normalizeProfileSearchText(label);
    return (_folded != _raw || text != label) && _folded.hasMatch(text);
  }
}

const _escape =
    r'\\(?:[pP]\{[^}]*\}|k<[^>]*>|u\{[^}]*\}|u[\da-fA-F]{4}|x[\da-fA-F]{2}|c[a-zA-Z]|[0-9]+|[\s\S])';
final _syntax = RegExp(
  '$_escape|'
  r'\(\?(?:<[=!]|<[^>]+>|[:=!]|[ims-]+:)|[\\^$.*+?()\[\]{}|]',
  unicode: true,
);
final _classSyntax = RegExp('$_escape|\\]', unicode: true);

String _codePointEscape(int rune) => '\\u{${rune.toRadixString(16)}}';

// A folded digit must not extend a preceding backreference (e.g. `\1２`).
String _literalSource(String original, String folded) =>
    original == folded ? original : folded.runes.map(_codePointEscape).join();

String _foldPattern(String query) {
  final out = StringBuffer();
  var inClass = false;
  var end = 0;
  void writeLiteral(String text, {bool quantified = false}) {
    if (text.isEmpty) return;
    if (inClass) {
      for (final rune in text.runes) {
        final char = String.fromCharCode(rune);
        final folded = normalizeProfileSearchText(char);
        // A class member denotes one code point, not a sequence of atoms.
        out.write(
          folded.runes.length == 1 ? _literalSource(char, folded) : char,
        );
      }
    } else if (quantified) {
      final last = String.fromCharCode(text.runes.last);
      writeLiteral(text.substring(0, text.length - last.length));
      final folded = normalizeProfileSearchText(last);
      final atom = _literalSource(last, folded);
      out.write(folded.runes.length == 1 ? atom : '(?:$atom)');
    } else {
      out.write(_literalSource(text, normalizeProfileSearchText(text)));
    }
  }

  while (end < query.length) {
    final syntax = inClass ? _classSyntax : _syntax;
    final matches = syntax.allMatches(query, end).iterator;
    if (!matches.moveNext()) break;
    final match = matches.current;
    final token = match[0]!;
    writeLiteral(
      query.substring(end, match.start),
      quantified: const {'*', '+', '?', '{'}.contains(token),
    );
    out.write(token);
    if (token == '[') inClass = true;
    if (token == ']') inClass = false;
    end = match.end;
  }
  writeLiteral(query.substring(end));
  return out.toString();
}
