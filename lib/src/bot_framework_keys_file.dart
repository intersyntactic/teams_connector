/// The file of Bot Framework keys that one fetcher per machine writes and
/// every Teams relay on the machine reads, so a relay makes no outbound
/// request at all.
///
/// The keys are Microsoft's channel keys, the same for every bot and every
/// tenant: which bot a delivery is for is the token's audience, never the
/// key. So one file serves every relay. It holds when the keys were fetched
/// and, in the JWK form Microsoft publishes them in, only the keys that may
/// sign a Teams delivery: an RSA signing key endorsed for `msteams`, with
/// its `kid`, `n`, `e` and endorsements. Microsoft's own document is about
/// 780 KB, nearly all of it certificate chains the gate never reads; the
/// file is a few tens of KB.
library;

import 'dart:io';

import 'package:checked_json/checked_json.dart';

import 'bot_framework_keys.dart';

/// The Bot Connector's OpenID document. Microsoft: "This is a static URL
/// that you can hardcode."
final botFrameworkOpenIdDocument = Uri.parse(
  'https://login.botframework.com/v1/.well-known/openidconfiguration',
);

/// The oldest keys a relay checks a token against. Microsoft asks a bot to
/// refresh its copy at least once every 24 hours; keys older than that are
/// refused, never trusted for want of newer ones.
const botFrameworkKeysMaxAge = Duration(hours: 24);

/// How far ahead of the relay's clock a file's fetch time may be before the
/// file is refused: a clock gone wrong, not keys from the future.
const botFrameworkKeysMaxAhead = Duration(minutes: 5);

/// Microsoft's key set, fetched the way the Bot Connector documents: the
/// OpenID document, then the `jwks_uri` it names, which must be https.
/// [get] fetches a URL's body as text, throwing an [Exception] on failure.
Future<JsonObject> fetchBotFrameworkKeySet(
  Future<String> Function(Uri url) get, {
  Uri? openIdDocument,
}) async {
  final jwks = Uri.parse(
    JsonObject.decode(await get(openIdDocument ?? botFrameworkOpenIdDocument))
        .string('jwks_uri'),
  );
  // wire-ok: a URI scheme, checked against the one we accept.
  if (jwks.scheme != 'https') {
    throw FormatException('jwks_uri is not https: $jwks');
  }
  return JsonObject.decode(await get(jwks));
}

/// What the fetcher writes for [jwks], Microsoft's key set, fetched at
/// [fetchedAt].
///
/// Only the RSA signing keys endorsed for `msteams` are read whole, so a
/// malformed key for another channel can't stop the fetch; a malformed
/// Teams key throws and nothing is written. Every RSA signing key's `kid`
/// is checked across the whole set, so a Teams key can't share one with a
/// key the filter drops. What would be written is read back as the relay
/// reads it, so a file the relay would refuse is never written over one it
/// may still use.
JsonObject botFrameworkKeysFileContents({
  required JsonObject jwks,
  required DateTime fetchedAt,
}) {
  final kids = <String>{};
  for (final k in jwks.objects('keys')) {
    if (!isRsaSigningKey(k)) continue;
    final kid = k.stringOrNull('kid');
    if (kid != null && !kids.add(kid)) {
      throw JsonFieldException.at(
        k.path.named('kid'),
        'a kid no other key has',
      );
    }
  }
  final contents = JsonObject.of({
    'fetchedAt': fetchedAt.toUtc().toIso8601String(),
    'keys': [
      for (final k in jwks.objects('keys'))
        if (isRsaSigningKey(k) &&
            (k.stringsOrNull('endorsements') ?? const []).contains(
              teamsChannelId,
            ))
          {
            'kty': 'RSA',
            'use': 'sig',
            'kid': k.string('kid'),
            'n': k.string('n'),
            'e': k.string('e'),
            'endorsements': k.strings('endorsements'),
          },
    ],
  });
  readBotFrameworkKeysFile(contents);
  return contents;
}

/// The keys in a file [botFrameworkKeysFileContents] wrote, and when they
/// were fetched. Throws a [FormatException] for anything else, and for a
/// file with no key endorsed for `msteams`: read as usable, it would refuse
/// every delivery with a 401, which Teams never sends again.
({DateTime fetchedAt, BotFrameworkKeys keys}) readBotFrameworkKeysFile(
  JsonObject contents,
) {
  final fetchedAt = DateTime.tryParse(contents.string('fetchedAt'));
  if (fetchedAt == null || !fetchedAt.isUtc) {
    throw JsonFieldException.at(
      contents.path.named('fetchedAt'),
      'a UTC ISO-8601 time',
    );
  }
  final keys = BotFrameworkKeys.parse(contents);
  if (!keys.hasKeyEndorsedFor(teamsChannelId)) {
    throw JsonFieldException.at(
      contents.path.named('keys'),
      'at least one RSA signing key endorsed for $teamsChannelId',
    );
  }
  return (fetchedAt: fetchedAt, keys: keys);
}

/// What every [KeysFileProblem.reason] starts with, so a log reader can
/// match one text for all of them, including any added later.
const keysUnusablePrefix = 'keys unusable: ';

/// Why a relay has no keys to check a token against: each answered 503, so
/// Teams sends the delivery again.
enum KeysFileProblem {
  missing('no keys file'),
  unreadable('keys file unreadable'),
  tooOld('keys file older than 24 hours'),
  fetchedInTheFuture('keys file fetched ahead of this clock');

  const KeysFileProblem(this._what);

  final String _what;

  /// The problem as a log line reads it, after [keysUnusablePrefix].
  String get reason => '$keysUnusablePrefix$_what';
}

/// The absolute path of a keys file.
final class BotFrameworkKeysFilePath {
  const BotFrameworkKeysFilePath._(this.path);

  /// [s] as a keys file's path, or null when it isn't an absolute path.
  static BotFrameworkKeysFilePath? parse(String s) =>
      s.startsWith('/') && !s.contains('\x00')
      ? BotFrameworkKeysFilePath._(s)
      : null;

  final String path;

  @override
  String toString() => path;
}

/// The keys a relay may check a token against now, or why it has none.
sealed class BotFrameworkKeysNow {}

final class UsableBotFrameworkKeys implements BotFrameworkKeysNow {
  const UsableBotFrameworkKeys(this.keys);

  final BotFrameworkKeys keys;
}

final class NoUsableBotFrameworkKeys implements BotFrameworkKeysNow {
  const NoUsableBotFrameworkKeys(this.problem);

  final KeysFileProblem problem;
}

/// What tells one version of a file from the next: each fetch writes a new
/// file hours after the last, so its modified time differs, and reading the
/// file whole is only worth doing when the version has changed.
typedef FileVersion = ({DateTime modified, int size});

/// The relay's keys, read from the file at [path], which another program
/// writes and this one only reads.
///
/// Each [current] looks at the file's modified time and size, one `stat`,
/// and reads it again only when either has changed, so a new file is in
/// use from the next delivery with no restart. A file that can't be read
/// leaves no keys, never the previous file's: the fetcher replaces the
/// file whole, so a bad one is a fault to see, not one to route around.
/// A read the system refused is tried again at the next delivery, since
/// fixing a permission changes neither modified time nor size; contents
/// that don't parse are not, since only a new file changes them.
final class BotFrameworkKeysFromFile {
  BotFrameworkKeysFromFile(
    this.path, {
    FileVersion? Function()? versionOfFile,
    String Function()? readFile,
    this.log = _ignore,
  }) : versionOfFile = versionOfFile ?? (() => _versionOf(File(path.path))),
       readFile = readFile ?? File(path.path).readAsStringSync;

  final BotFrameworkKeysFilePath path;

  /// The file's version, or null when there is no file. Throws a
  /// [FileSystemException] when the system won't say, such as for a
  /// directory this user can't enter.
  final FileVersion? Function() versionOfFile;

  /// The file's contents, throwing a [FileSystemException] when it can't be
  /// read.
  final String Function() readFile;

  final void Function(String line) log;

  FileVersion? _readVersion;
  ({DateTime fetchedAt, BotFrameworkKeys keys})? _read;
  String? _lastLogged;

  /// The keys to check a token against at [now].
  BotFrameworkKeysNow current(DateTime now) {
    final FileVersion? version;
    try {
      version = versionOfFile();
    } on FileSystemException catch (e) {
      _logOnce(KeysFileProblem.unreadable, e);
      return _nothing(KeysFileProblem.unreadable);
    }
    if (version == null) {
      _lastLogged = null;
      return _nothing(KeysFileProblem.missing);
    }
    if (version != _readVersion) {
      try {
        _read = readBotFrameworkKeysFile(JsonObject.decode(readFile()));
        _readVersion = version;
        _lastLogged = null;
      } on FileSystemException catch (e) {
        _logOnce(KeysFileProblem.unreadable, e);
        return _nothing(KeysFileProblem.unreadable);
      } on Exception catch (e) {
        _read = null;
        _readVersion = version;
        _logOnce(KeysFileProblem.unreadable, e);
      }
    }
    final read = _read;
    if (read == null) {
      return const NoUsableBotFrameworkKeys(KeysFileProblem.unreadable);
    }
    final age = now.difference(read.fetchedAt);
    if (age > botFrameworkKeysMaxAge) {
      return const NoUsableBotFrameworkKeys(KeysFileProblem.tooOld);
    }
    if (-age > botFrameworkKeysMaxAhead) {
      return const NoUsableBotFrameworkKeys(KeysFileProblem.fetchedInTheFuture);
    }
    return UsableBotFrameworkKeys(read.keys);
  }

  /// No keys, forgetting what was read, so a file that comes back is read
  /// whatever its version.
  NoUsableBotFrameworkKeys _nothing(KeysFileProblem problem) {
    _readVersion = null;
    _read = null;
    return NoUsableBotFrameworkKeys(problem);
  }

  /// Logs why the keys are unusable, once until the reason changes, so a
  /// problem that lasts doesn't log a line per delivery.
  void _logOnce(KeysFileProblem problem, Exception cause) {
    final line = '${problem.reason}: $path: $cause';
    if (line == _lastLogged) return;
    _lastLogged = line;
    log(line);
  }

  /// `stat` reports a path it can't reach as not found, so a not-found is
  /// checked by opening the file: only "no such file" means it's missing.
  static FileVersion? _versionOf(File file) {
    final stat = file.statSync();
    if (stat.type != FileSystemEntityType.notFound) {
      return (modified: stat.modified, size: stat.size);
    }
    try {
      file.openSync().closeSync();
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode == _noSuchFileOrDirectory) return null;
      rethrow;
    }
    return null;
  }

  /// ENOENT, the same number on Linux and macOS.
  static const _noSuchFileOrDirectory = 2;

  static void _ignore(String line) {}
}
