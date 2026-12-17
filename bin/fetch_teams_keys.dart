/// Fetches the keys Microsoft signs Teams deliveries with and writes the
/// ones a Teams relay checks against to one file, then exits.
///
///   fetch_teams_keys /var/lib/intersyntactic-teams-keys/keys.json
///
/// Run once per machine on a timer: the keys are the channel's, the same
/// for every bot and tenant, so every Teams relay on the machine reads the
/// one file, and no relay makes an outbound request. Each run is a process
/// of its own, so the memory reading Microsoft's ~780 KB document takes is
/// handed back when it exits.
///
/// Exits 0 once the file is replaced whole, and 64 for a missing or
/// relative path. Any other way a run ends is non-zero and leaves the old
/// file as it was: 1 for a failure it expects (a fetch, a redirect, a
/// malformed Teams key, a set with no key for Teams, the write). The relays
/// refuse keys more than 24 hours old, so a run that fails is retried by
/// the next.
library;

import 'dart:io';

import 'package:is_teams_conversation_connector/src/fetch_teams_keys.dart';

Future<void> main(List<String> args) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final ended = await runFetchTeamsKeys(
      args,
      get: (url) => getBodyRefusingRedirects(client, url),
      now: DateTime.now,
      out: stdout.writeln,
      err: stderr.writeln,
    );
    exitCode = ended.code;
  } finally {
    client.close(force: true);
  }
}
