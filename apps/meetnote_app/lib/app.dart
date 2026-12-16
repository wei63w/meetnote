import 'package:material_ui/material_ui.dart';

import 'data/meeting_store.dart';
import 'screens/meeting_list_screen.dart';
import 'services/settings_store.dart';
import 'theme/meetnote_theme.dart';

class MeetNoteApp extends StatelessWidget {
  const MeetNoteApp({
    super.key,
    required this.repository,
    required this.settingsStore,
  });

  final MeetingStore repository;
  final SettingsStore settingsStore;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MeetNote',
      debugShowCheckedModeBanner: false,
      theme: MeetNoteTheme.light(),
      home: MeetingListScreen(
        repository: repository,
        settingsStore: settingsStore,
      ),
    );
  }
}
