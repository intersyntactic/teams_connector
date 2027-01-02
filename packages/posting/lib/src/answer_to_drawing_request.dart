/// The drawing of a post as the shared drawing loop asks for it.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AnswerToDrawingRequest;
import 'package:is_flight_director_entries/is_flight_director_entries.dart'
    show DrawingRequest;
import 'package:is_node_vocabulary/is_node_vocabulary.dart' show EntryId;

import 'teams_post_drawing.dart';

/// [drawTeamsPost]'s answer to [request], the logbook's entry [id]. The loop
/// sends this to an isolate for each post, so it stays a top-level function,
/// which holds nothing.
AnswerToDrawingRequest answerTo(DrawingRequest request, EntryId id) =>
    drawTeamsPost(
      trajectory: request.trajectory,
      drawingRequest: id,
      shape: request.shape,
      to: request.to,
      content: request.content,
    );
