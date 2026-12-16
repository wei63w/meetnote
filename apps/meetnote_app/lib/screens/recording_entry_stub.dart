import 'package:material_ui/material_ui.dart';

import '../data/meeting_store.dart';
import '../models/meeting.dart';

Future<Meeting?> openRecordingScreen(
  BuildContext context, {
  required MeetingStore repository,
}) async {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('网页端请使用「导入音频」，浏览器录音不作为主路径')),
  );
  return null;
}
