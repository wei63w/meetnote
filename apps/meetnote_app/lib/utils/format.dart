import 'package:intl/intl.dart';

String formatDuration(Duration value) {
  final totalSeconds = value.inSeconds.clamp(0, 359999);
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(hours)}:${two(minutes)}:${two(seconds)}';
}

String formatMeetingWhen(DateTime value) {
  final now = DateTime.now();
  final local = value.toLocal();
  final sameDay =
      now.year == local.year && now.month == local.month && now.day == local.day;
  if (sameDay) {
    return '今天 ${DateFormat('HH:mm').format(local)}';
  }
  return DateFormat('M月d日 · HH:mm').format(local);
}

String defaultMeetingTitle(DateTime value) {
  return DateFormat('M月d日 HH:mm').format(value.toLocal());
}
