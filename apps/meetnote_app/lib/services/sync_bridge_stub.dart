import '../data/meeting_store.dart';
import 'settings_store.dart';

Future<String> runMeetingSync({
  required MeetingStore repository,
  required SettingsStore settingsStore,
}) async {
  throw UnsupportedError('同步仅支持移动端本地仓库');
}
