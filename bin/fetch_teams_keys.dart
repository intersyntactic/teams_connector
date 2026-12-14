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
/// Exits 0 once the file is replaced whole. On any failure (a fetch, a
/// malformed key, a set with no key for Teams, the write) it exits 1 and
/// leaves the old file as it was; the relays refuse keys more than 24 hours
/// old, so a run that fails is retried by the next.
library;

import 'dart:convert';
import 'dart:io';

import 'package:is_teams_module/is_teams_module.dart';
import 'package:is_teams_module/src/replace_file_whole.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1 || !args.single.startsWith('/')) {
    stderr.writeln('usage: fetch_teams_keys <absolute path to write>');
    exit(64);
  }
  final path = args.single;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final contents = botFrameworkKeysFileContents(
      jwks: await fetchBotFrameworkKeySet((url) => _get(client, url)),
      fetchedAt: DateTime.now(),
    );
    replaceFileWhole(path, jsonEncode(contents));
    stdout.writeln(
      'wrote ${contents.objects('keys').length} Teams keys to $path',
    );
  } on Exception catch (e) {
    stderr.writeln('fetch_teams_keys: $e; $path is left as it was');
    exitCode = 1;
  } finally {
    client.close(force: true);
  }
}

Future<String> _get(HttpClient client, Uri url) async {
  final req = await client.getUrl(url);
  final res = await req.close().timeout(const Duration(seconds: 10));
  final body = await res
      .transform(utf8.decoder)
      .join()
      .timeout(const Duration(seconds: 10));
  if (res.statusCode != HttpStatus.ok) {
    throw HttpException('GET $url: ${res.statusCode}', uri: url);
  }
  return body;
}
