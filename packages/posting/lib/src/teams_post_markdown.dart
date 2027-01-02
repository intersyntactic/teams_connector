/// A post's markdown read as blocks, each drawn as the Adaptive Card
/// element Teams renders it with.
///
/// A card's TextBlock renders only bold, italic, lists and links; Teams
/// shows headings, fenced code, tables and block quotes in it as raw text.
/// So those four are taken out of the post and drawn as elements of their
/// own, and everything else stays TextBlock markdown, as the model wrote it.
library;

import 'dart:convert';

import 'package:is_teams_vocabulary/is_teams_vocabulary.dart'
    show TeamsCodeLanguage;

import 'fitting_runs.dart';

/// One block of a post, in the order the post has them.
sealed class PostMarkdownBlock {
  const PostMarkdownBlock();

  /// The card element that draws this block.
  Map<String, Object?> get cardElement;

  /// This block cut into blocks of its own kind that each [fits], in order,
  /// each made only when it is asked for. Text is cut as
  /// [splitTextToFitLazily] cuts it.
  Iterable<PostMarkdownBlock> splitToFit(
    bool Function(PostMarkdownBlock piece) fits,
  );
}

/// Text TextBlock markdown renders: paragraphs, lists, bold, italic, links.
final class ProseBlock extends PostMarkdownBlock {
  const ProseBlock(this.text);

  final String text;

  @override
  Map<String, Object?> get cardElement => _textBlock(text);

  @override
  Iterable<PostMarkdownBlock> splitToFit(
    bool Function(PostMarkdownBlock piece) fits,
  ) => splitTextToFitLazily(
    text,
    (s) => fits(ProseBlock(s)),
  ).map(ProseBlock.new);
}

/// A `#` heading, drawn larger and bold by its [level], 1 to 6.
final class HeadingBlock extends PostMarkdownBlock {
  const HeadingBlock(this.level, this.text);

  final int level;
  final String text;

  @override
  Map<String, Object?> get cardElement => {
    ..._textBlock(text),
    'weight': 'Bolder',
    'size': switch (level) {
      1 => 'Large',
      2 => 'Medium',
      _ => 'Default',
    },
  };

  @override
  Iterable<PostMarkdownBlock> splitToFit(
    bool Function(PostMarkdownBlock piece) fits,
  ) => splitTextToFitLazily(
    text,
    (s) => fits(HeadingBlock(level, s)),
  ).map((part) => HeadingBlock(level, part));
}

/// A fenced code block, drawn as Teams' CodeBlock, which Teams desktop and
/// iOS both draw. A client without CodeBlock draws the fallback: the same
/// code in a monospace TextRun, which reads no markdown.
final class FencedCodeBlock extends PostMarkdownBlock {
  const FencedCodeBlock(this.code, this.language);

  final String code;
  final TeamsCodeLanguage language;

  @override
  Map<String, Object?> get cardElement => {
    'type': 'CodeBlock',
    'codeSnippet': code,
    'language': language.asSent,
    'fallback': {
      'type': 'RichTextBlock',
      'inlines': [
        {'type': 'TextRun', 'text': code, 'fontType': 'Monospace'},
      ],
    },
  };

  /// Cut between lines, blank ones kept, so the pieces joined with `\n`
  /// are the code again. A line too long for a message alone is cut
  /// between characters, and shows as broken across blocks.
  @override
  Iterable<PostMarkdownBlock> splitToFit(
    bool Function(PostMarkdownBlock piece) fits,
  ) sync* {
    bool codeFits(String code) => fits(FencedCodeBlock(code, language));
    final lines = code.split('\n');
    String joined(int from, int end) => lines.sublist(from, end).join('\n');
    var start = 0;
    while (start < lines.length) {
      final from = start;
      if (!codeFits(lines[from])) {
        for (final part in splitTextToFitLazily(lines[from], codeFits)) {
          yield FencedCodeBlock(part, language);
        }
        start++;
        continue;
      }
      final end = endOfLongestRunThatFits(
        from,
        (end) => end <= lines.length && codeFits(joined(from, end)),
      );
      yield FencedCodeBlock(joined(from, end), language);
      start = end;
    }
  }
}

/// A table: its [header] row first, then [rows], each row's cells cut or
/// padded to the header's. Each cell is TextBlock markdown, and each row
/// keeps the line it was written as. A client without tables draws
/// [source], those lines as the model wrote them.
final class TableBlock extends PostMarkdownBlock {
  const TableBlock(this.header, this.delimiterLine, this.rows);

  final TableRowAsWritten header;

  /// The `| --- | :-: |` line under the header, as written.
  final String delimiterLine;

  final List<TableRowAsWritten> rows;

  /// The table as the model wrote it, line for line.
  String get source =>
      [header.line, delimiterLine, for (final row in rows) row.line].join('\n');

  @override
  Map<String, Object?> get cardElement => {
    'type': 'Table',
    'columns': [
      for (final _ in header.cells) {'width': 1},
    ],
    'firstRowAsHeaders': true,
    'showGridLines': true,
    'rows': [
      for (final row in [header, ...rows])
        {
          'type': 'TableRow',
          'cells': [
            for (final cell in row.cells)
              {
                'type': 'TableCell',
                'items': [_textBlock(cell)],
              },
          ],
        },
    ],
    'fallback': _textBlock(source),
  };

  /// Its rows across tables that each [fits], each with the header. A table
  /// that can't keep that shape is drawn as its [source] instead, cut as
  /// prose: one with a row too big for any message, or a header that would
  /// fill more than a quarter of each, since every piece repeats it. Which of
  /// the two it is is settled for the whole table before the first piece.
  @override
  Iterable<PostMarkdownBlock> splitToFit(
    bool Function(PostMarkdownBlock piece) fits,
  ) sync* {
    TableBlock of(List<TableRowAsWritten> rows) =>
        TableBlock(header, delimiterLine, rows);
    // A row adds to a table the bytes it takes alone, whatever is beside it,
    // so when the heaviest fits, each does.
    TableRowAsWritten? heaviest;
    var most = 0;
    for (final row in rows) {
      final size = utf8.encode(jsonEncode([row.cells, row.line])).length;
      if (heaviest == null || size > most) (heaviest, most) = (row, size);
    }
    if (!fits(of([header, header, header])) || !fits(of([?heaviest]))) {
      yield* ProseBlock(source).splitToFit(fits);
      return;
    }
    if (rows.isEmpty) {
      yield of(const []);
      return;
    }
    var start = 0;
    while (start < rows.length) {
      final from = start;
      final end = endOfLongestRunThatFits(
        from,
        (end) => end <= rows.length && fits(of(rows.sublist(from, end))),
      );
      yield of(rows.sublist(from, end));
      start = end;
    }
  }
}

/// A table row: its [cells], and the [line] it was written as.
typedef TableRowAsWritten = ({List<String> cells, String line});

/// A `>` block quote, its [text] as TextBlock markdown in a shaded
/// container.
final class QuoteBlock extends PostMarkdownBlock {
  const QuoteBlock(this.text);

  final String text;

  @override
  Map<String, Object?> get cardElement => {
    'type': 'Container',
    'style': 'emphasis',
    'items': [_textBlock(text)],
  };

  @override
  Iterable<PostMarkdownBlock> splitToFit(
    bool Function(PostMarkdownBlock piece) fits,
  ) => splitTextToFitLazily(
    text,
    (s) => fits(QuoteBlock(s)),
  ).map(QuoteBlock.new);
}

/// [text] read as blocks, in order, a `\r\n` read as `\n`. Fenced code,
/// `#` headings, tables with a delimiter row and `>` quotes are blocks of
/// their own; every run of
/// other lines is prose, kept as written less its blank first and last
/// lines. Text with nothing in it but blank lines is one prose block of it
/// as it is.
List<PostMarkdownBlock> postMarkdownBlocks(String text) {
  final lines = text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  final blocks = <PostMarkdownBlock>[];
  final prose = <String>[];
  void endProse() {
    final kept = _trimBlankLines(prose);
    if (kept.isNotEmpty) blocks.add(ProseBlock(kept.join('\n')));
    prose.clear();
  }

  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    if (_fenceOpening.firstMatch(line) case final open?) {
      endProse();
      final indent = open.group(1)!.length;
      final fence = open.group(2)!;
      final closing = RegExp(
        '^ {0,3}${RegExp.escape(fence[0])}{${fence.length},}[ \\t]*\$',
      );
      final code = <String>[];
      i++;
      while (i < lines.length && !closing.hasMatch(lines[i])) {
        code.add(_unindent(lines[i], indent));
        i++;
      }
      i++; // Past the closing fence, or the end when the fence never closed.
      blocks.add(
        FencedCodeBlock(
          code.join('\n'),
          TeamsCodeLanguage.ofFence(open.group(3)!),
        ),
      );
      continue;
    }
    if (_heading.firstMatch(line) case final heading?) {
      endProse();
      final title = _withoutClosingHashes(heading.group(2) ?? '');
      blocks.add(HeadingBlock(heading.group(1)!.length, title.trim()));
      i++;
      continue;
    }
    if (i + 1 < lines.length && _isTableStart(line, lines[i + 1])) {
      endProse();
      final header = (cells: _cells(line), line: line);
      final delimiterLine = lines[i + 1];
      final written = <TableRowAsWritten>[];
      var dropsACell = false;
      var size = line.length + delimiterLine.length;
      i += 2;
      // As GitHub's markdown reads it: a table runs to a blank line or the
      // start of another block, a row with no pipe included.
      while (i < lines.length &&
          lines[i].trim().isNotEmpty &&
          !_startsBlock(lines[i])) {
        final cells = _cells(lines[i]);
        dropsACell |= cells.length > header.cells.length;
        written.add((cells: cells, line: lines[i]));
        size += lines[i].length;
        i++;
      }
      // Drawn as it was written where a row has more cells than the header,
      // since a card would lose the rest, or where most cells would be empty
      // ones added to short rows, which can take a thousand times the memory
      // the text does.
      final cellCount = header.cells.length * (written.length + 1);
      blocks.add(
        dropsACell || cellCount > size
            ? ProseBlock(
                [
                  line,
                  delimiterLine,
                  for (final row in written) row.line,
                ].join('\n'),
              )
            : TableBlock(header, delimiterLine, [
                for (final row in written)
                  (
                    cells: _fitRow(row.cells, header.cells.length),
                    line: row.line,
                  ),
              ]),
      );
      continue;
    }
    if (_quote.hasMatch(line)) {
      endProse();
      final quoted = <String>[];
      while (i < lines.length && _quote.firstMatch(lines[i]) != null) {
        quoted.add(_quote.firstMatch(lines[i])!.group(1)!);
        i++;
      }
      final kept = _trimBlankLines(quoted);
      if (kept.isNotEmpty) blocks.add(QuoteBlock(kept.join('\n')));
      continue;
    }
    prose.add(line);
    i++;
  }
  endProse();
  return blocks.isEmpty ? [ProseBlock(text)] : blocks;
}

// Each `.` takes every character, U+2028 and U+2029 included: where it stops at
// one, a match that can't end there is tried again from each space or tilde
// before it, which takes minutes on a long enough line.
final _fenceOpening = RegExp(
  r'^( {0,3})(`{3,}(?=[^`]*$)|~{3,})(.*)$',
  dotAll: true,
);
final _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*))?$', dotAll: true);
final _quote = RegExp(r'^ {0,3}> ?(.*)$', dotAll: true);
final _delimiterCell = RegExp(r'^:?-+:?$');
final _listItem = RegExp(r'^ {0,3}([-+*]|\d{1,9}[.)])([ \t]|$)');
final _thematicBreak = RegExp(r'^ {0,3}([-*_])([ \t]*\1){2,}[ \t]*$');

/// Whether [line] opens another block, which ends a table: a fence, a
/// heading, a quote, a list item or a horizontal rule.
bool _startsBlock(String line) =>
    _fenceOpening.hasMatch(line) ||
    _heading.hasMatch(line) ||
    _quote.hasMatch(line) ||
    _listItem.hasMatch(line) ||
    _thematicBreak.hasMatch(line);

/// Whether [line] is a table's header, which [next] is the delimiter row
/// of: as many cells, each dashes with an optional colon at either end.
bool _isTableStart(String line, String next) {
  // As GitHub's markdown reads it, the delimiter row has a pipe too, so a
  // `---` rule under a line ending in `|` is a rule, not a table.
  if (!line.contains('|') || !next.contains('|') || !next.contains('-')) {
    return false;
  }
  final delimiters = _cells(next);
  return delimiters.isNotEmpty &&
      delimiters.every(_delimiterCell.hasMatch) &&
      _cells(line).length == delimiters.length;
}

/// [line]'s cells: split at each `|` not escaped, less a leading and a
/// trailing one, each trimmed, `\|` read as `|`.
List<String> _cells(String line) {
  final body = line.trim();
  final cells = <String>[];
  final cell = StringBuffer();
  var endsAtPipe = false;
  var i = body.isNotEmpty && body.codeUnitAt(0) == _pipe ? 1 : 0;
  while (i < body.length) {
    final unit = body.codeUnitAt(i);
    // A backslash takes the character after it with it, so only a pipe
    // that no backslash took separates cells.
    if (unit == _backslash && i + 1 < body.length) {
      final next = body.codeUnitAt(i + 1);
      if (next == _pipe) {
        cell.writeCharCode(_pipe);
      } else {
        cell
          ..writeCharCode(unit)
          ..writeCharCode(next);
      }
      endsAtPipe = false;
      i += 2;
    } else if (unit == _pipe) {
      cells.add(cell.toString().trim());
      cell.clear();
      endsAtPipe = true;
      i++;
    } else {
      cell.writeCharCode(unit);
      endsAtPipe = false;
      i++;
    }
  }
  if (!endsAtPipe) cells.add(cell.toString().trim());
  return cells;
}

const _pipe = 0x7C, _backslash = 0x5C, _hash = 0x23, _space = 0x20;
const _tab = 0x09;

bool _isSpaceOrTab(int unit) => unit == _space || unit == _tab;

/// [title] without a closing run of `#`s that a space or tab comes before
/// and only spaces or tabs come after. A scan from the end, so it takes
/// time linear in the title however many spaces it holds.
String _withoutClosingHashes(String title) {
  var end = title.length;
  while (end > 0 && _isSpaceOrTab(title.codeUnitAt(end - 1))) {
    end--;
  }
  var start = end;
  while (start > 0 && title.codeUnitAt(start - 1) == _hash) {
    start--;
  }
  if (start == end || start == 0) return title;
  if (!_isSpaceOrTab(title.codeUnitAt(start - 1))) return title;
  return title.substring(0, start);
}

/// [row] cut or padded with empty cells to [width] cells.
List<String> _fitRow(List<String> row, int width) => [
  for (var c = 0; c < width; c++) c < row.length ? row[c] : '',
];

/// [line] less up to [indent] leading spaces.
String _unindent(String line, int indent) =>
    line.replaceFirst(RegExp('^ {0,$indent}'), '');

/// [lines] less the blank ones at the start and the end.
List<String> _trimBlankLines(List<String> lines) {
  var start = 0, end = lines.length;
  while (start < end && lines[start].trim().isEmpty) {
    start++;
  }
  while (end > start && lines[end - 1].trim().isEmpty) {
    end--;
  }
  return lines.sublist(start, end);
}

Map<String, Object?> _textBlock(String text) => {
  'type': 'TextBlock',
  'text': text,
  'wrap': true,
};
