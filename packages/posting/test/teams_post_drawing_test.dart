import 'dart:convert';

import 'package:is_model_vocabulary/is_model_vocabulary.dart' show ModelUsage;
import 'package:is_teams_posting/is_teams_posting.dart';
import 'package:test/test.dart';

List<String> _texts(List<Map<String, Object?>> body) => [
  for (final element in body) '${element['text']}',
];

int _bytes(List<Map<String, Object?>> body) =>
    utf8.encode(jsonEncode(body)).length;

void main() {
  const usage = ModelUsage(
    input: 1200,
    cacheRead: 150000,
    output: 900,
    cacheCreation: 800,
    contextWindow: 200000,
  );

  group('the body', () {
    test('is the text, then the footer', () {
      final [body] = teamsCardBodies(
        'hi',
        footer: contextFooter(usage),
        mostBytes: 4000,
      );
      expect(_texts(body), ['hi', 'context 152k of 200k (76%)']);
      expect(body.last['isSubtle'], isTrue);
    });

    test('has no footer without one', () {
      expect(_texts(teamsCardBodies('hi', mostBytes: 4000).single), ['hi']);
    });
  });

  group('the footer', () {
    test('rounds up, the count and the percentage', () {
      // 150,001 in context of 200,000 is 75.0005%: a warning reads 76.
      expect(
        contextFooter(
          const ModelUsage(
            input: 1,
            cacheRead: 150000,
            output: 0,
            contextWindow: 200000,
          ),
        ),
        'context 151k of 200k (76%)',
      );
    });

    test('counts what is in context, never the output', () {
      expect(
        contextFooter(
          const ModelUsage(input: 1000, cacheRead: 0, output: 999999),
        ),
        'context 1k',
      );
    });

    test('gives only the count when the window is not known', () {
      expect(
        contextFooter(const ModelUsage(input: 152000, cacheRead: 0, output: 0)),
        'context 152k',
      );
    });

    test('counts in thousands, then millions, rounded up', () {
      expect(tokenCount(0), '0k');
      expect(tokenCount(1), '1k');
      expect(tokenCount(999000), '999k');
      expect(tokenCount(999001), '1M');
      expect(tokenCount(1000000), '1M');
      expect(tokenCount(1000001), '1.1M');
      expect(tokenCount(2000000), '2M');
    });
  });

  group('a long reply', () {
    test('of 512 KB of one-character lines is drawn in a few seconds', () {
      final clock = Stopwatch()..start();
      final bodies = teamsCardBodies('a\n' * (256 << 10), mostBytes: 27000);
      expect(clock.elapsed, lessThan(const Duration(seconds: 10)));
      expect(bodies.length, greaterThan(10));
    });

    test('with a wide table of short rows takes little time or memory', () {
      // Padded to the header, 20 KB of this is millions of cells.
      final table = [
        '|${'a|' * 5000}',
        '|${'-|' * 5000}',
        for (var i = 0; i < 5000; i++) 'a',
      ].join('\n');
      final clock = Stopwatch()..start();
      final bodies = teamsCardBodies(table, mostBytes: 27000);
      expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
      expect(
        {for (final body in bodies) ...body.map((e) => e['type'])},
        {'TextBlock'},
      );
    });

    test('of 500 KB under a wide header is drawn in a few seconds, however '
        'wide', () {
      for (final width in [1000, 3000, 6000, 13500]) {
        final table = '|${'h' * width}|\n|-|\n${'a\n' * 250000}';
        final clock = Stopwatch()..start();
        final bodies = teamsCardBodies(table, mostBytes: 27000);
        expect(
          clock.elapsed,
          lessThan(const Duration(seconds: 8)),
          reason: '$width',
        );
        expect(bodies.every((body) => _bytes(body) <= 27000), isTrue);
      }
    });

    test('of 500 KB is drawn in a few seconds, whatever one line repeats and '
        'whichever line separator ends it', () {
      for (final separator in ['', '\u2028', '\u2029', '\u0085', '\v', '\f']) {
        for (final (start, repeated) in [
          ('#', ' '),
          ('#', '\t'),
          ('#', ' #'),
          ('', '#'),
          ('', '~'),
          ('', '`'),
          ('', '>'),
          ('', ' '),
          ('>', ' '),
          ('', '-'),
          ('', '- '),
          ('', '|'),
          ('', '|-'),
          ('', r'\'),
          ('a|b\n', '-'),
          ('a|b\n', '- '),
          ('a|b\n', '|-'),
        ]) {
          final text =
              '$start${repeated * (500000 ~/ repeated.length)}$separator';
          final clock = Stopwatch()..start();
          expect(teamsCardBodies(text, mostBytes: 27000), isNotEmpty);
          expect(
            clock.elapsed,
            lessThan(const Duration(seconds: 5)),
            reason: jsonEncode([start, repeated, separator]),
          );
        }
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('of 500 KB of table is drawn in a few seconds', () {
      for (final columns in [2, 10, 100]) {
        final row = '|${' x |' * columns}';
        final table = [
          row,
          '|${'-|' * columns}',
          for (var size = 0; size < 500000; size += row.length) row,
        ].join('\n');
        final clock = Stopwatch()..start();
        expect(teamsCardBodies(table, mostBytes: 27000), isNotEmpty);
        expect(
          clock.elapsed,
          lessThan(const Duration(seconds: 5)),
          reason: '$columns columns',
        );
      }
    });

    test('is split at blank lines, each part under the cap, the footer on the '
        'last only', () {
      final paragraphs = [for (var i = 0; i < 40; i++) 'p$i ${'x' * 400}'];
      final text = paragraphs.join('\n\n');
      final bodies = teamsCardBodies(
        text,
        footer: contextFooter(usage),
        mostBytes: 4000,
      );
      expect(bodies.length, greaterThan(1));
      for (final body in bodies) {
        expect(_bytes(body), lessThanOrEqualTo(4000));
      }
      for (final body in bodies.take(bodies.length - 1)) {
        expect(_texts(body), hasLength(1));
      }
      expect(_texts(bodies.last).skip(1), ['context 152k of 200k (76%)']);
      // Joined back at the blank lines it was cut at, it is the reply.
      expect([for (final b in bodies) _texts(b).first].join('\n\n'), text);
    });

    test('a paragraph too long alone is cut at its line breaks', () {
      final lines = [for (var i = 0; i < 30; i++) 'line $i ${'y' * 300}'];
      final text = lines.join('\n');
      final parts = splitToFit(text, (s) => s.length <= 2000);
      expect(parts.length, greaterThan(1));
      expect(parts.join('\n'), text);
      for (final p in parts) {
        expect(p.length, lessThanOrEqualTo(2000));
      }
    });

    test('a line too long alone is cut between characters, never inside '
        'one', () {
      // Each emoji is two UTF-16 units and four UTF-8 bytes.
      final text = '😀' * 1000;
      bool fits(String s) => utf8.encode(s).length <= 1001;
      final parts = splitToFit(text, fits);
      expect(parts.join(), text);
      for (final p in parts) {
        expect(fits(p), isTrue);
        // A cut inside a surrogate pair would not survive the round trip.
        expect(utf8.decode(utf8.encode(p)), p);
      }
      expect(parts.first.runes.length, 250);
    });

    test('a reply that fits is one part, even an empty one', () {
      expect(splitToFit('', (_) => true), ['']);
      expect(teamsCardBodies('', mostBytes: 4000), hasLength(1));
    });
  });
}
