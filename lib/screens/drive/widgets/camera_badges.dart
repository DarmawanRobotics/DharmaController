import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart' show categoryLabel;
import '../../../net/webrtc_video.dart';
import '../../../theme/theme.dart';
import '../../../widgets/info_badge.dart';
import '../drive_controller.dart';

/// How the camera picture comes: WebRTC while that plays, else the JPEG frames of the teleop
/// link (also while WebRTC is starting, or after it failed); null with the camera off.
Widget? videoBadge(DriveController c) {
  final s = c.s;
  if (!s.settings.video || !c.client.isLive) return null;
  final webrtc = s.video.renderer != null;
  final trying = s.video.link == VideoLink.connecting;
  return InfoBadge(
    icon: webrtc ? Icons.videocam_rounded : Icons.photo_camera_rounded,
    text: webrtc ? 'WebRTC' : (trying ? 'JPEG · WebRTC…' : 'JPEG'),
    color: webrtc ? Palette.ok : Palette.muted,
  );
}

/// How the picture comes (WebRTC or JPEG), what the robot sees in it: the people in it and the
/// AI's last finding (a tap opens the inspection page).
List<Widget> cameraBadges(DriveController c, {required bool compact, VoidCallback? onOpenPatrol}) {
  final s = c.s;
  final client = c.client;
  final state = client.state;
  final language = s.settings.language;
  final people = state.people;
  final inspection = state.inspection;
  final badges = <Widget>[?videoBadge(c)];
  if (people != null && people.on && people.state == 'running' && people.count != null) {
    final n = people.count!;
    badges.add(
      InfoBadge(
        icon: n > 0 ? Icons.person_rounded : Icons.person_outline_rounded,
        text: compact ? '$n' : (n == 1 ? s.t('person_one') : s.t('people_count', {'n': n})),
        color: n > 0 ? Palette.caution : Palette.muted,
      ),
    );
  }
  final last = inspection?.last;
  if (inspection != null && inspection.on && inspection.state == 'running' && last != null) {
    final what = last.clear ? s.t('cat_none') : categoryLabel(language, last.category);
    final age = last.age;
    badges.add(
      InfoBadge(
        icon: last.clear ? Icons.check_circle_rounded : Icons.report_rounded,
        text: compact || age == null ? what : '$what · ${s.t('ago_s', {'n': age})}',
        color: last.clear ? Palette.ok : (last.reported ? Palette.stop : Palette.caution),
        onTap: compact || !(client.welcome?.has('inspection_set') ?? false) ? null : onOpenPatrol,
      ),
    );
  }
  return badges;
}
