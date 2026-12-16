import 'package:material_ui/material_ui.dart';

import '../data/meeting_store.dart';
import '../models/meeting.dart';
import 'recording_screen.dart';

Future<Meeting?> openRecordingScreen(
  BuildContext context, {
  required MeetingStore repository,
}) {
  return Navigator.of(context).push<Meeting>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => RecordingScreen(repository: repository),
    ),
  );
}
