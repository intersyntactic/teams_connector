/// A post's markdown read as blocks, each drawn as the Adaptive Card
/// element Teams renders it with.
///
/// A card's TextBlock renders only bold, italic, lists and links; Teams
/// shows headings, fenced code, tables and block quotes in it as raw text.
/// So those four are taken out of the post and drawn as elements of their
/// own, and everything else stays TextBlock markdown, as the model wrote it.
library;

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
  const TableBlock(
    this.header,
    this.delimiterLine,
    this.rows, {
    this.continued = false,
  });

  final TableRowAsWritten header;

  /// The `| --- | :-: |` line under the header, as written.
  final String delimiterLine;

  final List<TableRowAsWritten> rows;

  /// Whether this piece goes on from an earlier piece of the same table,
  /// so its rows don't follow the header in the post.
  final bool continued;

  /// The lines this piece was written as, in one run of the post: the
  /// header, the delimiter and the rows, or the rows alone when it is
  /// [continued].
  String get source => [
    if (!continued) ...[header.line, delimiterLine],
    for (final row in rows) row.line,
  ].join('\n');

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
  /// that can't keep that shape, a header or one row too big for any
  /// message, is drawn as its [source] instead, cut as prose. Which of the
  /// two it is is settled for the whole table before the first piece.
  @override
  Iterable<PostMarkdownBlock> splitToFit(
    bool Function(PostMarkdownBlock piece) fits,
  ) sync* {
    TableBlock of(List<TableRowAsWritten> rows, {bool continued = false}) =>
        TableBlock(header, delimiterLine, rows, continued: continued);
    // A continued piece weighs less than a first one, its fallback holding
    // no header, so a row that fits as a first piece fits anywhere.
    if (!fits(of(const [])) || rows.any((row) => !fits(of([row])))) {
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
      yield of(rows.sublist(from, end), continued: from > 0);
      start = end;
    }
  }
}

/// A table row: its [cells], and the [line] it was written as.
typedef TableRowAsWritten = ({List<String> cells, String line});

/// A `>` block quote, each of its [lines] as TextBlock markdown, in order,
/// in a shaded container: one TextBlock a line, since the `>` that starts
/// each line is left out of the text it holds. Never empty.
final class QuoteBlock extends PostMarkdownBlock {
  const QuoteBlock(this.lines);

  final List<String> lines;

  @override
  Map<String, Object?> get cardElement => {
    'type': 'Container',
    'style': 'emphasis',
    'items': [for (final line in lines) _textBlock(line)],
  };

  /// Cut between lines; a line too long for a message alone is cut as
  /// text, into quotes of one line each.
  @override
  Iterable<PostMarkdownBlock> splitToFit(
    bool Function(PostMarkdownBlock piece) fits,
  ) sync* {
    var start = 0;
    while (start < lines.length) {
      final from = start;
      if (!fits(QuoteBlock([lines[from]]))) {
        yield* splitTextToFitLazily(
          lines[from],
          (s) => fits(QuoteBlock([s])),
        ).map((part) => QuoteBlock([part]));
        start++;
        continue;
      }
      final end = endOfLongestRunThatFits(
        from,
        (end) =>
            end <= lines.length && fits(QuoteBlock(lines.sublist(from, end))),
      );
      yield QuoteBlock(lines.sublist(from, end));
      start = end;
    }
  }
}

/// [text] read as blocks, in order, a `\r\n` read as `\n`. Fenced code,
/// `#` headings, tables with a delimiter row and `>` quotes are blocks of
/// their own; every run of
/// other lines is prose, kept as written less its blank first and last
/// lines. Text with nothing in it but blank lines is one prose block of
/// it, its line ends read as `\n`.
///
/// Every text a block's card element holds is a run of [text] with its
/// line ends read as `\n`, the form a post's grant checks it against.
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
      final fence = open.group(2)!;
      final closing = RegExp(
        '^ {0,3}${RegExp.escape(fence[0])}{${fence.length},}[ \\t]*\$',
      );
      final code = <String>[];
      i++;
      while (i < lines.length && !closing.hasMatch(lines[i])) {
        code.add(lines[i]);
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
      final rows = <TableRowAsWritten>[];
      var dropsACell = false;
      i += 2;
      // As GitHub's markdown reads it: a table runs to a blank line or the
      // start of another block, a row with no pipe included.
      while (i < lines.length &&
          lines[i].trim().isNotEmpty &&
          !_startsBlock(lines[i])) {
        final cells = _cells(lines[i]);
        dropsACell |= cells.length > header.cells.length;
        rows.add((cells: _fitRow(cells, header.cells.length), line: lines[i]));
        i++;
      }
      final table = TableBlock(header, delimiterLine, rows);
      // Drawn as it was written where a card would show other text than the
      // model's: a cell holds a `|` only where it wrote `\|`, and a row
      // with more cells than the header would lose the rest.
      final escapesAPipe = [
        header,
        ...rows,
      ].any((row) => row.cells.any((cell) => cell.contains('|')));
      blocks.add(escapesAPipe || dropsACell ? ProseBlock(table.source) : table);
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
      if (kept.isNotEmpty) blocks.add(QuoteBlock(kept));
      continue;
    }
    prose.add(line);
    i++;
  }
  endProse();
  return blocks.isEmpty ? [ProseBlock(lines.join('\n'))] : blocks;
}

final _fenceOpening = RegExp(r'^( {0,3})(`{3,}(?=[^`]*$)|~{3,})(.*)$');
final _heading = RegExp(r'^ {0,3}(#{1,6})(?:[ \t]+(.*))?$');
final _quote = RegExp(r'^ {0,3}> ?(.*)$');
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
