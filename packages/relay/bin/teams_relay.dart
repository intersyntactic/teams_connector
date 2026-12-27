/// Run behind TLS (a reverse proxy): Teams posts only to https. The relay
/// holds no Microsoft secret, only the bots' app ids, which each bot's own
/// manifest prints. One endpoint serves every bot in the list.
///
///   TEAMS_APP_IDS=id1,id2            the bots' Microsoft app ids: every
///                                    token's audience must name exactly
///                                    one. Required; a non-GUID aborts
///   TEAMS_TENANT_ALLOWLIST=t1,t2     tenants whose activities are taken.
///                                    Required: empty would take any
///                                    correctly signed tenant, so it aborts
///   PORT=8087                        optional; a non-port aborts
///   HOST=127.0.0.1                   optional; the address to bind. The
///                                    default is loopback, for a proxy on
///                                    the same machine.
///   LOGBOOK_SOCKET=/run/...sock      the logbook's writer's Unix socket:
///                                    each event translated from an
///                                    authentic activity is recorded
///                                    through it as a `teams-event` entry
///                                    before Teams gets a response.
///                                    Required, and an absolute path.
///   RAW_DELIVERIES_ROOT=/var/lib/... is_relay's store of what the
///                                    translator read, the projection and
///                                    never the activity as it arrived,
///                                    kept 30 days under the sha256 each
///                                    entry names. Required: an absolute
///                                    path to a 0700 directory of the
///                                    relay's own, outside the logbook and
///                                    its backups.
///   TEAMS_KEYS_FILE=/var/lib/...json the keys Microsoft signs with, as
///                                    fetch_teams_keys writes them. Read,
///                                    never written: re-read whenever it
///                                    changes, and while it is missing,
///                                    unreadable or more than 24 hours old
///                                    every delivery gets a 503. Required,
///                                    and an absolute path.
///   TEAMS_SETTINGS_DIALOG=card.json  optional; an Adaptive Card the call
///                                    settings message action opens, read
///                                    once at boot, so Teams' wait for it
///                                    asks no agent. Unreadable aborts
///
/// The relay makes no outbound request: the machine's key fetcher, a
/// program of its own on a timer, is the only thing that talks to
/// Microsoft. The logbook has one writer, which knows the relay by its
/// user, and the relay sends it what each projection translates to; the
/// projection itself goes only to RAW_DELIVERIES_ROOT. The serving, the 12-second budget, the body read and the
/// write are is_relay's projecting `RelayServer`; the Teams check, and the
/// projection, are [TeamsDeliveryCheck]'s.
///
/// The bot's messaging endpoint is `https://<host>/api/messages`.
library;

import 'dart:async';
import 'dart:io';

import 'package:checked_json/checked_json.dart';
import 'package:is_relay/is_relay.dart';
import 'package:is_teams_relay/is_teams_relay.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';

Future<void> main() async {
  final env = Platform.environment;
  final rawAppIds = [
    for (final s in (env['TEAMS_APP_IDS'] ?? '').split(','))
      if (s.trim().isNotEmpty) s.trim(),
  ];
  if (rawAppIds.isEmpty) {
    // Refuse to start rather than serve an endpoint that refuses everyone
    // for a reason nobody reads.
    stderr.writeln('abort: TEAMS_APP_IDS not set');
    exit(78);
  }
  final botAppIds = <BotAppId>{};
  for (final s in rawAppIds) {
    final id = BotAppId.parse(s);
    if (id == null) {
      stderr.writeln('abort: TEAMS_APP_IDS has "$s", which is not a GUID');
      exit(78);
    }
    botAppIds.add(id);
  }
  final tenants = TenantsTaken.only({
    for (final t in (env['TEAMS_TENANT_ALLOWLIST'] ?? '').split(','))
      if (t.trim().isNotEmpty) t.trim(),
  });
  if (tenants == null) {
    // No tenants is not "any tenant": the relay has no way to take every
    // tenant, so it can't start open.
    stderr.writeln('abort: TEAMS_TENANT_ALLOWLIST not set');
    exit(78);
  }

  final rawPort = env['PORT'];
  final port = rawPort == null || rawPort.isEmpty
      ? 8087
      : int.tryParse(rawPort);
  if (port == null || port < 1 || port > 65535) {
    stderr.writeln('abort: PORT "$rawPort" is not a port number');
    exit(78);
  }
  final rawHost = env['HOST'];
  final host = rawHost == null || rawHost.isEmpty ? '127.0.0.1' : rawHost;
  final address = InternetAddress.tryParse(host);
  if (address == null) {
    stderr.writeln('abort: HOST "$host" is not an IP address');
    exit(78);
  }

  final dialogPath = env['TEAMS_SETTINGS_DIALOG'] ?? '';
  JsonObject? settingsCard;
  if (dialogPath.isNotEmpty) {
    try {
      settingsCard = JsonObject.decode(File(dialogPath).readAsStringSync());
    } on Exception catch (e) {
      stderr.writeln('abort: TEAMS_SETTINGS_DIALOG "$dialogPath": $e');
      exit(78);
    }
  }

  final rawLogbook = env['LOGBOOK_SOCKET'] ?? '';
  final logbook = LogbookSocket.parse(rawLogbook);
  if (logbook == null) {
    // A relay that can't record what arrives must not respond 200 to it.
    stderr.writeln(
      rawLogbook.isEmpty
          ? 'abort: LOGBOOK_SOCKET not set'
          : 'abort: LOGBOOK_SOCKET "$rawLogbook" is not an absolute path',
    );
    exit(78);
  }
  // Not checked for at boot: the writer may start after the relay, and
  // until it answers, every delivery gets a 503 and Teams sends it again.

  final rawKeysFile = env['TEAMS_KEYS_FILE'] ?? '';
  final keysFile = BotFrameworkKeysFilePath.parse(rawKeysFile);
  if (keysFile == null) {
    stderr.writeln(
      rawKeysFile.isEmpty
          ? 'abort: TEAMS_KEYS_FILE not set'
          : 'abort: TEAMS_KEYS_FILE "$rawKeysFile" is not an absolute path',
    );
    exit(78);
  }
  final keys = BotFrameworkKeysFromFile(keysFile, log: stderr.writeln);
  // Read at boot only to say so: the fetcher may run after the relay
  // starts, and until it does every delivery gets a 503.
  if (keys.current(DateTime.now()) case NoUsableBotFrameworkKeys(
    :final problem,
  )) {
    stderr.writeln(
      'warning: ${problem.reason}; requests get 503 until fetch_teams_keys '
      'writes $keysFile',
    );
  }

  // What strangers sent, kept outside the logbook for 30 days, so a
  // translation can be checked against the bytes it was made from.
  final rawDeliveries = switch (RawDeliveriesInDayFolders.openFromEnvironment(
    env,
  )) {
    Opened(:final store) => store,
    RootRefused(:final reason) => () {
      stderr.writeln('abort: ${reason.why}');
      exit(78);
    }(),
  };

  final relay = RelayServer.projecting(
    check: TeamsDeliveryCheck(
      spec: TeamsSourceSpec(
        botAppIds: botAppIds,
        tenants: tenants,
        callSettingsDialog: switch (settingsCard) {
          final card? => TeamsDialog.of(title: 'Call settings', card: card),
          null => null,
        },
      ),
      keys: keys,
    ),
    translator: const TeamsEventTranslator(),
    rawDeliveries: rawDeliveries,
    logbook: logbook,
    path: RelayPath.parse('/api/messages')!,
    // Teams sends again after 15 seconds with no response.
    budget: const Duration(seconds: 12),
    rate: WriteRateBound(perMinute: 600, burst: 60),
    maxBodyBytes: TeamsDeliveryCheck.maxBodyBytes,
  );
  final server = await HttpServer.bind(address, port);
  stdout.writeln('teams relay listening on ${address.address}:${server.port}');
  if (!address.isLoopback) {
    stderr.writeln(
      'warning: bound to ${address.address}, which serves plain HTTP; '
      'put TLS in front',
    );
  }
  await relay.serve(server);
}
