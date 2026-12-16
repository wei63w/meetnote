import 'package:material_ui/material_ui.dart';

import '../models/meeting.dart';
import '../theme/meetnote_colors.dart';

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status});

  final MeetingStatus status;

  @override
  Widget build(BuildContext context) {
    final (Color fg, Color bg, Color dot) = switch (status) {
      MeetingStatus.draft => (
          MeetNoteColors.ink3,
          MeetNoteColors.surface2,
          MeetNoteColors.ink3,
        ),
      MeetingStatus.processing => (
          MeetNoteColors.accentDeep,
          MeetNoteColors.accentSoft,
          MeetNoteColors.accent,
        ),
      MeetingStatus.ready => (
          MeetNoteColors.accentDeep,
          MeetNoteColors.accentSoft,
          MeetNoteColors.accent,
        ),
      MeetingStatus.failed => (
          MeetNoteColors.danger,
          const Color(0xFFFFECEC),
          MeetNoteColors.danger,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: MeetNoteColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            status.label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
