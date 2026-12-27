/// The characters an approval card shows by their code point, since a
/// client draws nothing for them, or reorders the text around them.
library;

/// Each range of characters, first and last, that a reader can't see: every
/// control and format character but tab and line feed, the line and
/// paragraph separators, and the letters and symbols drawn as nothing.
///
/// Written out, never worked out from the SDK's Unicode tables: they are
/// part of the approval card's shape, whose name is the hash of its JSON,
/// so a new SDK must not change what was signed off.
const hiddenCharacterRanges = [
  (0x0000, 0x0008),
  (0x000B, 0x001F),
  (0x007F, 0x009F),
  (0x00AD, 0x00AD),
  (0x034F, 0x034F),
  (0x0600, 0x0605),
  (0x061C, 0x061C),
  (0x06DD, 0x06DD),
  (0x070F, 0x070F),
  (0x0890, 0x0891),
  (0x08E2, 0x08E2),
  (0x115F, 0x1160),
  (0x17B4, 0x17B5),
  (0x180E, 0x180E),
  (0x200B, 0x200F),
  (0x2028, 0x202E),
  (0x2060, 0x206F),
  (0x2800, 0x2800),
  (0x3164, 0x3164),
  (0xFEFF, 0xFEFF),
  (0xFFA0, 0xFFA0),
  (0xFFF9, 0xFFFB),
  (0x110BD, 0x110BD),
  (0x110CD, 0x110CD),
  (0x13430, 0x1343F),
  (0x1BCA0, 0x1BCA3),
  (0x1D173, 0x1D17A),
  (0xE0001, 0xE0001),
  (0xE0020, 0xE007F),
];

/// Each hidden character and what is shown for it, such as `⟨U+202E⟩`.
final Map<String, String> shownHiddenCharacters = {
  for (final (first, last) in hiddenCharacterRanges)
    for (var rune = first; rune <= last; rune++)
      String.fromCharCode(rune):
          '⟨U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}⟩',
};
