/// Cutting a post into runs that fit a message, lazily: each run is made
/// only when it is asked for, so a post cut off after a few messages costs
/// about what those messages do, however long the rest.
library;

/// The end of the longest run of items that starts at [start] and [fitsUpTo]
/// accepts, as the index just past its last item. The first item is always
/// in the run, fitting or not, so a run is never empty. [fitsUpTo] is false
/// for a run reaching past the last item there is.
///
/// [fitsUpTo] must hold for every shorter run whenever it holds for a
/// longer one from the same start, as a card's size does when it holds more
/// text. Then this ends a run exactly where adding one item at a time and
/// stopping at the first that doesn't fit would. It tries runs twice as
/// long each time until one doesn't fit, then halves the gap, so it calls
/// [fitsUpTo] about twice the logarithm of the run's length times, each on
/// a run at most twice the length of the one it returns.
int endOfLongestRunThatFits(int start, bool Function(int end) fitsUpTo) {
  var fitting = start + 1;
  var step = 1;
  int notFitting;
  while (true) {
    final end = fitting + step;
    if (!fitsUpTo(end)) {
      notFitting = end;
      break;
    }
    fitting = end;
    step *= 2;
  }
  while (notFitting - fitting > 1) {
    final end = (fitting + notFitting) ~/ 2;
    if (fitsUpTo(end)) {
      fitting = end;
    } else {
      notFitting = end;
    }
  }
  return fitting;
}

/// [text] in parts that each [fits], in order, made as they are asked for,
/// which joined back with what was cut between them give [text] again. Cut
/// at a blank line where one does, else at a line break, else between
/// characters, never inside one. One part when [text] fits whole, empty or
/// not. Throws an [ArgumentError] on reaching a part that would have to be
/// less than one character.
Iterable<String> splitTextToFitLazily(
  String text,
  bool Function(String part) fits,
) sync* {
  if (fits(text)) {
    yield text;
    return;
  }
  for (final paragraph in _runs(text.split('\n\n'), '\n\n', fits)) {
    if (fits(paragraph)) {
      yield paragraph;
      continue;
    }
    for (final line in _runs(paragraph.split('\n'), '\n', fits)) {
      if (fits(line)) {
        yield line;
      } else {
        yield* _byCharacters(line, fits);
      }
    }
  }
}

/// [pieces] joined by [separator] into as few runs as [fits] allows. A
/// piece too big on its own is its own run, left for the caller to cut.
Iterable<String> _runs(
  List<String> pieces,
  String separator,
  bool Function(String) fits,
) sync* {
  String joined(int from, int end) => pieces.sublist(from, end).join(separator);
  var start = 0;
  while (start < pieces.length) {
    final from = start;
    final end = endOfLongestRunThatFits(
      from,
      (end) => end <= pieces.length && fits(joined(from, end)),
    );
    yield joined(from, end);
    start = end;
  }
}

/// [line] cut between characters into the longest runs that [fits]. A
/// character is a Unicode code point, so no cut lands inside one.
Iterable<String> _byCharacters(String line, bool Function(String) fits) sync* {
  final characters = line.runes.toList();
  String joined(int from, int end) =>
      String.fromCharCodes(characters, from, end);
  var start = 0;
  while (start < characters.length) {
    final from = start;
    final end = endOfLongestRunThatFits(
      from,
      (end) => end <= characters.length && fits(joined(from, end)),
    );
    final run = joined(from, end);
    if (!fits(run)) {
      throw ArgumentError.value(
        run,
        'fits',
        'refuses even one character, so nothing can be cut to fit it',
      );
    }
    yield run;
    start = end;
  }
}
