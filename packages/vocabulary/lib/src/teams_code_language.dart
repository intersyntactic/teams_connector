/// The languages a Teams CodeBlock highlights: the drawing names one for
/// each fence, and the post shape lists every one it may name.
library;

/// The languages Teams' CodeBlock highlights, as its docs spell them, and
/// [plainText] for any other. A fence's language names one by its usual
/// names; C++, C# and Visual Basic, whose sent spelling the docs leave
/// unclear, are drawn as plain text.
enum TeamsCodeLanguage {
  bash('Bash', ['bash', 'sh', 'shell', 'zsh', 'console']),
  c('C', ['c', 'h']),
  css('CSS', ['css']),
  dos('DOS', ['dos', 'bat', 'cmd', 'batch']),
  go('Go', ['go', 'golang']),
  graphQl('GraphQL', ['graphql', 'gql']),
  html('HTML', ['html', 'htm']),
  java('Java', ['java']),
  javaScript('JavaScript', ['javascript', 'js', 'jsx', 'mjs']),
  json('JSON', ['json', 'jsonc']),
  perl('Perl', ['perl', 'pl']),
  php('PHP', ['php']),
  powerShell('PowerShell', ['powershell', 'ps1', 'pwsh']),
  python('Python', ['python', 'py']),
  sql('SQL', ['sql']),
  typeScript('TypeScript', ['typescript', 'ts', 'tsx']),
  verilog('Verilog', ['verilog', 'v']),
  vhdl('VHDL', ['vhdl']),
  xml('XML', ['xml', 'svg']),
  plainText('PlainText', []);

  const TeamsCodeLanguage(this.asSent, this.fenceNames);

  /// As the card's `language` says it.
  final String asSent;

  /// The fence info words, lower case, that name this language.
  final List<String> fenceNames;

  /// The language a fence's info string names, or [plainText].
  static TeamsCodeLanguage ofFence(String info) {
    final word = info.trim().split(RegExp(r'\s+')).first.toLowerCase();
    for (final language in values) {
      if (language.fenceNames.contains(word)) return language;
    }
    return plainText;
  }
}
