/// The fields of a Teams message no layout may open to a connector.
library;

import 'teams_layouts.dart' show teamsCardBodyPlace;

/// Every field of a Bot Connector message or of an Adaptive Card that says
/// where a message goes, who sees it, who is told of it, who it is from or
/// what kind of message it is, in lower case, since Teams may read a name in
/// any. A layout fixes each of these, has the conversation pin it, or leaves
/// it out: nothing else stops a connector's contents from routing a message.
const teamsFieldsNeverAPlace = {
  // Where it goes.
  'conversation',
  'serviceurl',
  'channelid',
  'replytoid',
  'relatesto',
  'id',
  // Which message a change replaces. Teams takes it in the address, or as the
  // body's own `id`.
  'activityid',
  // Who sees it, or is told of it. `channelData` also says who it is from
  // (`onBehalfOf`), and `msteams` holds a card's mentions. `refresh` shows
  // the people it names another card.
  'recipient',
  'entities',
  'channeldata',
  'msteams',
  'refresh',
  'userids',
  'suggestedactions',
  'summary',
  'importance',
  'deliverymode',
  'expiration',
  // Who it is from.
  'from',
  'onbehalfof',
  // What kind of message it is.
  'type',
  'name',
  'value',
  'action',
  'contenttype',
  'contenturl',
  r'$schema',
  'version',
};

/// The fields that hold some of [teamsFieldsNeverAPlace], in lower case: a
/// layout may have places inside one, but never make a place of one, which
/// would let a connector write those fields itself.
///
/// A list of a card's elements is one, since an element can hold an action,
/// or a card of its own. A post's text needs a whole `body`, so
/// [teamsCardBodyPlace] there is the one exception, and says what it lets out.
const teamsFieldsThatHoldThose = {
  'attachments',
  'content',
  'authentication',
  'card',
  'actions',
  'selectaction',
  'inlineaction',
  'fallback',
  'body',
  'items',
  'columns',
  'rows',
  'cells',
  'inlines',
  'images',
  'pages',
  // An action's, which holds `msteams`: what a press sends, and as whom.
  'data',
};
