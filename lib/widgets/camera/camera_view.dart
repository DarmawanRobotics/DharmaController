import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show RTCVideoRenderer, RTCVideoValue, RTCVideoView, RTCVideoViewObjectFit;
import 'package:material_ui/material_ui.dart';

import '../../protocol/messages.dart';
import '../../theme/theme.dart';
import 'camera_backdrop.dart';
import 'dual_view.dart';
import 'tag_painter.dart';

/// Robot camera with the AprilTags it sees: the WebRTC video while it plays, else the JPEG
/// frames. Those are decoded one at a time, newest first, outside the image cache (a cache entry
/// per video frame would only fill memory).
class CameraView extends StatefulWidget {
  const CameraView({
    super.key,
    required this.frames,
    required this.enabled,
    required this.offText,
    required this.waitText,
    this.tags = const [],
    this.people = const [],
    this.webrtc,
    this.fit = BoxFit.cover,
    this.label,
    this.badges = const [],
    this.badgeInset = 8,
    this.split,
    this.zoomable = false,
    this.zoomKey = '',
    this.onZoom,
  });

  final ValueListenable<Uint8List?> frames;
  final bool enabled;
  final String offText;
  final String waitText;
  final List<Tag> tags;

  /// Person boxes drawn over the video.
  final List<PersonBox> people;

  /// The playing WebRTC video; null shows the JPEG frames.
  final RTCVideoRenderer? webrtc;

  /// cover fills the view (cropping); contain shows the whole picture (a 360 view).
  final BoxFit fit;

  /// The camera's name in a corner (which one this is).
  final String? label;

  /// What the robot sees in this picture (people, the AI's last finding), along its bottom.
  final List<Widget> badges;

  /// Room under the badges (a line of figures over the bottom of the big view).
  final double badgeInset;

  /// Two pictures side by side in the frame: their names, left and right.
  final (String, String)? split;

  /// Pinch to zoom into the picture (digital), drag to look around it, double tap: whole again.
  final bool zoomable;

  /// The picture's zoom starts over when this changes (another camera).
  final String zoomKey;

  /// How far the picture is zoomed now (1: whole), as the fingers change it.
  final ValueChanged<double>? onZoom;

  @override
  State<CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<CameraView> {
  ui.Image? _image;
  bool _decoding = false;
  Uint8List? _queued;

  /// Bumped when the video stops, so a decode still running then is thrown away.
  int _generation = 0;

  final _zoom = TransformationController();

  @override
  void initState() {
    super.initState();
    widget.frames.addListener(_onFrame);
  }

  @override
  void didUpdateWidget(CameraView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.zoomKey != widget.zoomKey || (oldWidget.zoomable && !widget.zoomable)) {
      _zoom.value = Matrix4.identity();
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onZoom?.call(1));
    }
    if (oldWidget.frames != widget.frames) {
      oldWidget.frames.removeListener(_onFrame);
      widget.frames.addListener(_onFrame);
    }
  }

  @override
  void dispose() {
    widget.frames.removeListener(_onFrame);
    _zoom.dispose();
    _image?.dispose();
    super.dispose();
  }

  void _onFrame() {
    final jpeg = widget.frames.value;
    if (jpeg == null) {
      _generation++;
      _queued = null;
      setState(() {
        _image?.dispose();
        _image = null;
      });
      return;
    }
    if (_decoding) {
      _queued = jpeg;
      return;
    }
    unawaited(_decode(jpeg));
  }

  Future<void> _decode(Uint8List jpeg) async {
    _decoding = true;
    final generation = _generation;
    ui.Codec? codec;
    try {
      codec = await ui.instantiateImageCodec(jpeg);
      final frame = await codec.getNextFrame();
      if (!mounted || generation != _generation) {
        frame.image.dispose(); // the video stopped meanwhile
      } else {
        setState(() {
          _image?.dispose();
          _image = frame.image;
        });
      }
    } on Exception {
      // a broken JPEG: skip the frame
    } finally {
      codec?.dispose();
      _decoding = false;
    }
    final next = _queued;
    _queued = null;
    if (next != null && mounted) unawaited(_decode(next));
  }

  @override
  Widget build(BuildContext context) {
    final webrtc = widget.webrtc;
    if (widget.enabled && webrtc != null) return _webrtc(webrtc);
    final image = _image;
    if (!widget.enabled || image == null) {
      return CameraBackdrop(text: widget.enabled ? widget.waitText : widget.offText);
    }
    final size = Size(image.width.toDouble(), image.height.toDouble());
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        _zoomed(
          Stack(
            fit: StackFit.expand,
            children: [
              if (widget.split != null)
                CustomPaint(painter: DualPainter(image))
              else
                RawImage(image: image, fit: widget.fit, filterQuality: FilterQuality.medium),
              if (widget.split == null && (widget.tags.isNotEmpty || widget.people.isNotEmpty))
                CustomPaint(painter: TagPainter(widget.tags, size, widget.people, widget.fit)),
            ],
          ),
        ),
        if (widget.split != null) SplitNames(names: widget.split!),
        ?_label(),
        ?_badges(),
      ],
    );
  }

  /// The WebRTC video, cropped like the JPEG frames (cover), with the tags over it.
  Widget _webrtc(RTCVideoRenderer renderer) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _zoomed(
          RTCVideoView(
            renderer,
            objectFit: widget.fit == BoxFit.contain
                ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
                : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          ),
        ),
        if (widget.tags.isNotEmpty || widget.people.isNotEmpty)
          ValueListenableBuilder<RTCVideoValue>(
            valueListenable: renderer,
            builder: (context, value, _) {
              final size = Size(value.width, value.height); // the robot sends it unrotated
              return size.isEmpty
                  ? const SizedBox.shrink()
                  : CustomPaint(painter: TagPainter(widget.tags, size, widget.people, widget.fit));
            },
          ),
        ?_label(),
        ?_badges(),
      ],
    );
  }

  /// The picture inside a pinch zoom when [CameraView.zoomable].
  Widget _zoomed(Widget picture) {
    if (!widget.zoomable) return picture;
    return GestureDetector(
      onDoubleTap: () {
        _zoom.value = Matrix4.identity();
        widget.onZoom?.call(1);
      },
      child: InteractiveViewer(
        transformationController: _zoom,
        minScale: 1,
        maxScale: 6,
        clipBehavior: Clip.hardEdge,
        onInteractionUpdate: (_) => widget.onZoom?.call(_zoom.value.getMaxScaleOnAxis()),
        child: SizedBox.expand(child: picture),
      ),
    );
  }

  Widget? _badges() {
    if (widget.badges.isEmpty) return null;
    return Positioned(
      left: 8,
      right: 8,
      bottom: widget.badgeInset,
      child: Wrap(spacing: 6, runSpacing: 6, children: widget.badges),
    );
  }

  /// The camera's name, small in the top left corner.
  Widget? _label() {
    final label = widget.label;
    if (label == null || label.isEmpty) return null;
    return Positioned(
      left: 8,
      top: 8,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: Palette.shade.withAlpha(0xB3),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.videocam_rounded, size: 11, color: Palette.stop),
              const SizedBox(width: 4),
              Text(label.toUpperCase(), style: Txt.micro.copyWith(color: Palette.text)),
            ],
          ),
        ),
      ),
    );
  }
}
