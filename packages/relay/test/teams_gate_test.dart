import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:is_relay/is_relay.dart' show RefusalStatus;
import 'package:is_teams_relay/is_teams_relay.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';
import 'package:test/test.dart';

import 'support/fixtures.dart';

/// A dialog declaring two inputs, one nested in a container, as a card's
/// inputs may be.
final _dialogCard = JsonObject.of({
  'type': 'AdaptiveCard',
  'version': '1.5',
  'body': [
    {'type': 'Input.ChoiceSet', 'id': 'model'},
    {
      'type': 'Container',
      'items': [
        {'type': 'TextBlock', 'id': 'heading', 'text': 'Effort'},
        {'type': 'Input.ChoiceSet', 'id': 'effort'},
      ],
    },
  ],
});

final _dialog = TeamsDialog.of(title: 'Call settings', card: _dialogCard);

void main() {
  setUpAll(setUpKeys);
  _recordedTests();

  group('says the body is undecodable, under a good token, for', () {
    for (final (what, body) in undecodableBodies) {
      test(what, () {
        expect(
          _gate(message(), body: utf8.encode(body)),
          isA<TeamsBodyUndecodable>(),
        );
      });
    }
  });

  group('takes', () {
    test('a conversation type Teams does not name, recorded without it', () {
      final d = _gate({
        ...message(),
        'conversation': {
          'id': 'a:1personal',
          'conversationType': 'meeting',
          'tenantId': tenant,
        },
      });
      expect(_event(d).conversationType, isNull);
    });

    test('an activity id in each form Teams was seen to send, and at 581', () {
      for (final id in [
        '1798255969631',
        'f:e940f5b3-5a26-168d-9898-39553b89ea6b',
        '!' * 581,
      ]) {
        expect(_event(_gate({...message(), 'id': id})).id.value, id);
      }
    });

    test('a message in a one-to-one chat, with its text', () {
      final d = _gate(message());
      expect(_response(d), isNull);
      final said = _event(d) as TeamsMessage;
      expect(said.tenant, tenant);
      expect(said.conversation, 'a:1personal');
      expect(said.conversationType, TeamsConversationType.personal);
      expect(said.id, TeamsActivityId.parse('1730881234567'));
      expect(said.serviceUrl, Uri.parse(serviceUrl));
      expect(said.timestamp, '2026-11-06T10:00:00.000Z');
      expect(said.from, TeamsUserId.parse('29:1ada'));
      expect(
        said.fromAadObjectId,
        EntraObjectId.parse('ada00000-0000-4000-8000-000000000001'),
      );
      expect(said.bot, appBot);
      expect(said.text, 'Looks right to me');
      expect(said.mentions, isEmpty);
      expect(said.quote, isNull);
      expect(said.replyTo, isNull);
      expect(said.attachments, isEmpty);
    });

    test('a message in a channel, with what it replies under', () {
      final d = _gate({...message(), 'replyToId': '1730881000000'});
      expect((_event(d) as TeamsMessage).replyTo, '1730881000000');
    });

    test('a message with a null value, as one with none', () {
      expect(_event(_gate({...message(), 'value': null})), isA<TeamsMessage>());
    });

    test('an edit, with what Teams calls the change', () {
      final d = _gate({
        ...message(text: 'Looks right to me now'),
        'type': 'messageUpdate',
        'channelData': {
          'tenant': {'id': tenant},
          'eventType': 'editMessage',
        },
      });
      final edited = _event(d) as TeamsMessageUpdate;
      expect(edited.text, 'Looks right to me now');
      expect(edited.channelEventType, 'editMessage');
    });

    test('a delete, with what Teams calls the change', () {
      final d = _gate(
        {
          ...message(),
          'type': 'messageDelete',
          'channelData': {
            'tenant': {'id': tenant},
            'eventType': 'softDeleteMessage',
          },
        }..remove('text'),
      );
      final deleted = _event(d) as TeamsMessageDelete;
      expect(deleted.id, TeamsActivityId.parse('1730881234567'));
      expect(deleted.channelEventType, 'softDeleteMessage');
    });

    test('call settings opened, answered with the dialog', () {
      final d = _gate(_messageAction('composeExtension/fetchTask'));
      final opened = _event(d) as TeamsMessageActionOpen;
      expect(opened.command, TeamsMessageAction.callSettings);
      expect(opened.message, '1730881000000');
      expect(_response(d)!.asUncheckedMap(), {
        'task': {
          'type': 'continue',
          'value': {
            'title': 'Call settings',
            'card': {
              'contentType': 'application/vnd.microsoft.card.adaptive',
              'content': _dialogCard.asUncheckedMap(),
            },
          },
        },
      });
      // Teams re-sends what it got no response to; the retry gets the same.
      expect(
        _response(_gate(_messageAction('composeExtension/fetchTask')))!
            .asUncheckedMap(),
        _response(d)!.asUncheckedMap(),
      );
    });

    test('call settings submitted, with the message and what was entered', () {
      // As the docs give a message action's submitAction; not yet measured.
      final d = _gate(_messageAction('composeExtension/submitAction'));
      expect(_response(d), isNull);
      final submitted = _event(d) as TeamsMessageActionSubmit;
      expect(submitted.command, TeamsMessageAction.callSettings);
      expect(
        submitted.messageRef,
        TeamsMessageRef.of('a:1personal', '1730881000000'),
      );
      expect(submitted.entered, {'model': 'opus', 'effort': 'high'});
    });

    test('call settings submitted keeps only the inputs the dialog declares: '
        'any other field is the sender\'s', () {
      final action = _messageAction('composeExtension/submitAction');
      (action['value']! as Map<String, Object?>)['data'] = {
        'model': 'opus',
        'heading': 'not an input',
        'authentication': {'token': 'a-token'},
        'a-key-the-sender-chose': 42,
      };
      final submitted = _event(_gate(action)) as TeamsMessageActionSubmit;
      expect(submitted.entered, {'model': 'opus'});
    });

    test('call settings submitted with no dialog configured keeps nothing', () {
      final submitted = _event(
        _gate(
          _messageAction('composeExtension/submitAction'),
          spec: TeamsSourceSpec(
            botAppIds: {appBot},
            tenants: TenantsTaken.only({tenant})!,
          ),
        ),
      ) as TeamsMessageActionSubmit;
      expect(submitted.entered, isEmpty);
    });

    test('a card action, responded to with the acknowledgement', () {
      final d = _gate(cardAction());
      expect(_response(d)!.asUncheckedMap(), {
        'statusCode': 200,
        'type': 'application/vnd.microsoft.activity.message',
        'value': 'Got it',
      });
      final pressed = _event(d) as TeamsCardAction;
      expect(pressed.card, '1730881000000');
      expect(pressed.verb, CardActionVerb.approve);
      expect(pressed.trajectory, isNull);
    });

    test("a Close, with the trajectory its card's data names", () {
      final press = cardAction();
      (press['value']! as Map<String, Object?>)['action'] = {
        'type': 'Action.Execute',
        'verb': 'close',
        'data': {'trajectory': 'cd' * 32},
      };
      final d = _gate(press);
      final pressed = _event(d) as TeamsCardAction;
      expect(pressed.verb, CardActionVerb.close);
      expect(pressed.trajectory?.hex, 'cd' * 32);
      expect(_response(d)!.asUncheckedMap()['value'], 'Closing…');
    });

    test('an audience given as a list', () {
      final t = signedToken(
        claims: {
          ...tokenClaims(),
          'aud': ['someone', appId],
        },
      );
      _event(_gate(message(), token: t));
    });

    test('a second bot from the same endpoint, named by its token', () {
      final d = _gate(
        {
          ...message(),
          'recipient': {'id': '28:${otherAppId.toUpperCase()}', 'name': 'B'},
        },
        token: signedToken(claims: {...tokenClaims(), 'aud': otherAppId}),
        spec: TeamsSourceSpec(
          botAppIds: {appBot, otherBot},
          tenants: TenantsTaken.only({tenant})!,
        ),
      );
      expect(_event(d).bot, otherBot);
    });

    test('the claim spelled serviceUrl, as the docs spell it', () {
      final claims = tokenClaims()
        ..remove('serviceurl')
        ..['serviceUrl'] = serviceUrl;
      _event(_gate(message(), token: signedToken(claims: claims)));
    });

    test('a key named by x5t alone', () {
      final t = signedToken(
        header: {'typ': 'JWT', 'alg': 'RS256', 'x5t': 'k1'},
      );
      _event(_gate(message(), token: t));
    });

    test('a token inside the clock skew at either end', () {
      final late_ = signedToken(
        claims: {...tokenClaims(), 'exp': nowSeconds - 240},
      );
      final early = signedToken(
        claims: {...tokenClaims(), 'nbf': nowSeconds + 240},
      );
      _event(_gate(message(), token: late_));
      _event(_gate(message(), token: early));
    });

    test('an install, which carries what messaging first needs', () {
      final d = _gate(
        {...message(), 'type': 'installationUpdate', 'action': 'add'}
          ..remove('text'),
      );
      final installed = _event(d) as TeamsInstallationUpdate;
      expect(installed.action, InstallationAction.add);
      expect(installed.serviceUrl, Uri.parse(serviceUrl));
    });

    test('a tenant in upper case, matched and passed on in lower', () {
      final upper = tenant.toUpperCase();
      final d = _gate(
        {
          ...message(),
          'channelData': {
            'tenant': {'id': upper},
          },
        },
        spec: TeamsSourceSpec(
          botAppIds: {appBot},
          tenants: TenantsTaken.only({upper})!,
        ),
      );
      expect(_event(d).tenant, tenant);
    });

    test('a conversation update, with who joined', () {
      final d = _gate(
        {
          ...message(),
          'type': 'conversationUpdate',
          'membersAdded': [
            {'id': '28:$appId'},
          ],
        }..remove('text'),
      );
      final changed = _event(d) as TeamsConversationUpdate;
      expect(changed.added, [TeamsUserId.parse('28:$appId')]);
      expect(changed.removed, isEmpty);
    });

    test('an upgrade, as one of the install actions', () {
      for (final (sent, action) in [
        ('add-upgrade', InstallationAction.addUpgrade),
        ('remove-upgrade', InstallationAction.removeUpgrade),
        ('remove', InstallationAction.remove),
      ]) {
        final d = _gate(
          {...message(), 'type': 'installationUpdate', 'action': sent}
            ..remove('text'),
        );
        expect((_event(d) as TeamsInstallationUpdate).action, action);
      }
    });

    // An edit, a delete and its undo all carry the message's id.
    test('a message, its edit, its delete and the undo', () {
      for (final (type, eventType, at) in [
        ('message', null, '2026-11-16T02:19:00.000Z'),
        ('messageUpdate', 'editMessage', '2026-11-16T02:19:49.762Z'),
        ('messageDelete', 'softDeleteMessage', '2026-11-16T02:20:07.000Z'),
        ('messageUpdate', 'undeleteMessage', '2026-11-16T02:20:09.000Z'),
      ]) {
        final d = _gate({
          ...message(),
          'type': type,
          'timestamp': at,
          'channelData': {
            'tenant': {'id': tenant},
            'eventType': ?eventType,
          },
        });
        expect(d, isA<TeamsActivityTaken>(), reason: '$type at $at');
      }
    });
  });

  group('reads from a message', () {
    // As a group-chat Reply with @CAM carried them, recorded 2026-11-15.
    const mention = {
      'type': 'mention',
      'mentioned': {'id': '28:app-id', 'name': 'CAM'},
      'text': '<at>CAM</at>',
    };
    const quoted = {
      'type': 'quotedReply',
      'quotedReply': {
        'messageId': '1794611050347',
        'senderId': '29:1bea',
        'senderName': 'Bea',
        'preview': 'Good morning!',
        'time': '2026-11-13T23:04:10.3470000Z',
        'validatedMessageReference': true,
      },
    };
    TeamsMessage carrying(List<Map<String, Object?>> entities) =>
        _event(_gate({...message(), 'entities': entities})) as TeamsMessage;

    test('who it mentions, and the name Teams showed', () {
      final m =
          carrying([mention, quoted]).mentions.single as TeamsMentionOfAccount;
      expect(m.id, TeamsUserId.parse('28:app-id'));
      expect(m.name, 'CAM');
    });

    test('a mention of a tag or a channel, by its name alone', () {
      final said = carrying([
        {
          'type': 'mention',
          'mentioned': {'id': 'tag:everyone', 'name': 'Everyone'},
        },
        mention,
      ]);
      expect(said.mentions.first, isA<TeamsMentionOfSomethingElse>());
      expect(said.mentions.first.name, 'Everyone');
      expect(said.mentions.last, isA<TeamsMentionOfAccount>());
      expect(
        jsonEncode(said.projection().asUncheckedMap()),
        isNot(contains('tag:everyone')),
      );
    });

    test('what it quotes, from the quotedReply entity past a mention', () {
      final q = carrying([mention, quoted]).quote!;
      expect(q.messageId, '1794611050347');
      expect(q.senderId, TeamsUserId.parse('29:1bea'));
      expect(q.senderName, 'Bea');
      expect(q.preview, 'Good morning!');
    });

    test('no quote from a message that quotes nothing', () {
      expect(carrying([mention]).quote, isNull);
    });

    test("a quote without its author's name", () {
      Map<String, Object?> without(String key) => {
        'type': 'quotedReply',
        'quotedReply': {...(quoted['quotedReply']! as Map<String, Object?>)}
          ..remove(key),
      };
      expect(carrying([without('senderName')]).quote!.senderName, isNull);
    });

    test('what it carried, by type and name, never where it lives', () {
      final said = _event(
        _gate({
          ...message(),
          'attachments': [
            {
              'contentType':
                  'application/vnd.microsoft.teams.file.download.info',
              'contentUrl':
                  'https://x.sharepoint.com/sites/s/plan.docx?tempauth=t#f',
              'name': 'plan.docx',
              'content': {
                'downloadUrl': 'https://x.sharepoint.com/dl?tempauth=t',
              },
            },
            {
              'contentType': 'image/*',
              'contentUrl': 'https://user:pass@smba.example:8443/a/1',
            },
            {'contentType': 'text/html', 'content': '<p>hi</p>'},
            {'contentType': 'x', 'contentUrl': 'not a url'},
          ],
        }),
      ) as TeamsMessage;
      expect(
        [for (final a in said.attachments) (a.contentType, a.name)],
        [
          ('application/vnd.microsoft.teams.file.download.info', 'plan.docx'),
          ('image/*', null),
          ('text/html', null),
          ('x', null),
        ],
      );
    });
  });

  group('refuses', () {
    void refused(TeamsGateDecision d, TeamsRefusal refusal) => expect(
      d,
      isA<TeamsActivityRefused>().having((r) => r.refusal, 'refusal', refusal),
    );

    test('each refusal with a fixed reason and a status that is no 2xx', () {
      for (final r in TeamsRefusal.values) {
        expect(r.reason, isNotEmpty);
        expect(r.status.code, greaterThanOrEqualTo(400));
      }
      expect(TeamsRefusal.kindNotRecorded.status, RefusalStatus.forbidden);
    });

    test('when no app id is configured', () {
      refused(
        _gate(
          message(),
          spec: const TeamsSourceSpec(
            botAppIds: {},
            tenants: TenantsTaken.anyTenant,
          ),
        ),
        TeamsRefusal.noBotAppIds,
      );
    });

    test('no tenants is not a way to take every tenant', () {
      expect(TenantsTaken.only({}), isNull);
      expect(TenantsTaken.only({'TENANT-ADA'})!.takes('tenant-ada'), isTrue);
      expect(TenantsTaken.only({tenant})!.takes(null), isFalse);
      expect(TenantsTaken.anyTenant.takes(null), isTrue);
    });

    test('a kind it has no case for, whatever it is called', () {
      for (final activity in <Map<String, Object?>>[
        {...message(), 'type': 'typing'}..remove('text'),
        {...message(), 'type': 'messageReaction'}..remove('text'),
        {...message(), 'type': 'event', 'name': 'tokens/response'},
        {...message(), 'type': 'endOfConversation'},
        {...cardAction(), 'name': 'signin/tokenExchange'},
        {...cardAction(), 'name': 'signin/verifyState'},
        {...cardAction(), 'name': 'SignIn/tokenExchange'},
        {...cardAction(), 'name': 'composeExtension/query'},
        {...cardAction(), 'name': 'task/fetch'},
        {...cardAction()}..remove('name'),
      ]) {
        refused(_gate(activity), TeamsRefusal.kindNotRecorded);
      }
    });

    test('a message a button sent as the person who pressed it, whatever the '
        'button carried', () {
      for (final value in <Object?>[
        {'pay': 'the invoice'},
        <String, Object?>{},
        'yes',
        42,
        true,
        <Object?>[],
      ]) {
        for (final type in ['message', 'messageUpdate']) {
          refused(
            _gate({
              ...message(text: 'Yes, go ahead'),
              'type': type,
              'replyToId': '1730881000000',
              'value': value,
            }),
            TeamsRefusal.messageFromAButton,
          );
        }
      }
    });

    test('a message action the manifest does not declare', () {
      for (final name in [
        'composeExtension/fetchTask',
        'composeExtension/submitAction',
      ]) {
        // The retired "Close trajectory" action, from an old package.
        refused(
          _gate(_messageAction(name, command: 'closeTrajectory')),
          TeamsRefusal.kindNotRecorded,
        );
      }
    });

    test('call settings opened, with no dialog to open', () {
      refused(
        _gate(
          _messageAction('composeExtension/fetchTask'),
          spec: TeamsSourceSpec(
            botAppIds: {appBot},
            tenants: TenantsTaken.only({tenant})!,
          ),
        ),
        TeamsRefusal.kindNotRecorded,
      );
    });

    test('a token for none of the bots', () {
      final t = signedToken(claims: {...tokenClaims(), 'aud': otherAppId});
      refused(_gate(message(), token: t), TeamsRefusal.tokenAudience);
    });

    test('a token whose audience names two of the bots', () {
      final t = signedToken(
        claims: {
          ...tokenClaims(),
          'aud': [appId, otherAppId],
        },
      );
      refused(
        _gate(
          message(),
          token: t,
          spec: TeamsSourceSpec(
            botAppIds: {appBot, otherBot},
            tenants: TenantsTaken.only({tenant})!,
          ),
        ),
        TeamsRefusal.tokenAudience,
      );
    });

    test("one bot's token carrying an activity addressed to another", () {
      // Both bots are served here, and the token is genuinely for the first;
      // the body is the only thing naming the second.
      refused(
        _gate(
          {
            ...message(),
            'recipient': {'id': '28:$otherAppId', 'name': 'Other'},
          },
          spec: TeamsSourceSpec(
            botAppIds: {appBot, otherBot},
            tenants: TenantsTaken.only({tenant})!,
          ),
        ),
        TeamsRefusal.recipientNotTokenBot,
      );
    });

    test('an activity with no recipient', () {
      refused(
        _gate({...message()}..remove('recipient')),
        TeamsRefusal.recipientNotTokenBot,
      );
    });

    test('a request with no bearer token', () {
      refused(_gate(message(), headers: {}), TeamsRefusal.noBearerToken);
      refused(
        _gate(message(), headers: {'Authorization': 'Basic abc'}),
        TeamsRefusal.noBearerToken,
      );
    });

    test('a token that is not three parts', () {
      refused(_gate(message(), token: 'a.b'), TeamsRefusal.tokenUnreadable);
    });

    // Objects within objects, 10,000 deep: deep enough that a recursive
    // reader overflows its stack, which is an Error that ends the relay.
    final deep = '${'{"":' * 10000}0${'}' * 10000}';

    test('a token whose header nests deeper than a parser can follow', () {
      // The header is read before the signature is checked, so this needs
      // no credentials: it must be refused, never end the relay.
      final t = '${b64(utf8.encode(deep))}.${b64(utf8.encode('{}'))}.AA';
      refused(_gate(message(), token: t), TeamsRefusal.tokenUnreadable);
    });

    test('an unsigned token that says alg none', () {
      String seg(Object o) => b64(utf8.encode(jsonEncode(o)));
      final t = '${seg({'alg': 'none', 'kid': 'k1'})}.${seg(tokenClaims())}.';
      refused(_gate(message(), token: t), TeamsRefusal.tokenAlgorithm);
    });

    test('a token that names an HMAC algorithm', () {
      final t = signedToken(header: {'alg': 'HS256', 'kid': 'k1'});
      refused(_gate(message(), token: t), TeamsRefusal.tokenAlgorithm);
    });

    test('a token that names no key', () {
      final t = signedToken(header: {'alg': 'RS256'});
      refused(_gate(message(), token: t), TeamsRefusal.tokenNamesNoKey);
    });

    test('a token from a key not in the set', () {
      final t = signedToken(header: {'alg': 'RS256', 'kid': 'rotated-out'});
      refused(_gate(message(), token: t), TeamsRefusal.tokenKeyUnknown);
    });

    test('claims changed after signing', () {
      final [h, _, s] = signedToken().split('.');
      final forged = b64(
        utf8.encode(jsonEncode({...tokenClaims(), 'aud': 'another-bot'})),
      );
      refused(
        _gate(message(), token: '$h.$forged.$s'),
        TeamsRefusal.badSignature,
      );
    });

    test('a signature the wrong length for its key', () {
      final [h, c, _] = signedToken().split('.');
      refused(
        _gate(message(), token: '$h.$c.${b64([1, 2, 3])}'),
        TeamsRefusal.badSignature,
      );
    });

    test('a token from another issuer', () {
      final t = signedToken(
        claims: {...tokenClaims(), 'iss': 'https://sts.windows.net/x/'},
      );
      refused(_gate(message(), token: t), TeamsRefusal.tokenIssuer);
    });

    test('a token for another bot', () {
      final t = signedToken(claims: {...tokenClaims(), 'aud': 'another-bot'});
      refused(_gate(message(), token: t), TeamsRefusal.tokenAudience);
    });

    test('a token past its expiry and the skew', () {
      final t = signedToken(
        claims: {...tokenClaims(), 'exp': nowSeconds - 301},
      );
      refused(_gate(message(), token: t), TeamsRefusal.tokenExpired);
    });

    test('a token not yet valid, beyond the skew', () {
      final t = signedToken(
        claims: {...tokenClaims(), 'nbf': nowSeconds + 301},
      );
      refused(_gate(message(), token: t), TeamsRefusal.tokenNotYetValid);
    });

    test('a token with no expiry', () {
      final t = signedToken(claims: tokenClaims()..remove('exp'));
      refused(_gate(message(), token: t), TeamsRefusal.tokenNoExpiry);
    });

    test('a token with no serviceurl claim', () {
      final t = signedToken(claims: tokenClaims()..remove('serviceurl'));
      refused(_gate(message(), token: t), TeamsRefusal.noServiceUrlClaim);
    });

    test("a serviceurl claim that is not the activity's", () {
      final t = signedToken(
        claims: {...tokenClaims(), 'serviceurl': 'https://elsewhere.example/'},
      );
      refused(_gate(message(), token: t), TeamsRefusal.serviceUrlMismatch);
    });

    test('an activity from another channel', () {
      refused(
        _gate({...message(), 'channelId': 'slack'}),
        TeamsRefusal.notTeams,
      );
    });

    test('a Teams activity signed by a key not endorsed for Teams', () {
      final t = signedToken(
        key: otherKey,
        header: {'alg': 'RS256', 'kid': 'k2'},
      );
      refused(_gate(message(), token: t), TeamsRefusal.keyNotEndorsed);
    });

    test('a tenant not on the allowlist, or no tenant at all', () {
      final other = {
        ...message(),
        'channelData': {
          'tenant': {'id': 'someone-else'},
        },
      };
      refused(_gate(other), TeamsRefusal.tenantNotAllowed);
      final none = {
        ...message(),
        'conversation': {'id': 'a:1personal'},
      }..remove('channelData');
      refused(_gate(none), TeamsRefusal.tenantNotAllowed);
    });

    for (final (how, written) in [
      ('raw', 'a\uFDD0b'),
      ('escaped', r'a\ufdd0b'),
    ]) {
      test('a text holding a noncharacter, $how, is taken with U+FFFD in '
          'its place', () {
        final json = jsonEncode(message(text: 'TEXT'))
            .replaceFirst('TEXT', written);
        final text = (_event(
          _gate(message(), body: utf8.encode(json)),
        ) as TeamsMessage).text!;
        expect(text, 'a\uFFFDb');
      });
    }

    test('a text holding bytes that are not UTF-8 is taken, each bad '
        'sequence as U+FFFD', () {
      final good = utf8.encode(jsonEncode(message(text: 'aXb')));
      final x = good.indexOf(0x58); // the X
      // A lone surrogate, U+D800, as raw bytes: never valid UTF-8.
      final body = [
        ...good.sublist(0, x),
        0xED,
        0xA0,
        0x80,
        ...good.sublist(x + 1),
      ];
      final text = (_event(_gate(message(), body: body)) as TeamsMessage).text!;
      expect(text, startsWith('a\uFFFD'));
      expect(text, endsWith('\uFFFDb'));
      expect(text.replaceAll('\uFFFD', ''), 'ab');
    });

    group('a body that cannot be decoded, sent with', () {
      final body = utf8.encode('not json');

      test('a token whose key is not endorsed for Teams', () {
        final t = signedToken(
          key: otherKey,
          header: {'alg': 'RS256', 'kid': 'k2'},
        );
        refused(
          _gate(message(), token: t, body: body),
          TeamsRefusal.keyNotEndorsed,
        );
      });

      test('a token with no serviceurl claim', () {
        final t = signedToken(claims: tokenClaims()..remove('serviceurl'));
        refused(
          _gate(message(), token: t, body: body),
          TeamsRefusal.noServiceUrlClaim,
        );
      });

      test('a token whose serviceurl claim is not text', () {
        final t = signedToken(claims: {...tokenClaims(), 'serviceurl': 7});
        refused(
          _gate(message(), token: t, body: body),
          TeamsRefusal.activityMalformed,
        );
      });

      test('a bad token', () {
        refused(
          _gate(message(), token: 'a.b', body: body),
          TeamsRefusal.tokenUnreadable,
        );
      });
    });

    test('an activity missing what every activity has', () {
      refused(
        _gate(message()..remove('conversation')),
        TeamsRefusal.activityMalformed,
      );
    });

    // Microsoft's format and our own cards never send these, so nothing
    // real is lost, and nothing sent is ever left out of an event.
    group('an activity with a part not in its form:', () {
      void malformed(Map<String, Object?> activity) =>
          refused(_gate(activity), TeamsRefusal.activityMalformed);
      Map<String, Object?> pressing(Map<String, Object?> action) =>
          cardAction()..['value'] = {'action': action};

      test('an activity id outside printable ASCII, empty, or over 581', () {
        for (final id in ['', 'has space', 'tab\there', 'é1', '1' * 582]) {
          malformed({...message(), 'id': id});
        }
      });

      test('a sender whose ids are not in their form', () {
        malformed({
          ...message(),
          'from': {'id': 'ada'},
        });
        malformed({
          ...message(),
          'from': {'id': '29:1ada', 'aadObjectId': 'not-a-guid'},
        });
      });

      test('a member who is not a channel account', () {
        malformed(
          {
            ...message(),
            'type': 'conversationUpdate',
            'membersAdded': [
              {'id': '28:$appId'},
              {'id': 'not an account'},
            ],
          }..remove('text'),
        );
      });

      test('a mention that names no id', () {
        malformed({
          ...message(),
          'entities': [
            {'type': 'mention'},
          ],
        });
        malformed({
          ...message(),
          'entities': [
            {
              'type': 'mention',
              'mentioned': {'name': 'Everyone'},
            },
          ],
        });
      });

      test('a quoted reply without its message or its author', () {
        for (final quotedReply in [
          {'senderId': '29:1bea'},
          {'messageId': '1794611050347'},
          {'messageId': '1794611050347', 'senderId': 'bea'},
        ]) {
          malformed({
            ...message(),
            'entities': [
              {'type': 'quotedReply', 'quotedReply': quotedReply},
            ],
          });
        }
        malformed({
          ...message(),
          'entities': [
            {'type': 'quotedReply'},
          ],
        });
      });

      test('an attachment with no content type', () {
        malformed({
          ...message(),
          'attachments': [
            {'contentType': 'image/*'},
            {'name': 'no type'},
          ],
        });
      });

      test('a card press with a verb or trajectory our cards never send', () {
        malformed(pressing({'type': 'Action.Execute', 'verb': 'launch'}));
        malformed(
          pressing({
            'type': 'Action.Execute',
            'verb': 'close',
            'data': {'trajectory': 'not hex'},
          }),
        );
        for (final trajectory in ['CD' * 32, 'cd' * 31]) {
          malformed(
            pressing({
              'type': 'Action.Execute',
              'verb': 'close',
              'data': {'trajectory': trajectory},
            }),
          );
        }
      });

      test('a declared input holding a value no input submits', () {
        for (final nested in [
          {'token': 'a-token'},
          ['a-listed-token'],
          null,
        ]) {
          final action = _messageAction('composeExtension/submitAction');
          (action['value']! as Map<String, Object?>)['data'] = {
            'model': nested,
          };
          malformed(action);
        }
      });

      test('an install action Teams does not send, or none', () {
        malformed(
          {...message(), 'type': 'installationUpdate', 'action': 'upgrade'}
            ..remove('text'),
        );
        malformed({...message(), 'type': 'installationUpdate'}..remove('text'));
      });
    });
  });

  test('cannot tell a body from the one the token came with: '
      'the documented limit, pinned', () {
    // The token is valid; the body is not the one Microsoft sent with it.
    // Nothing the gate can check catches that, because no documented check
    // of the token covers the body (see the library comment, point 2).
    final d = _gate(message(text: 'words Ada never typed'));
    expect((_event(d) as TeamsMessage).text, 'words Ada never typed');
  });

  group('the key set', () {
    test('passes over a key of another type', () {
      expect(keys.byId('ec1'), isNull);
      expect(keys.byId('k1')!.endorsements, {'msteams', 'skype'});
    });

    test('refuses a malformed RSA key', () {
      expect(
        () => BotFrameworkKeys.parse(
          JsonObject.decode(
            jsonEncode({
              'keys': [
                {'kty': 'RSA', 'kid': 'bad', 'n': '***', 'e': 'AQAB'},
              ],
            }),
          ),
        ),
        throwsA(isA<JsonFieldException>()),
      );
    });
  });
}

void _recordedTests() {
  group('a recorded projection', () {
    final activities = <String, Map<String, Object?>>{
      'message': {
        ...message(),
        'replyToId': '1730881000000',
        'entities': [
          {
            'type': 'mention',
            'mentioned': {'id': '28:$appId', 'name': 'Bot'},
            'text': '<at>Bot</at>',
          },
        ],
      },
      'edit': {
        ...message(text: 'now'),
        'type': 'messageUpdate',
        'channelData': {
          'tenant': {'id': tenant},
          'eventType': 'editMessage',
        },
      },
      'delete': {
        ...message(),
        'type': 'messageDelete',
        'channelData': {
          'tenant': {'id': tenant},
          'eventType': 'softDeleteMessage',
        },
      }..remove('text'),
      'card action': cardAction(),
      'call settings opened': _messageAction('composeExtension/fetchTask'),
      'call settings submitted': _messageAction(
        'composeExtension/submitAction',
      ),
      'conversation update': {
        ...message(),
        'type': 'conversationUpdate',
        'membersAdded': [
          {'id': '28:$appId'},
        ],
        'membersRemoved': [
          {'id': '29:1bea'},
        ],
      }..remove('text'),
      'install': {...message(), 'type': 'installationUpdate', 'action': 'add'}
        ..remove('text'),
    };
    for (final MapEntry(key: kind, value: activity) in activities.entries) {
      test('of a $kind reads back as the event the gate made', () {
        final gated = _event(_gate(activity));
        final read = teamsRecordedEvent(projectedBytes(activity));
        expect(read.runtimeType, gated.runtimeType);
        expect(
          jsonEncode(read.projection().asUncheckedMap()),
          jsonEncode(gated.projection().asUncheckedMap()),
        );
      });
    }

    test('that is a raw activity, or not JSON, throws a FormatException', () {
      expect(
        () => teamsRecordedEvent(utf8.encode(jsonEncode(message()))),
        throwsFormatException,
      );
      expect(
        () => teamsRecordedEvent(utf8.encode('[1]')),
        throwsFormatException,
      );
      expect(() => teamsRecordedEvent([0xff]), throwsFormatException);
    });
  });
}

/// A message action's invoke, [name], for [command], opened on a message.
Map<String, Object?> _messageAction(
  String name, {
  String command = callSettingsCommandId,
}) => {
  ...cardAction(),
  'name': name,
  'value': {
    'commandId': command,
    'commandContext': 'message',
    'messagePayload': {'id': '1730881000000', 'body': <String, Object?>{}},
    'data': {'model': 'opus', 'effort': 'high'},
  },
};

/// The event [d] took; fails the test when it refused.
TeamsEvent _event(TeamsGateDecision d) => switch (d) {
  TeamsActivityTaken(:final event) => event,
  TeamsBodyUndecodable() => fail('the body was undecodable'),
  TeamsActivityRefused(:final refusal) => fail('refused: ${refusal.reason}'),
};

/// The response [d] answers with; fails the test when it refused.
JsonObject? _response(TeamsGateDecision d) => switch (d) {
  TeamsActivityTaken(:final response) => response,
  TeamsBodyUndecodable() => fail('the body was undecodable'),
  TeamsActivityRefused(:final refusal) => fail('refused: ${refusal.reason}'),
};

TeamsGateDecision _gate(
  Map<String, Object?> activity, {
  String? token,
  Map<String, String>? headers,
  TeamsSourceSpec? spec,
  List<int>? body,
}) => teamsGate(
  spec:
      spec ??
      TeamsSourceSpec(
        botAppIds: {appBot},
        tenants: TenantsTaken.only({tenant})!,
        callSettingsDialog: _dialog,
      ),
  keys: keys,
  headers: headers ?? {'Authorization': 'Bearer ${token ?? signedToken()}'},
  body: body ?? utf8.encode(jsonEncode(activity)),
  now: now,
);
