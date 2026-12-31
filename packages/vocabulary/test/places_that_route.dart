/// Finds a layout's places that would let a connector route a message.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_teams_vocabulary/is_teams_vocabulary.dart';

/// The keys of [shape]'s body that open a field of [teamsFieldsNeverAPlace],
/// at any depth, or make a place of one of [teamsFieldsThatHoldThose].
List<String> placesThatRoute(PostShape shape) => switch (shape) {
  OrdinaryPostShape(:final body) || LiveTextShape(:final body) => _in(body),
  // None can hold a place, by type.
  ApprovalCardShape() || AnsweredCardShape() || NoticeShape() => const [],
};

List<String> _in(ListEntry<InAPost> entry) => switch (entry) {
  ObjectPart<InAPost>(:final fields) => [
    for (final MapEntry(:key, value: field) in fields.entries)
      if (teamsFieldsNeverAPlace.contains(key.toLowerCase())
          ? _hasAPlace(field.whenThere)
          : teamsFieldsThatHoldThose.contains(key.toLowerCase()) &&
                _isAPlace(field.whenThere) &&
                !_isTheCardBody(key, field))
        key
      else
        ..._in(field.whenThere),
  ],
  ListPart<InAPost>(:final entries) => [
    for (final entry in entries) ..._in(entry),
  ],
  _ => const [],
};

/// Whether [field], at [key], is the one place let out: a card's whole body.
bool _isTheCardBody(String key, MessageField<InAPost> field) =>
    key == 'body' &&
    field is PlacePart &&
    field.name == teamsCardBodyPlace &&
    field.takes == PlaceTakes.json;

/// Whether [entry] is a place, or a list with an item that is one.
bool _isAPlace(ListEntry<InAPost> entry) =>
    entry is PlacePart ||
    entry is ListPart<InAPost> && entry.entries.any(_isAPlace);

bool _hasAPlace(ListEntry<InAPost> entry) => switch (entry) {
  PlacePart() => true,
  ObjectPart<InAPost>(:final fields) => fields.values.any(
    (field) => _hasAPlace(field.whenThere),
  ),
  ListPart<InAPost>(:final entries) => entries.any(_hasAPlace),
  _ => false,
};
