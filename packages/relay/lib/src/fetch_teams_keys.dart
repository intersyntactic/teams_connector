/// One run of the key fetcher, `bin/fetch_teams_keys.dart`: what it does
/// with its arguments, Microsoft's answers and the clock, kept apart from
/// the process so it can be tested.
library;

import 'dart:convert';
import 'dart:io';

import 'bot_framework_keys_file.dart';
import 'replace_file_whole.dart';

/// How a run ends, as the process's exit code.
enum FetchTeamsKeysExit {
  wroteTheFile(0),
  failedFileLeftAsItWas(1),
  usage(64);

  const FetchTeamsKeysExit(this.code);

  final int code;
}

/// Fetches Microsoft's keys with [get] and writes the Teams ones to the
/// path in [args], its one argument, stamped with [now].
///
/// Any failure to fetch, read or write leaves the file as it was. [out]
/// and [err] take one line each.
Future<FetchTeamsKeysExit> runFetchTeamsKeys(
  List<String> args, {
  required Future<String> Function(Uri url) get,
  required DateTime Function() now,
  required void Function(String line) out,
  required void Function(String line) err,
}) async {
  final path = args.length == 1
      ? BotFrameworkKeysFilePath.parse(args.single)
      : null;
  if (path == null) {
    err('usage: fetch_teams_keys <absolute path to write>');
    return FetchTeamsKeysExit.usage;
  }
  try {
    final contents = botFrameworkKeysFileContents(
      jwks: await fetchBotFrameworkKeySet(get),
      fetchedAt: now(),
    );
    replaceFileWhole(path.path, jsonEncode(contents));
    out('wrote ${contents.objects('keys').length} Teams keys to $path');
    return FetchTeamsKeysExit.wroteTheFile;
  } on Exception catch (e) {
    err('fetch_teams_keys: $e; $path is left as it was');
    return FetchTeamsKeysExit.failedFileLeftAsItWas;
  }
}

/// The body of [url] as text, from a 200 answered directly. A redirect is
/// refused, not followed, so the only URLs read are the ones checked.
Future<String> getBodyRefusingRedirects(HttpClient client, Uri url) async {
  final req = await client.getUrl(url);
  req.followRedirects = false;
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
