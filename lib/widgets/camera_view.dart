import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show RTCVideoRenderer, RTCVideoValue, RTCVideoView, RTCVideoViewObjectFit;

import '../protocol/messages.dart';
import '../theme.dart';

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
      return _Backdrop(text: widget.enabled ? widget.waitText : widget.offText);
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
                CustomPaint(painter: _DualPainter(image))
              else
                RawImage(image: image, fit: widget.fit, filterQuality: FilterQuality.medium),
              if (widget.split == null && (widget.tags.isNotEmpty || widget.people.isNotEmpty))
                CustomPaint(painter: _TagPainter(widget.tags, size, widget.people, widget.fit)),
            ],
          ),
        ),
        if (widget.split != null) _SplitNames(names: widget.split!),
        ?_label(),
        ?_badges(),
        ?_zoomLevel(),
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
                  : CustomPaint(painter: _TagPainter(widget.tags, size, widget.people, widget.fit));
            },
          ),
        ?_label(),
        ?_badges(),
        ?_zoomLevel(),
      ],
    );
  }

  /// The picture inside a pinch zoom when [CameraView.zoomable].
  Widget _zoomed(Widget picture) {
    if (!widget.zoomable) return picture;
    return GestureDetector(
      onDoubleTap: () => _zoom.value = Matrix4.identity(),
      child: InteractiveViewer(
        transformationController: _zoom,
        minScale: 1,
        maxScale: 6,
        clipBehavior: Clip.hardEdge,
        onInteractionUpdate: (_) => setState(() {}),
        child: SizedBox.expand(child: picture),
      ),
    );
  }

  /// How far the picture is zoomed, while it is.
  Widget? _zoomLevel() {
    if (!widget.zoomable) return null;
    final scale = _zoom.value.getMaxScaleOnAxis();
    if (scale < 1.05) return null;
    return Positioned(
      right: 8,
      top: 8,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xB3000000),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text('${scale.toStringAsFixed(1)}×', style: Txt.figure.copyWith(fontSize: 12)),
        ),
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
            color: const Color(0xB3000000),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.videocam_rounded, size: 11, color: Palette.stop),
              const SizedBox(width: 4),
              Text(label.toUpperCase(), style: Txt.micro.copyWith(color: Palette.text)),
            ],
          ),
        ),
      ),
    );
  }
}

/// AprilTag outlines and ids and person boxes over the video, cropped the way BoxFit.cover
/// crops the frame.
class _TagPainter extends CustomPainter {
  _TagPainter(this.tags, this.imageSize, [this.people = const [], this.fit = BoxFit.cover]);

  final BoxFit fit;
  final List<Tag> tags;
  final List<PersonBox> people;
  final Size imageSize;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || imageSize.isEmpty) return;
    final fitted = applyBoxFit(fit, imageSize, size);
    final source = Alignment.center.inscribe(fitted.source, Offset.zero & imageSize);
    final shown = Alignment.center.inscribe(fitted.destination, Offset.zero & size);
    Offset toView(double fx, double fy) => Offset(
      shown.left + (fx * imageSize.width - source.left) * shown.width / source.width,
      shown.top + (fy * imageSize.height - source.top) * shown.height / source.height,
    );
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..color = Palette.auto;
    for (final tag in tags) {
      final c = tag.corners;
      final corners = [for (var i = 0; i < 4; i++) toView(c[2 * i], c[2 * i + 1])];
      canvas.drawPath(Path()..addPolygon(corners, true), outline);
      final top = corners.reduce((a, b) => a.dy <= b.dy ? a : b);
      final bottom = corners.reduce((a, b) => a.dy >= b.dy ? a : b);
      _label(canvas, 'ID ${tag.id}', top, bottom);
    }
    final person = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Palette.caution;
    for (final p in people) {
      final a = toView(p.x1, p.y1), b = toView(p.x2, p.y2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromPoints(a, b), const Radius.circular(4)),
        person,
      );
      final left = Offset(a.dx < b.dx ? a.dx : b.dx, a.dy < b.dy ? a.dy : b.dy);
      final under = Offset(left.dx, a.dy > b.dy ? a.dy : b.dy);
      _label(canvas, '${(p.score * 100).round()}%', left, under, Palette.caution);
    }
  }

  /// The id above the tag, or under it when the tag is at the top edge.
  void _label(Canvas canvas, String text, Offset top, Offset bottom, [Color color = Palette.auto]) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: Txt.label.copyWith(color: Palette.night),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width + 10, height = painter.height + 4;
    var box = Rect.fromLTWH(top.dx, top.dy - height - 4, width, height);
    if (box.top < 4) box = Rect.fromLTWH(bottom.dx, bottom.dy + 4, width, height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(4)),
      Paint()..color = color,
    );
    painter.paint(canvas, box.topLeft + const Offset(5, 2));
    painter.dispose();
  }

  @override
  bool shouldRepaint(_TagPainter old) =>
      old.tags != tags || old.people != people || old.imageSize != imageSize;
}

/// Dark floor grid shown when there is no video.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GridPainter(),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_off_rounded, color: Palette.muted, size: 28),
            const SizedBox(height: 8),
            Text(text, style: Txt.small),
          ],
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Palette.night);
    final line = Paint()
      ..color = const Color(0x12FFFFFF)
      ..strokeWidth = 1;
    const step = 48.0;
    for (var x = size.width / 2 % step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var y = size.height / 2 % step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_GridPainter oldDelegate) => false;
}

/// A side-by-side frame shown full screen: its left picture fills the left half of the view and
/// its right picture the right half, each cropped to fill (as BoxFit.cover).
class _DualPainter extends CustomPainter {
  _DualPainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final half = image.width / 2;
    final paint = Paint()..filterQuality = FilterQuality.medium;
    for (var i = 0; i < 2; i++) {
      final source = Rect.fromLTWH(i * half, 0, half, image.height.toDouble());
      final target = Rect.fromLTWH(i * size.width / 2, 0, size.width / 2, size.height);
      final fitted = applyBoxFit(BoxFit.cover, source.size, target.size);
      final from = Alignment.center.inscribe(fitted.source, source);
      canvas.drawImageRect(image, from, target, paint);
    }
    // a hairline between the two
    canvas.drawRect(
      Rect.fromLTWH(size.width / 2 - 1, 0, 2, size.height),
      Paint()..color = const Color(0xCC000000),
    );
  }

  @override
  bool shouldRepaint(_DualPainter old) => old.image != image;
}

/// The names of the two pictures of a side-by-side frame, over the top middle of each half.
class _SplitNames extends StatelessWidget {
  const _SplitNames({required this.names});

  final (String, String) names;

  @override
  Widget build(BuildContext context) {
    Widget name(String text) => Expanded(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 40),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xB3000000),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(text.toUpperCase(), style: Txt.micro.copyWith(color: Palette.text)),
          ),
        ),
      ),
    );
    return IgnorePointer(child: Row(children: [name(names.$1), name(names.$2)]));
  }
}
