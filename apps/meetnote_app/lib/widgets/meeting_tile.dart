import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/meeting.dart';
import '../theme/meetnote_colors.dart';
import '../utils/format.dart';
import 'status_chip.dart';

class MeetingTile extends StatelessWidget {
  const MeetingTile({
    super.key,
    required this.meeting,
    required this.onTap,
  });

  final Meeting meeting;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: MeetNoteColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: MeetNoteColors.line),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0F0E1525),
                blurRadius: 18,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meeting.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: MeetNoteColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${formatMeetingWhen(meeting.startedAt)}  ·  ${formatDuration(meeting.duration)}',
                      style: const TextStyle(
                        color: MeetNoteColors.ink3,
                        fontSize: 13,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              StatusChip(status: meeting.status),
            ],
          ),
        ),
      ),
    );
  }
}
