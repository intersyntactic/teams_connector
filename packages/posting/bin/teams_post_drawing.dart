/// Teams' post drawing.
///
///     teams-post-drawing answer-requests
///     teams-post-drawing layout <layout> <address>
///
/// `answer-requests` is the program a service runs: it answers each of the
/// flight director's Teams drawing requests in the logbook, and never returns
/// while the logbook is there. It holds no bot secret and opens nothing but
/// the logbook's two sockets, absolute paths, both required:
///
///     LOGBOOK_READ_SOCKET, LOGBOOK_WRITE_SOCKET
///
/// The sender table must let its user read `drawing-request.teams`, and read
/// and write `answer-to-drawing-request.teams`.
///
/// `layout` prints a layout's JSON, as an agency's rules hold it for
/// sign-off: one of [TeamsLayout]'s, by name, for conversations under the Bot
/// Connector address the agency allows, such as
/// `https://smba.trafficmanager.net/au/`.
///
/// Exit: 0 printed; 64 usage. `answer-requests` exits 78 when starting it
/// again would stop it the same way (a socket not set, or the sender table
/// refusing it), and 1 when it should be started again. On a nonzero exit
/// nothing is printed on stdout.
library;

import 'dart:convert';
import 'dart:io';

import 'package:is_post_drawing_loop/is_post_drawing_loop.dart'
    show runPostDrawingLoop;
import 'package:is_teams_posting/is_teams_posting.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';

final usage =
    'usage: teams-post-drawing answer-requests\n'
    '       teams-post-drawing layout <layout> <address>\n'
    'layouts: ${[for (final l in TeamsLayout.values) l.wire].join(', ')}\n'
    'address: on the Bot Connector, ending in /, such as '
    'https://smba.trafficmanager.net/au/';

// exit(), not exitCode: with that alone the program would run on, drawing
// nothing, while anything it opened is still open.
Future<void> main(List<String> args) async {
  final code = await run(
    args,
    environment: Platform.environment,
    out: stdout,
    err: stderr,
  );
  await stdout.flush();
  await stderr.flush();
  exit(code);
}

/// The program, with its environment and streams given.
Future<int> run(
  List<String> args, {
  required Map<String, String> environment,
  required StringSink out,
  required StringSink err,
}) async {
  switch (args) {
    case ['answer-requests']:
      return runPostDrawingLoop(
        program: 'teams-post-drawing',
        platform: teamsPlatform,
        draw: answerTo,
        environment: environment,
        log: err.writeln,
      );
    case ['layout', final name, final text]:
      final layout = TeamsLayout.named(name);
      final address = TeamsBotConnectorAddress.parse(text);
      if (layout == null || address == null) {
        err.writeln(usage);
        return 64;
      }
      out.writeln(jsonEncode(layout.under(address).toJson()));
      return 0;
    default:
      err.writeln(usage);
      return 64;
  }
}
