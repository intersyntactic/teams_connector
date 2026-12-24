/// One post drawn for Teams, its cards addressed and signed as the requests
/// that would post them, for the loop to propose to the airlock. It sends
/// and proposes nothing itself.
///
///     teams-post-drawing \
///         --post-endpoint '{"origin":"https://smba.trafficmanager.net",
///                     "pathPrefix":"/amer/v3/conversations/<id>/"}' \
///         --account cam-teams --trajectory <64 hex> \
///         [--turn 2 --step 6] [--context-tokens 152000] \
///         [--context-window 200000]
///
/// reads the post's text, UTF-8, on stdin, and prints the requests as one
/// JSON array of is_web_request_vocabulary's encodeProposedRequest, in
/// posting order, on stdout.
/// The requests are [TeamsPostRequests]' with the account set, as the
/// airlock will set it once it sends posts itself; until then this
/// program is how a Teams post goes out.
/// The post endpoint is the AddressPrefix the logbook recorded
/// it for the conversation, passed as it is; nothing here works it out
/// again or reaches the network. The footer says the turn, the step and how
/// full the model's context is, each when given: `--turn` and `--step`
/// count from 0, and the footer counts from 1, so `--turn 2 --step 6` shows
/// `3.7`: the turn, then the model call's place within it. `--turn` without
/// `--step` is a loop from before steps
/// had a name, whose `--turn` carries the step; its footer reads
/// `turn <N>` as it always has. The trajectory is the one the post
/// is in, a TrajectoryId in hex: the post's "Close trajectory" closes
/// that one, wherever and whenever it is pressed.
///
/// Exit: 0 printed, at least one request; 64 usage; 65 the text on stdin was
/// not usable. On a nonzero exit nothing is printed on stdout.
library;

import 'dart:convert';
import 'dart:io';

import 'package:checked_json/checked_json.dart' show JsonValue;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show PostContent, PostText, PostsUnderWebAddress;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show TrajectoryId;
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_teams_posting/is_teams_posting.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart'
    show AddressPrefix, decodeAddressPrefix;
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart'
    show
        BodyToKeep,
        BuiltFile,
        ProposedRequest,
        TextRequestBody,
        encodeProposedRequest;

const usage =
    'usage: teams-post-drawing --post-endpoint JSON --account NAME '
    '--trajectory HEX [--turn N --step N] [--context-tokens N] '
    '[--context-window N] < text';

Future<void> main(List<String> args) async =>
    exit(await run(args, input: stdin, out: stdout, err: stderr));

/// The program, with its streams given, so a test can stand in for them.
Future<int> run(
  List<String> args, {
  required Stream<List<int>> input,
  required StringSink out,
  required StringSink err,
}) async {
  final options = <String, String>{};
  const known = {
    '--post-endpoint',
    '--account',
    '--trajectory',
    '--turn',
    '--step',
    '--context-tokens',
    '--context-window',
  };
  for (var i = 0; i < args.length; i += 2) {
    // wire-ok: command-line flags, read once here.
    if (!known.contains(args[i]) || i + 1 >= args.length) {
      err.writeln(
        'teams-post-drawing: unknown or valueless ${args[i]}\n$usage',
      );
      return 64;
    }
    if (options.containsKey(args[i])) {
      err.writeln('teams-post-drawing: ${args[i]} given twice\n$usage');
      return 64;
    }
    options[args[i]] = args[i + 1];
  }
  final AddressPrefix postEndpoint;
  try {
    postEndpoint = decodeAddressPrefix(
      JsonValue.decode(options['--post-endpoint'] ?? ''),
    );
  } on FormatException catch (e) {
    err.writeln('teams-post-drawing: --post-endpoint: ${e.message}\n$usage');
    return 64;
  }
  final account = Account.parse(options['--account'] ?? '');
  if (account == null) {
    err.writeln(
      'teams-post-drawing: --account is needed and must parse\n$usage',
    );
    return 64;
  }
  final trajectory = TrajectoryId.parse(options['--trajectory'] ?? '');
  if (trajectory == null) {
    err.writeln(
      'teams-post-drawing: --trajectory is needed, a TrajectoryId in lower-case '
      'hex\n$usage',
    );
    return 64;
  }
  int? count(String flag) => switch (options[flag]) {
    null => null,
    final s => int.tryParse(s) ?? -1,
  };
  final turn = count('--turn');
  final step = count('--step');
  final contextTokens = count('--context-tokens');
  final contextWindow = count('--context-window');
  if ([
    turn,
    step,
    contextTokens,
    contextWindow,
  ].any((n) => n != null && n < 0)) {
    err.writeln('teams-post-drawing: a count is not a whole number\n$usage');
    return 64;
  }
  // Without --step, --turn is an older loop's step, shown as it always was.
  final (shownTurn, shownStep) = step == null
      ? (turn, null)
      : (turn == null ? null : turn + 1, step + 1);

  final String text;
  try {
    text = await input.transform(const Utf8Decoder()).join();
  } on FormatException {
    err.writeln('teams-post-drawing: stdin is not UTF-8');
    return 65;
  }
  final postText = PostText.parse(text);
  if (postText == null) {
    err.writeln('teams-post-drawing: stdin is blank or holds a noncharacter');
    return 65;
  }
  final footer = postFooter(
    turn: shownTurn,
    step: shownStep,
    contextTokens: contextTokens,
    contextWindow: contextWindow,
  );

  final requests = [
    for (final r in const TeamsPostRequests().draw(
      PostsUnderWebAddress(postEndpoint),
      trajectory,
      PostContent(
        text: postText,
        footer: footer == null ? null : PostText.parse(footer),
      ),
    ))
      // As this program has always printed them: signed, keeping no body.
      ProposedRequest.change(
        r.origin,
        method:
            r.method.changing ??
            (throw StateError('a post request is a ${r.method}')),
        path: r.path,
        account: account,
        // Teams' post requests are drawn as text; anything else is a bug.
        body: switch (r.body) {
          final TextRequestBody text => text,
          BuiltFile() ||
          null => throw StateError('a post request without a text body'),
        },
        keep: BodyToKeep.none,
      ),
  ];
  out.write(jsonEncode([for (final r in requests) encodeProposedRequest(r)]));
  return 0;
}
