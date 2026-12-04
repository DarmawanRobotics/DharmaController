import 'package:material_ui/material_ui.dart';

import '../../../app/app_settings.dart';
import '../../../app/services.dart';
import '../../../net/webrtc_video.dart';
import '../../../theme/theme.dart';

/// How the camera arrives now: WebRTC, or JPEG frames over the teleop link.
class VideoStatus extends StatelessWidget {
  const VideoStatus({super.key, required this.services});

  final Services services;

  AppSettings get _settings => services.settings;
  String t(String key, [Map<String, Object> args = const {}]) => services.t(key, args);

  @override
  Widget build(BuildContext context) {
    final video = services.video;
    final client = services.client;
    return ListenableBuilder(
      listenable: Listenable.merge([video, client]),
      builder: (context, _) {
        final String? text = !_settings.video || !client.isLive
            ? null
            : switch (video.link) {
                VideoLink.playing => t('video_webrtc'),
                VideoLink.connecting => t('video_connecting'),
                VideoLink.failed => t('video_failed', {'why': video.error}),
                VideoLink.off => client.welcome?.video == null ? t('video_jpeg') : null,
              };
        if (text == null) return const SizedBox.shrink();
        final color = video.link == VideoLink.failed ? Palette.caution : Palette.muted;
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(text, style: Txt.small.copyWith(color: color)),
        );
      },
    );
  }
}
