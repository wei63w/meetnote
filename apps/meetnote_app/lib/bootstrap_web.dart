import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'data/remote_meeting_repository.dart';
import 'services/settings_store.dart';

void start() {
  WidgetsFlutterBinding.ensureInitialized();
  final settingsStore = SettingsStore();
  runApp(
    MeetNoteApp(
      repository: RemoteMeetingRepository(settingsStore: settingsStore),
      settingsStore: settingsStore,
    ),
  );
}
