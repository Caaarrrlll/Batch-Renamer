import 'package:material_ui/material_ui.dart';

sealed class Rule {
  const Rule();

  String apply(String filename);

  void reset() {}

  IconData get icon;
  String get label;
  Map<String, dynamic> toJson();

  ({String name, String ext}) _splitNameAndExt(
    String filename, {
    bool skipExtension = true,
  }) {
    final extIndex = filename.lastIndexOf('.');
    final name = skipExtension && extIndex > 0
        ? filename.substring(0, extIndex)
        : filename;
    final ext = skipExtension && extIndex > 0
        ? filename.substring(extIndex)
        : '';
    return (name: name, ext: ext);
  }

  /// Moves [count] characters forward from code-unit index [start] in [s]
  /// and returns the new code-unit index, never past the end. Positions in
  /// rules count characters, so emoji and other surrogate pairs (two code
  /// units each) are never split.
  static int _advance(String s, int start, int count) {
    var index = start;
    for (var i = 0; i < count && index < s.length; i++) {
      final isPair =
          index + 1 < s.length &&
          (s.codeUnitAt(index) & 0xFC00) == 0xD800 &&
          (s.codeUnitAt(index + 1) & 0xFC00) == 0xDC00;
      index += isPair ? 2 : 1;
    }
    return index;
  }

  /// The code-unit index of character number [charIndex] (from 0) in [s].
  static int _charIndex(String s, int charIndex) => _advance(s, 0, charIndex);

  static Rule fromJson(Map<String, dynamic> json) {
    return switch (json[r'$type'] as String) {
      'findReplace' => FindReplaceRule.fromJson(json),
      'insert' => InsertRule.fromJson(json),
      'delete' => DeleteRule.fromJson(json),
      'cleanUp' => CleanUpRule.fromJson(json),
      'changeCase' => ChangeCaseRule.fromJson(json),
      'regex' => RegexRule.fromJson(json),
      'serialize' => SerializeRule.fromJson(json),
      _ => throw FormatException('Unknown rule type: ${json[r'$type']}'),
    };
  }
}

enum Occurrence { all, first, last }

enum InsertPosition { prefix, suffix, position }

enum DeleteFrom { position, delimiter }

enum ChangeCase {
  capitalizeWords,
  lowerCase,
  upperCase,
  invertCase,
  firstLetter,
}

enum DeleteUntil { count, delimiter, tillEnd }

class FindReplaceRule extends Rule {
  final String find;
  final String replace;
  final Occurrence occurrence;
  final bool caseSensitive;
  final bool wholeWords;
  final bool skipExtension;

  const FindReplaceRule({
    this.find = '',
    this.replace = '',
    this.occurrence = Occurrence.all,
    this.caseSensitive = false,
    this.wholeWords = false,
    this.skipExtension = true,
  });

  @override
  IconData get icon => Icons.find_replace;

  @override
  String get label => "Find & Replace";

  @override
  String apply(String filename) {
    if (find.isEmpty) return filename;

    final (:name, :ext) = _splitNameAndExt(
      filename,
      skipExtension: skipExtension,
    );

    if (wholeWords) {
      final pattern = RegExp(
        r'\b' + RegExp.escape(find) + r'\b',
        caseSensitive: caseSensitive,
      );
      return _applyOccurrence(name, pattern) + ext;
    }

    final pattern = RegExp(RegExp.escape(find), caseSensitive: caseSensitive);
    return _applyOccurrence(name, pattern) + ext;
  }

  String _applyOccurrence(String input, RegExp pattern) {
    switch (occurrence) {
      case Occurrence.first:
        return input.replaceFirst(pattern, replace);
      case Occurrence.last:
        final matches = pattern.allMatches(input).toList();
        if (matches.isEmpty) return input;
        final last = matches.last;
        return input.substring(0, last.start) +
            replace +
            input.substring(last.end);
      case Occurrence.all:
        return input.replaceAll(pattern, replace);
    }
  }

  @override
  Map<String, dynamic> toJson() => {
    r'$type': 'findReplace',
    'find': find,
    'replace': replace,
    'occurrence': occurrence.name,
    'caseSensitive': caseSensitive,
    'wholeWords': wholeWords,
    'skipExtension': skipExtension,
  };

  factory FindReplaceRule.fromJson(Map<String, dynamic> json) =>
      FindReplaceRule(
        find: json['find'] as String? ?? '',
        replace: json['replace'] as String? ?? '',
        occurrence: Occurrence.values.byName(
          json['occurrence'] as String? ?? 'all',
        ),
        caseSensitive: json['caseSensitive'] as bool? ?? false,
        wholeWords: json['wholeWords'] as bool? ?? false,
        skipExtension: json['skipExtension'] as bool? ?? true,
      );
}

class InsertRule extends Rule {
  final String insertText;
  final InsertPosition position;
  final int positionIndex;
  final bool rightToLeft;
  final bool skipExtension;

  const InsertRule({
    this.insertText = '',
    this.position = InsertPosition.prefix,
    this.positionIndex = 1,
    this.rightToLeft = false,
    this.skipExtension = true,
  });

  @override
  IconData get icon => Icons.text_increase;

  @override
  String get label => "Insert";

  @override
  String apply(String filename) {
    if (insertText.isEmpty) return filename;

    final (:name, :ext) = _splitNameAndExt(
      filename,
      skipExtension: skipExtension,
    );

    switch (position) {
      case InsertPosition.prefix:
        return insertText + name + ext;
      case InsertPosition.suffix:
        return name + insertText + ext;
      case InsertPosition.position:
        var chars = positionIndex - 1;
        if (rightToLeft) {
          chars = name.runes.length - chars;
        }
        final index = Rule._charIndex(name, chars);
        return name.substring(0, index) +
            insertText +
            name.substring(index) +
            ext;
    }
  }

  @override
  Map<String, dynamic> toJson() => {
    r'$type': 'insert',
    'insertText': insertText,
    'position': position.name,
    'positionIndex': positionIndex,
    'rightToLeft': rightToLeft,
    'skipExtension': skipExtension,
  };

  factory InsertRule.fromJson(Map<String, dynamic> json) => InsertRule(
    insertText: json['insertText'] as String? ?? '',
    position: InsertPosition.values.byName(
      json['position'] as String? ?? 'prefix',
    ),
    positionIndex: json['positionIndex'] as int? ?? 1,
    rightToLeft: json['rightToLeft'] as bool? ?? false,
    skipExtension: json['skipExtension'] as bool? ?? true,
  );
}

class DeleteRule extends Rule {
  final DeleteFrom from;
  final int fromPosition;
  final String fromDelimiter;
  final DeleteUntil until;
  final int untilCount;
  final String untilDelimiter;
  final bool skipExtension;
  final bool rightToLeft;
  final bool keepDelimiters;

  const DeleteRule({
    this.from = DeleteFrom.position,
    this.fromPosition = 1,
    this.fromDelimiter = '',
    this.until = DeleteUntil.tillEnd,
    this.untilCount = 1,
    this.untilDelimiter = '',
    this.skipExtension = true,
    this.rightToLeft = false,
    this.keepDelimiters = false,
  });

  @override
  IconData get icon => Icons.backspace;

  @override
  String get label => "Delete";

  @override
  String apply(String filename) {
    final (:name, :ext) = _splitNameAndExt(
      filename,
      skipExtension: skipExtension,
    );

    // Right to left works on the reversed name, so the delimiters are
    // reversed too. Reversing by rune keeps emoji and other surrogate pairs
    // intact.
    final work = rightToLeft ? _reverse(name) : name;
    final fromDelim = rightToLeft ? _reverse(fromDelimiter) : fromDelimiter;
    final untilDelim = rightToLeft ? _reverse(untilDelimiter) : untilDelimiter;

    // Deleting from a delimiter that is not in the name would otherwise
    // fall back to the start and delete everything; leave the name as is.
    if (from == DeleteFrom.delimiter &&
        (fromDelim.isEmpty || !work.contains(fromDelim))) {
      return filename;
    }

    int fromIndex = _resolveFromIndex(work, fromDelim);
    int untilIndex = _resolveUntilIndex(work, fromIndex, untilDelim);

    if (fromIndex > untilIndex) {
      final temp = fromIndex;
      fromIndex = untilIndex;
      untilIndex = temp;
    }

    fromIndex = fromIndex.clamp(0, work.length);
    untilIndex = untilIndex.clamp(0, work.length);

    final result = work.substring(0, fromIndex) + work.substring(untilIndex);

    return (rightToLeft ? _reverse(result) : result) + ext;
  }

  static String _reverse(String s) =>
      String.fromCharCodes(s.runes.toList().reversed);

  int _resolveFromIndex(String work, String delimiter) {
    switch (from) {
      case DeleteFrom.position:
        return Rule._charIndex(work, fromPosition - 1);
      case DeleteFrom.delimiter:
        // apply() has already checked that the delimiter is present.
        return work.indexOf(delimiter);
    }
  }

  int _resolveUntilIndex(String work, int fromIndex, String delimiter) {
    switch (until) {
      case DeleteUntil.count:
        return Rule._advance(work, fromIndex, untilCount);
      case DeleteUntil.delimiter:
        if (delimiter.isEmpty) return work.length;
        final startSearch = Rule._advance(work, fromIndex, 1);
        if (startSearch >= work.length) return work.length;
        final index = work.indexOf(delimiter, startSearch);
        if (index < 0) return work.length;
        return keepDelimiters ? index : index + delimiter.length;
      case DeleteUntil.tillEnd:
        return work.length;
    }
  }

  @override
  Map<String, dynamic> toJson() => {
    r'$type': 'delete',
    'from': from.name,
    'fromPosition': fromPosition,
    'fromDelimiter': fromDelimiter,
    'until': until.name,
    'untilCount': untilCount,
    'untilDelimiter': untilDelimiter,
    'skipExtension': skipExtension,
    'rightToLeft': rightToLeft,
    'keepDelimiters': keepDelimiters,
  };

  factory DeleteRule.fromJson(Map<String, dynamic> json) => DeleteRule(
    from: DeleteFrom.values.byName(json['from'] as String? ?? 'position'),
    fromPosition: json['fromPosition'] as int? ?? 1,
    fromDelimiter: json['fromDelimiter'] as String? ?? '',
    until: DeleteUntil.values.byName(json['until'] as String? ?? 'tillEnd'),
    untilCount: json['untilCount'] as int? ?? 1,
    untilDelimiter: json['untilDelimiter'] as String? ?? '',
    skipExtension: json['skipExtension'] as bool? ?? true,
    rightToLeft: json['rightToLeft'] as bool? ?? false,
    keepDelimiters: json['keepDelimiters'] as bool? ?? false,
  );
}

class CleanUpRule extends Rule {
  final bool stripParentheses;
  final bool stripSquareBrackets;
  final bool stripCurlyBrackets;
  final Occurrence bracketStripOccurrence;
  final bool replaceFullStop;
  final bool replaceComma;
  final bool replaceUnderscore;
  final bool replacePlus;
  final bool replaceMinus;
  final bool replacePipe;
  final bool trimSpaces;
  final bool standardizeWhitespace;
  final bool skipExtension;

  const CleanUpRule({
    this.stripParentheses = false,
    this.stripSquareBrackets = false,
    this.stripCurlyBrackets = false,
    this.bracketStripOccurrence = Occurrence.last,
    this.replaceFullStop = false,
    this.replaceComma = false,
    this.replaceUnderscore = false,
    this.replacePlus = false,
    this.replaceMinus = false,
    this.replacePipe = false,
    this.trimSpaces = true,
    this.standardizeWhitespace = false,
    this.skipExtension = true,
  });

  static final _parentheses = RegExp(r'\([^)]*\)');
  static final _squareBrackets = RegExp(r'\[[^\]]*\]');
  static final _curlyBrackets = RegExp(r'\{[^}]*\}');
  static final _whitespace = RegExp(r'\s+');

  @override
  IconData get icon => Icons.cleaning_services;

  @override
  String get label => "Clean Up";

  @override
  String apply(String filename) {
    final (:name, :ext) = _splitNameAndExt(
      filename,
      skipExtension: skipExtension,
    );

    var result = name;

    if (stripParentheses) {
      result = _stripByOccurrence(result, _parentheses, bracketStripOccurrence);
    }
    if (stripSquareBrackets) {
      result = _stripByOccurrence(
        result,
        _squareBrackets,
        bracketStripOccurrence,
      );
    }
    if (stripCurlyBrackets) {
      result = _stripByOccurrence(
        result,
        _curlyBrackets,
        bracketStripOccurrence,
      );
    }

    if (replaceFullStop) result = result.replaceAll('.', ' ');
    if (replaceComma) result = result.replaceAll(',', ' ');
    if (replaceUnderscore) result = result.replaceAll('_', ' ');
    if (replacePlus) result = result.replaceAll('+', ' ');
    if (replaceMinus) result = result.replaceAll('-', ' ');
    if (replacePipe) result = result.replaceAll('|', ' ');

    if (standardizeWhitespace) {
      result = result.replaceAll(_whitespace, ' ');
    }
    if (trimSpaces) {
      result = result.trim();
    }

    return result + ext;
  }

  String _stripByOccurrence(
    String input,
    RegExp pattern,
    Occurrence occurrence,
  ) {
    return switch (occurrence) {
      Occurrence.all => input.replaceAll(pattern, ''),
      Occurrence.first => input.replaceFirst(pattern, ''),
      Occurrence.last => _replaceLast(input, pattern),
    };
  }

  String _replaceLast(String input, RegExp pattern) {
    final matches = pattern.allMatches(input).toList();
    if (matches.isEmpty) return input;
    final match = matches.last;
    return '${input.substring(0, match.start)}${input.substring(match.end)}';
  }

  @override
  Map<String, dynamic> toJson() => {
    r'$type': 'cleanUp',
    'stripParentheses': stripParentheses,
    'stripSquareBrackets': stripSquareBrackets,
    'stripCurlyBrackets': stripCurlyBrackets,
    'bracketStripOccurrence': bracketStripOccurrence.name,
    'replaceFullStop': replaceFullStop,
    'replaceComma': replaceComma,
    'replaceUnderscore': replaceUnderscore,
    'replacePlus': replacePlus,
    'replaceMinus': replaceMinus,
    'replacePipe': replacePipe,
    'trimSpaces': trimSpaces,
    'standardizeWhitespace': standardizeWhitespace,
    'skipExtension': skipExtension,
  };

  factory CleanUpRule.fromJson(Map<String, dynamic> json) => CleanUpRule(
    stripParentheses: json['stripParentheses'] as bool? ?? false,
    stripSquareBrackets: json['stripSquareBrackets'] as bool? ?? false,
    stripCurlyBrackets: json['stripCurlyBrackets'] as bool? ?? false,
    bracketStripOccurrence:
        Occurrence.values.asNameMap()[json['bracketStripOccurrence']
            as String?] ??
        Occurrence.last,
    replaceFullStop: json['replaceFullStop'] as bool? ?? false,
    replaceComma: json['replaceComma'] as bool? ?? false,
    replaceUnderscore: json['replaceUnderscore'] as bool? ?? false,
    replacePlus: json['replacePlus'] as bool? ?? false,
    replaceMinus: json['replaceMinus'] as bool? ?? false,
    replacePipe: json['replacePipe'] as bool? ?? false,
    trimSpaces: json['trimSpaces'] as bool? ?? true,
    standardizeWhitespace: json['standardizeWhitespace'] as bool? ?? false,
    skipExtension: json['skipExtension'] as bool? ?? true,
  );
}

class ChangeCaseRule extends Rule {
  final ChangeCase changeCase;
  final bool skipExtension;

  const ChangeCaseRule({
    this.changeCase = ChangeCase.capitalizeWords,
    this.skipExtension = true,
  });

  /// A word is a run of letters, digits and apostrophes, so names split on
  /// spaces, `_`, `-`, `.`, brackets and the like, while "don't" stays one
  /// word.
  static final _word = RegExp(r"[\p{L}\p{N}']+", unicode: true);

  @override
  IconData get icon => Icons.text_format;

  @override
  String get label => "Change Case";

  @override
  String apply(String filename) {
    final (:name, :ext) = _splitNameAndExt(
      filename,
      skipExtension: skipExtension,
    );

    switch (changeCase) {
      case ChangeCase.capitalizeWords:
        return name.replaceAllMapped(_word, (m) {
              final w = m[0]!;
              return w[0].toUpperCase() + w.substring(1).toLowerCase();
            }) +
            ext;
      case ChangeCase.lowerCase:
        return name.toLowerCase() + ext;
      case ChangeCase.upperCase:
        return name.toUpperCase() + ext;
      case ChangeCase.invertCase:
        return name
                .split('')
                .map((c) {
                  final lower = c.toLowerCase();
                  final upper = c.toUpperCase();
                  if (c == lower) return upper;
                  if (c == upper) return lower;
                  return c;
                })
                .join('') +
            ext;
      case ChangeCase.firstLetter:
        if (name.isEmpty) return filename;
        return name[0].toUpperCase() + name.substring(1) + ext;
    }
  }

  @override
  Map<String, dynamic> toJson() => {
    r'$type': 'changeCase',
    'changeCase': changeCase.name,
    'skipExtension': skipExtension,
  };

  factory ChangeCaseRule.fromJson(Map<String, dynamic> json) => ChangeCaseRule(
    changeCase: ChangeCase.values.byName(
      json['changeCase'] as String? ?? 'capitalizeWords',
    ),
    skipExtension: json['skipExtension'] as bool? ?? true,
  );
}

class RegexRule extends Rule {
  final String expression;
  final String replace;
  final bool replaceAll;
  final bool caseSensitive;
  final bool skipExtension;

  const RegexRule({
    this.expression = '',
    this.replace = '',
    this.replaceAll = false,
    this.caseSensitive = true,
    this.skipExtension = true,
  });

  bool get isExpressionValid {
    if (expression.isEmpty) return true;
    try {
      RegExp(expression, caseSensitive: caseSensitive);
      return true;
    } on FormatException {
      return false;
    }
  }

  @override
  IconData get icon => Icons.manage_search;

  @override
  String get label => "Regex";

  @override
  String apply(String filename) {
    if (expression.isEmpty) return filename;

    final (:name, :ext) = _splitNameAndExt(
      filename,
      skipExtension: skipExtension,
    );

    final pattern = RegExp(expression, caseSensitive: caseSensitive);

    if (replaceAll) {
      return name.replaceAllMapped(pattern, _expand) + ext;
    }
    return name.replaceFirstMapped(pattern, _expand) + ext;
  }

  static final _groupReference = RegExp(r'\$(\$|\d+|\{(\w+)\})');

  /// Builds the replacement for [match], where `$1`, `$2`, … insert numbered
  /// groups, `${name}` inserts a named group, `$0` the whole match and `$$`
  /// a literal `$`. References to groups that don't exist are kept as typed.
  String _expand(Match match) {
    return replace.replaceAllMapped(_groupReference, (ref) {
      final token = ref[1]!;
      if (token == r'$') return r'$';

      final name = ref[2];
      if (name != null) {
        final regexMatch = match as RegExpMatch;
        return regexMatch.groupNames.contains(name)
            ? regexMatch.namedGroup(name) ?? ''
            : ref[0]!;
      }

      final index = int.parse(token);
      return index <= match.groupCount ? match.group(index) ?? '' : ref[0]!;
    });
  }

  @override
  Map<String, dynamic> toJson() => {
    r'$type': 'regex',
    'expression': expression,
    'replace': replace,
    'replaceAll': replaceAll,
    'caseSensitive': caseSensitive,
    'skipExtension': skipExtension,
  };

  factory RegexRule.fromJson(Map<String, dynamic> json) => RegexRule(
    expression: json['expression'] as String? ?? '',
    replace: json['replace'] as String? ?? '',
    replaceAll: json['replaceAll'] as bool? ?? false,
    caseSensitive: json['caseSensitive'] as bool? ?? true,
    skipExtension: json['skipExtension'] as bool? ?? true,
  );
}

class SerializeRule extends Rule {
  final int indexStart;
  final int step;
  final int padWithZeros;
  final int repeat;
  final bool skipExtension;
  final InsertPosition insertWhere;
  final int positionIndex;
  int? _current;
  int _repeatCounter = 0;

  SerializeRule({
    this.indexStart = 1,
    this.step = 1,
    this.padWithZeros = 0,
    this.repeat = 1,
    this.skipExtension = true,
    this.insertWhere = InsertPosition.prefix,
    this.positionIndex = 1,
  });

  @override
  void reset() {
    _current = null;
    _repeatCounter = 0;
  }

  String _nextValue() {
    if (_current == null) {
      _current = indexStart;
      _repeatCounter = 1;
    } else {
      _repeatCounter++;
      if (_repeatCounter > repeat) {
        _current = _current! + step;
        _repeatCounter = 1;
      }
    }
    return _current!.toString().padLeft(padWithZeros, '0');
  }

  @override
  IconData get icon => Icons.format_list_numbered;

  @override
  String get label => "Serialize";

  @override
  String apply(String filename) {
    final (:name, :ext) = _splitNameAndExt(
      filename,
      skipExtension: skipExtension,
    );
    final serial = _nextValue();

    switch (insertWhere) {
      case InsertPosition.prefix:
        return serial + name + ext;
      case InsertPosition.suffix:
        return name + serial + ext;
      case InsertPosition.position:
        final index = Rule._charIndex(name, positionIndex - 1);
        return name.substring(0, index) + serial + name.substring(index) + ext;
    }
  }

  @override
  Map<String, dynamic> toJson() => {
    r'$type': 'serialize',
    'indexStart': indexStart,
    'step': step,
    'padWithZeros': padWithZeros,
    'repeat': repeat,
    'skipExtension': skipExtension,
    'insertWhere': insertWhere.name,
    'positionIndex': positionIndex,
  };

  factory SerializeRule.fromJson(Map<String, dynamic> json) => SerializeRule(
    indexStart: json['indexStart'] as int? ?? 1,
    step: json['step'] as int? ?? 1,
    padWithZeros: json['padWithZeros'] as int? ?? 0,
    repeat: json['repeat'] as int? ?? 1,
    skipExtension: json['skipExtension'] as bool? ?? true,
    insertWhere: InsertPosition.values.byName(
      json['insertWhere'] as String? ?? 'prefix',
    ),
    positionIndex: json['positionIndex'] as int? ?? 1,
  );
}
