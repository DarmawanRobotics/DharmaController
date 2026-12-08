import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The robot's gaits and its speed gears, each with a glyph of its own ([GaitGlyph]). Each names
/// the robot commands that switch to it; their actions carry it (lib/robots/robot_actions.dart).
enum Gait {
  /// The normal walk on flat ground (S10 `flat_gait`, X30 `gait_walk`).
  flat,

  /// The vendor's regular walk (S10 and M20 `basic_gait`): the walk on the flat, with an R.
  basic,

  /// Climbing stairs (S10 `stairs_gait`, X30 `gait_stair`).
  stairs,

  /// The vendor's regular stairs gait (S10 `stairs_regular_gait`): the stairs, with an R.
  regularStairs,

  /// Stepping up onto obstacles much higher than a step (M20 S `high_obstacle_gait`).
  highObstacle,

  /// Walking up an incline (X30 `gait_slope`).
  slope,

  /// Off-road: uneven or rocky ground (X30 `gait_off_road`).
  rough,

  /// Walking quietly (X30 `gait_silent`).
  silent,

  /// A low crawl, the body close to the ground (`crawl_forward`).
  crawl,

  /// The first speed gear (`slow_speed`): one speed line behind the dog.
  slow,

  /// The second speed gear (`normal_speed`): two speed lines.
  normal,

  /// The third speed gear (`fast_speed`): three speed lines.
  fast,

  /// Any other gait the robot offers: a command named `*_gait` or `gait_*` that the app does not
  /// know (lib/robots/robot_actions.dart). The walk on a row of dots: on any ground.
  other;

  /// This gait's glyph in [color], [height] tall: what an action's tile draws for its icon.
  Widget glyph(Color color, double height) => GaitGlyph(this, color: color, height: height);
}

/// The glyph of a [gait], [height] tall and [GaitPainter.aspectRatio] times as wide, in one
/// [color]: where a tile would show an icon.
class GaitGlyph extends StatelessWidget {
  const GaitGlyph(this.gait, {super.key, required this.color, this.height = 20});

  final Gait gait;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(height * GaitPainter.aspectRatio, height),
    painter: GaitPainter(gait, color),
  );
}

/// The glyph of a [Gait]: a robot dog seen from the side, facing right, on the ground of the gait
/// or beside its sign. A pictogram in one colour, like a road sign: a solid body, a boxy head with
/// the camera as a hole in it and a lidar on the back, the near legs as thick rounded strokes (the
/// front knees bent backwards, the hind knees forwards, as on these robots), the ground as a bold
/// line. Besides the dog, each gait has one sign: a floor, steps, a ramp, rocks, a muted speaker,
/// a low ceiling, one to three speed lines, a tall block, or a row of dots for any other gait. The
/// vendor's regular gaits are the floor and the steps with an R.
///
/// Drawn on a 28 x 20 grid, scaled to fit the size it is given and centred in it: give it
/// [aspectRatio] times as much width as height. It reads from 16 px tall.
class GaitPainter extends CustomPainter {
  GaitPainter(this.gait, this.color);

  /// The gait whose glyph this paints.
  final Gait gait;

  /// The glyph's one colour: the tile's tint, or muted when the tile is off.
  final Color color;

  /// The glyph's width over its height.
  static const aspectRatio = _gridWidth / _gridHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.width / _gridWidth, size.height / _gridHeight);
    if (unit <= 0) return;
    // a see-through colour is laid on the glyph as a whole, drawn opaque: parts that overlap (a
    // leg on the body) do not show darker where they meet
    final seeThrough = color.a < 1;
    if (seeThrough) {
      canvas.saveLayer(Offset.zero & size, Paint()..color = Color.fromRGBO(0, 0, 0, color.a));
    }
    canvas
      ..save()
      ..translate((size.width - _gridWidth * unit) / 2, (size.height - _gridHeight * unit) / 2)
      ..scale(unit);
    _Glyph(canvas, color.withValues(alpha: 1)).draw(gait);
    canvas.restore();
    if (seeThrough) canvas.restore();
  }

  @override
  bool shouldRepaint(GaitPainter old) => old.gait != gait || old.color != color;
}

/// The grid the glyphs are drawn on.
const _gridWidth = 28.0, _gridHeight = 20.0;

/// The strokes, in grid units: they keep their width whatever the dog's size.
const _leg = 2.0, _ground = 2.0;

/// The R's strokes, thinner than the lines: its bowl stays open at 16 px.
const _letter = 1.6;

/// How far a foot's round end stands off the ground line.
const _air = 0.5;

/// How far above the ground line's middle a foot's middle is.
const _lift = _ground / 2 + _air + _leg / 2;

/// Where every flat ground line starts and ends: each glyph's floor is as wide.
const _left = 1.6, _right = 26.4;

/// The dog at size 1 (the glyphs draw it a little larger or smaller, to fill their box), from
/// the middle of its body, x forward and y down. Thigh and shank are [_bone] long each, and a
/// foot stands [_stand] below its hip: the knee is then bent square, as these robots stand. The
/// head stands [_head] above the back, the lidar's top [_lidar] above the body's middle.
const _hindHip = Offset(-5.3, 0.6), _frontHip = Offset(4.1, 0.6);
const _bone = 4.2, _stand = 5.9, _head = 0.8, _lidar = 3.2;

/// Draws one glyph on the grid, in [ink].
class _Glyph {
  _Glyph(this.canvas, this.ink);

  final Canvas canvas;
  final Color ink;

  Paint get _fill => Paint()..color = ink;

  Paint _stroke(double width, {StrokeJoin join = StrokeJoin.round}) => Paint()
    ..color = ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = join
    // a sharp corner stays sharp, but no spike grows out of it
    ..strokeMiterLimit = 2.2;

  void draw(Gait gait) {
    switch (gait) {
      case Gait.flat:
        _flat();
      case Gait.basic:
        _basic();
      case Gait.stairs:
        _stairs();
      case Gait.regularStairs:
        _regularStairs();
      case Gait.highObstacle:
        _highObstacle();
      case Gait.slope:
        _slope();
      case Gait.rough:
        _rough();
      case Gait.silent:
        _silent();
      case Gait.crawl:
        _crawl();
      case Gait.slow:
        _moving(1);
      case Gait.normal:
        _moving(2);
      case Gait.fast:
        _moving(3);
      case Gait.other:
        _other();
    }
  }

  /// A ground line through [points], its corners [join]ed.
  void _line(List<Offset> points, {StrokeJoin join = StrokeJoin.round}) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, _stroke(_ground, join: join));
  }

  /// The height of a ground line through [points] at [x].
  static double _surface(List<Offset> points, double x) {
    for (var i = 1; i < points.length; i++) {
      final a = points[i - 1], b = points[i];
      if (x <= b.dx && b.dx > a.dx) return a.dy + (b.dy - a.dy) * (x - a.dx) / (b.dx - a.dx);
    }
    return points.last.dy;
  }

  // the gaits -------------------------------------------------------------------------------

  /// Walking on the flat: the near hind foot a little back, the near front one a little ahead.
  void _flat() {
    const floor = 16.6;
    _line(const [Offset(_left, floor), Offset(_right, floor)]);
    _walking(1.2, floor, 12.8);
  }

  /// The vendor's regular walk: the walk on the flat, a smaller dog with an R behind it.
  void _basic() {
    const floor = 16.1;
    _line(const [Offset(_left, floor), Offset(_right, floor)]);
    _walking(0.92, floor, 16.8);
    // level with the dog's body, where the silent gait has its speaker
    _regular(const Offset(2.4, 4.4), 6.4);
  }

  /// Climbing: the hind feet on the floor, the front ones up on the first step.
  void _stairs() {
    const k = 1.15, floor = 18.0, rise = 2.8, run = 4.8, first = 13.4;
    final steps = [const Offset(_left, floor), const Offset(first, floor)];
    for (var i = 1; i <= 3; i++) {
      final x = first + (i - 1) * run;
      steps
        ..add(Offset(x, floor - i * rise))
        ..add(Offset(math.min(x + run, _right), floor - i * rise));
    }
    _line(steps);
    _standing(
      k,
      hind: const Offset(5.2, floor - _lift),
      front: const Offset(15.8, floor - rise - _lift),
    );
  }

  /// The vendor's regular stairs gait: the stairs, an R over the top step.
  void _regularStairs() {
    _stairs();
    _regular(const Offset(22.2, 1.4), 5.8);
  }

  /// Onto a high obstacle: a block much taller than a step, the front feet up on it and the hind
  /// ones on the floor. The dog leans less than its feet do: its legs make up the rest.
  void _highObstacle() {
    const k = 1.0, floor = 17.6, top = 12.2, from = 17.0, to = 23.4;
    _line(const [Offset(_left, floor), Offset(_right, floor)]);
    // a solid block, edged as thick as a ground line: its corners round, its top where a step's
    // ground line would be
    final block = Path()..addRect(const Rect.fromLTRB(from, top, to, floor));
    canvas
      ..drawPath(block, _fill)
      ..drawPath(block, _stroke(_ground));
    _standing(
      k,
      hind: const Offset(5.0, floor - _lift),
      front: const Offset(19.4, top - _lift),
      lean: 0.5,
    );
  }

  /// Up a ramp: the dog leans with it, its feet square to the incline.
  void _slope() {
    const k = 1.15, from = Offset(_left, 18.2), to = Offset(_right, 12.9);
    // a solid wedge, edged as thick as a ground line: its corners round, its top where the line's
    // would be
    final ramp = Path()..addPolygon(const [from, to, Offset(_right, 18.2)], true);
    canvas
      ..drawPath(ramp, _fill)
      ..drawPath(ramp, _stroke(_ground));
    final rise = (to.dy - from.dy) / (to.dx - from.dx);
    final angle = math.atan(-rise);
    final up = Offset(-math.sin(angle), -math.cos(angle));
    Offset foot(double x) => Offset(x, from.dy + (x - from.dx) * rise) + up * _lift;
    _standing(k, hind: foot(6.0), front: foot(17.0));
  }

  /// Over rocks: a few broken slabs with sharp edges, the hind foot up on one, the front one down
  /// on a lower one. The body stays level, as these robots keep it: the legs make up the step.
  void _rough() {
    const k = 1.15;
    const rocks = [
      Offset(_left, 17.0),
      Offset(3.8, 14.2),
      Offset(9.4, 13.5),
      Offset(11.8, 17.4),
      Offset(16.4, 15.6),
      Offset(20.4, 16.4),
      Offset(22.8, 14.2),
      Offset(_right, 17.2),
    ];
    _line(rocks, join: StrokeJoin.miter);
    Offset foot(double x) => Offset(x, _surface(rocks, x) - _lift);
    _standing(k, hind: foot(7.0), front: foot(18.4), lean: 0);
  }

  /// Walking quietly: a loudspeaker with a cross where its sound would be, behind the dog.
  void _silent() {
    const floor = 16.1;
    _line(const [Offset(_left, floor), Offset(_right, floor)]);
    _walking(0.92, floor, 18.6);
    // the speaker and the cross, level with the dog's body
    const middle = 7.6;
    final speaker = Path()
      ..moveTo(1.0, middle - 1.8)
      ..lineTo(2.8, middle - 1.8)
      ..lineTo(5.2, middle - 4.2)
      ..lineTo(5.2, middle + 4.2)
      ..lineTo(2.8, middle + 1.8)
      ..lineTo(1.0, middle + 1.8)
      ..close();
    canvas
      ..drawPath(speaker, _fill)
      ..drawPath(speaker, _stroke(1.0));
    // as wide as every other line, with a clear gap to the speaker and to the dog
    const c = Offset(8.7, middle), arm = 1.0;
    final cross = _stroke(_ground);
    canvas
      ..drawLine(c + const Offset(-arm, -arm), c + const Offset(arm, arm), cross)
      ..drawLine(c + const Offset(-arm, arm), c + const Offset(arm, -arm), cross);
  }

  /// Under a low ceiling: the body near the ground, the knees folded out to the sides.
  void _crawl() {
    const k = 1.2, stand = 3.8, spread = 1.5, floor = 16.8, x = 12.8;
    _line(const [Offset(_left, floor), Offset(_right, floor)]);
    // the ceiling just clears the lidar
    final ceiling = floor - _lift - (stand + _hindHip.dy + _lidar) * k - 0.9 - _ground / 2;
    _line([Offset(_left + 2, ceiling), Offset(_right - 2, ceiling)]);
    const y = floor - _lift;
    _standing(
      k,
      stand: stand,
      head: 0,
      hind: Offset(x + (_hindHip.dx - spread) * k, y),
      front: Offset(x + (_frontHip.dx + spread) * k, y),
    );
  }

  /// A speed gear: the dog with [lines] speed lines behind it, its stride as long as its pace;
  /// the fastest leans into its run.
  void _moving(int lines) {
    const k = 1.15, at = Offset(16.4, 7.6);
    final (back, ahead) = switch (lines) {
      1 => (0.4, 0.5),
      2 => (1.5, 1.7),
      _ => (2.4, 2.8),
    };
    _dog(
      k,
      at,
      lines == 3 ? -4 * math.pi / 180 : 0,
      hind: at + Offset(_hindHip.dx - back, _hindHip.dy + _stand) * k,
      front: at + Offset(_frontHip.dx + ahead, _frontHip.dy + _stand) * k,
    );
    // the lines' ends step back from the dog, top to bottom, clear of its rump and hind foot
    const middle = 10.6, gap = 3.6;
    for (var i = 0; i < lines; i++) {
      final from = i - (lines - 1) / 2;
      final y = middle + from * gap;
      final end = 5.6 - (y - (middle - gap)) * 0.2;
      final long = 1.6 + lines * 0.6 - from.abs() * 0.8;
      _line([Offset(end - long, y), Offset(end, y)]);
    }
  }

  /// Any other gait: the walk on the flat, the floor a row of dots (any ground).
  void _other() {
    const floor = 16.6, dots = 7;
    // as wide as every other floor; the dog a little back from the flat one's place, so that each
    // near foot stands on a dot
    for (var i = 0; i < dots; i++) {
      final x = _left + i * (_right - _left) / (dots - 1);
      canvas.drawCircle(Offset(x, floor), _ground / 2, _fill);
    }
    _walking(1.2, floor, 12.6);
  }

  // the marks -------------------------------------------------------------------------------

  /// An R, the mark of the vendor's regular gaits: the top of its stem at [at], [height] from
  /// there to the stem's foot (the middles of its strokes).
  void _regular(Offset at, double height) {
    final bowl = height * 0.56, round = bowl / 2, reach = at.dx + height * 0.16;
    final r = Path()
      ..moveTo(at.dx, at.dy + height)
      ..lineTo(at.dx, at.dy)
      ..lineTo(reach, at.dy)
      ..arcToPoint(Offset(reach, at.dy + bowl), radius: Radius.circular(round))
      ..lineTo(at.dx, at.dy + bowl)
      ..moveTo(reach, at.dy + bowl)
      ..lineTo(reach + round + 0.4, at.dy + height);
    canvas.drawPath(r, _stroke(_letter));
  }

  // the dog ---------------------------------------------------------------------------------

  /// The dog [k] times its size 1 walking on a floor at [floor], the middle of its body over [x]:
  /// the near hind foot a little back, the near front one a little ahead.
  void _walking(double k, double floor, double x) {
    final y = floor - _lift;
    _standing(
      k,
      hind: Offset(x + (_hindHip.dx - 0.4) * k, y),
      front: Offset(x + (_frontHip.dx + 0.5) * k, y),
    );
  }

  /// The dog [k] times its size 1 on its near feet [hind] and [front] (in the grid), its hips
  /// [stand] above them on average. It leans as its feet do, or [lean] times as much: at 0 it
  /// stays level and its legs make up the difference. [head] is how far its head stands above
  /// its back.
  void _standing(
    double k, {
    required Offset hind,
    required Offset front,
    double stand = _stand,
    double lean = 1,
    double head = _head,
  }) {
    final angle = math.atan2(hind.dy - front.dy, front.dx - hind.dx) * lean;
    final forward = Offset(math.cos(angle), -math.sin(angle));
    final down = Offset(math.sin(angle), math.cos(angle));
    // the body where both hips stand [stand] above their feet, on average
    Offset centre(Offset foot, Offset hip) =>
        foot - down * ((stand + hip.dy) * k) - forward * (hip.dx * k);
    final body = (centre(hind, _hindHip) + centre(front, _frontHip)) / 2;
    _dog(k, body, angle, hind: hind, front: front, head: head);
  }

  /// The dog [k] times its size 1, the middle of its body at [body], turned [angle] radians nose
  /// up, its near legs reaching down to [hind] and [front].
  void _dog(
    double k,
    Offset body,
    double angle, {
    required Offset hind,
    required Offset front,
    double head = _head,
  }) {
    final forward = Offset(math.cos(angle), -math.sin(angle));
    RRect box(double l, double t, double r, double b, double radius) =>
        RRect.fromLTRBR(l * k, t * k, r * k, b * k, Radius.circular(radius * k));
    // the head with the camera's eye as a hole: what is under the glyph shows through it
    final face = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(box(5.6, -2 - head, 9.6, 1.0, 1.1))
      ..addOval(Rect.fromCircle(center: Offset(8.1 * k, (-0.5 - head / 2) * k), radius: 0.65 * k));
    canvas
      ..save()
      ..translate(body.dx, body.dy)
      ..rotate(-angle)
      ..drawRRect(box(-7.6, -2, 6.4, 2, 1.5), _fill)
      ..drawPath(face, _fill)
      // the lidar on the back
      ..drawRRect(box(-4.0, -_lidar, -1.0, -1.0, 0.5), _fill)
      ..restore();

    final down = Offset(math.sin(angle), math.cos(angle));
    Offset place(Offset local) => body + forward * (local.dx * k) + down * (local.dy * k);
    void leg(Offset hipLocal, Offset foot, {required bool front}) {
      final hip = place(hipLocal);
      final knee = _knee(hip, foot, _bone * k, front ? -forward : forward);
      final path = Path()
        ..moveTo(hip.dx, hip.dy)
        ..lineTo(knee.dx, knee.dy)
        ..lineTo(foot.dx, foot.dy);
      canvas.drawPath(path, _stroke(_leg));
    }

    leg(_hindHip, hind, front: false);
    leg(_frontHip, front, front: true);
  }

  /// The knee of a leg from [hip] to [foot], thigh and shank [bone] long, bent towards [side].
  static Offset _knee(Offset hip, Offset foot, double bone, Offset side) {
    final reach = foot - hip;
    final along = reach / reach.distance;
    final half = math.min(reach.distance / 2, bone - 0.01);
    final out = math.sqrt(bone * bone - half * half);
    var normal = Offset(-along.dy, along.dx);
    if (normal.dx * side.dx + normal.dy * side.dy < 0) normal = -normal;
    return hip + along * half + normal * out;
  }
}
