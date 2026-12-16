import '../data/meeting_repository.dart';
import '../data/meeting_store.dart';
import 'settings_store.dart';
import 'sync_service.dart';

Future<String> runMeetingSync({
  required MeetingStore repository,
  required SettingsStore settingsStore,
}) async {
  if (repository is! MeetingRepository) {
    throw UnsupportedError('同步仅支持移动端本地仓库');
  }
  final result = await SyncService(
    repository: repository,
    settingsStore: settingsStore,
  ).syncNow();
  return '已推送 ${result.pushed} 场，拉取 ${result.pulled} 场'
      '${result.conflicts > 0 ? '，冲突 ${result.conflicts}' : ''}';
}
