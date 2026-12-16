/// Nakshi kantha, sewn one thread at a time. The same stitches as web/src/stitch, worked out in plain
/// Dart so it can run away from the screen. Nothing here draws: it returns the threads to lay.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'digits.dart';
import 'field.dart';

const cloth = 0xFF232C9C;
const deep = 0xFF181E70;
const gold = 0xFFFFB21A;
const rose = 0xFFFF6A9A;
const white = 0xFFFFFFFF;
const _night = 0xFF101450;
const _thread = 0xFF8E97FF;
const _farThread = 0xFF3640B4;

/// What a piece of cloth holds. Each sits where its widget is, and the rounds echo around it.
sealed class Art {
  const Art();

  /// Two arts with the same key are sewn the same way.
  String get key;
}

/// Kept free of stitches, so the text on it can be read.
class Quiet extends Art {
  const Quiet();
  @override
  String get key => 'quiet';
}

/// A face in profile with a lotus in its mind.
class Face extends Art {
  const Face();
  @override
  String get key => 'face';
}

const petals = 8;

/// Petals still to come are only outlined.
class Lotus extends Art {
  const Lotus({this.done = petals});
  final int done;
  @override
  String get key => 'lotus$done';
}

class Numeral extends Art {
  const Numeral(this.number);
  final int number;
  @override
  String get key => 'numeral$number';
}

/// The thread of a chamber's queue, pulled through as far as the serial being seen.
class Queue extends Art {
  const Queue({required this.now, required this.you, required this.ahead});
  final int now;
  final int you;
  final int ahead;
  @override
  String get key => 'queue$now/$you/$ahead';
}

/// A thread running down past each step of a job.
class Steps extends Art {
  const Steps({required this.done, required this.total});
  final int done;
  final int total;
  @override
  String get key => 'steps$done/$total';
}

enum Picture { record, capsule, calendar, chat, search, parcel, person }

class Sewn extends Art {
  const Sewn(this.picture);
  final Picture picture;
  @override
  String get key => picture.name;
}

typedef Piece = (Rect box, Art art);
typedef Scene = ({double width, double height, List<Piece> pieces});

/// Something to draw, in order.
sealed class Layer {}

/// Six numbers a thread: both ends, its width and how dark its shadow is.
class Threads extends Layer {
  final _numbers = <double>[];
  final colours = <int>[];
  late final lines = Float32List.fromList(_numbers);
}

/// A patch of cloth laid on top, with its own shadow.
class Cut extends Layer {
  Cut(this.outline, this.colour, {required this.blur, required this.drop});
  final List<Offset> outline;
  final int colour;
  final double blur;
  final double drop;
}

List<Layer> sew(Scene scene) => (_Needle(scene)..sewAll()).layers;

int mix(int from, int to, double amount) {
  final t = amount.clamp(0.0, 1.0);
  var out = 0xFF;
  for (final shift in const [16, 8, 0]) {
    final a = (from >> shift) & 0xFF;
    final b = (to >> shift) & 0xFF;
    out = out * 256 + (a + (b - a) * t).round();
  }
  return out;
}

/// A smooth curve through a few points.
List<Offset> _spline(List<Offset> points, {bool closed = true}) {
  final n = points.length;
  Offset get(int k) => closed ? points[(k + n) % n] : points[k.clamp(0, n - 1)];
  final out = <Offset>[];
  for (var i = 0; i < (closed ? n : n - 1); i++) {
    final (a, b, c, d) = (get(i - 1), get(i), get(i + 1), get(i + 2));
    for (var step = 0; step < 20; step++) {
      final t = step / 20;
      out.add((b * 2 +
              (c - a) * t +
              (a * 2 - b * 5 + c * 4 - d) * (t * t) +
              (b * 3 - a - c * 3 + d) * (t * t * t)) *
          0.5);
    }
  }
  if (!closed) out.add(points.last);
  return out;
}

List<Offset> _circle(Offset centre, double r) =>
    [for (var i = 0; i <= 72; i++) centre + Offset.fromDirection(i / 72 * 2 * math.pi, r)];

List<Offset> _rounded(double x, double y, double w, double h, double r) => [
      for (final (cx, cy, from) in [
        (x + w - r, y + r, -1),
        (x + w - r, y + h - r, 0),
        (x + r, y + h - r, 1),
        (x + r, y + r, 2),
      ])
        for (var i = 0; i <= 10; i++) Offset(cx, cy) + Offset.fromDirection((from + i / 10) * math.pi / 2, r),
    ];

List<Offset> _pairs(List<num> flat) =>
    [for (var i = 0; i < flat.length; i += 2) Offset(flat[i].toDouble(), flat[i + 1].toDouble())];

/// The number as outlines, as large as fits in the middle of its box.
Shape _digits(int number, Rect box) {
  final shape = <List<Offset>>[];
  var pen = 0;
  for (final digit in '$number'.codeUnits) {
    final (advance, outlines) = digitOutlines[digit - 48];
    for (final outline in outlines) {
      shape.add([for (final p in _pairs(outline)) p + Offset(pen.toDouble(), 0)]);
    }
    pen += advance;
  }
  final ink = boundsOf(shape);
  final scale = math.min(box.width / ink.width, box.height / ink.height);
  return [
    for (final outline in shape) [for (final p in outline) box.center + (p - ink.center) * scale],
  ];
}

/// A face in profile, looking left, in a 640 by 800 box.
const _face = [
  335, 28, 250, 38, 180, 74, 138, 128, 122, 180, 113, 214, 121, 240, 112, 268, 94, 300, 66, 334, 64, 350, 88, 360, //
  106, 368, 99, 384, 88, 397, 96, 410, 103, 414, 93, 425, 95, 440, 109, 452, 106, 472, 110, 498, 132, 520, 172, 526,
  214, 530, 244, 556, 254, 600, 244, 648, 196, 692, 110, 730, 40, 790, 10, 900, 660, 900, 645, 800, 600, 730, 520,
  690, 478, 640, 468, 580, 486, 520, 524, 452, 548, 370, 552, 280, 532, 190, 488, 110, 418, 50,
];
const _faceRounds = [
  white, white, rose, gold, 0xFFC9CEFC, _thread, 0xFF7A84F5, 0xFF6A74EC, 0xFF5A64DC, //
];

({double scale, List<Offset> outline, Offset centre, double bloom}) _facePlace(Rect box) {
  final scale = box.width / 640;
  return (
    scale: scale,
    outline: [for (final p in _spline(_pairs(_face))) box.topLeft + p * scale],
    centre: box.topLeft + const Offset(345, 228) * scale,
    bloom: 112 * scale,
  );
}

List<Offset> _tilted(List<Offset> points) {
  final (c, s) = (math.cos(-0.7), math.sin(-0.7));
  return [
    for (final p in points)
      Offset(50 + (p.dx - 50) * c - (p.dy - 50) * s, 50 + (p.dx - 50) * s + (p.dy - 50) * c),
  ];
}

/// Small pictures in satin stitch, each in a 100 by 100 box: the outline, its colour and the thread's angle.
final _pictures = <Picture, List<(List<Offset>, int, double)>>{
  Picture.record: [
    (_rounded(18, 4, 64, 92, 8), white, -0.4),
    (_rounded(44, 17, 12, 36, 2), rose, 0.5),
    (_rounded(32, 29, 36, 12, 2), rose, 0.5),
    (_rounded(30, 65, 40, 6, 2), cloth, 0.2),
    (_rounded(30, 77, 26, 6, 2), cloth, 0.2),
  ],
  Picture.capsule: [
    (_tilted(_rounded(2, 28, 96, 44, 22)), white, 0.9),
    // The two left corners of the same capsule, closed straight down the middle
    (_tilted([..._rounded(2, 28, 96, 44, 22).skip(22), const Offset(50, 28), const Offset(50, 72)]), gold, 0.9),
  ],
  Picture.calendar: [
    (_rounded(8, 14, 84, 80, 10), white, -0.4),
    (_rounded(8, 14, 84, 24, 9), rose, 0.5),
    (_rounded(24, 4, 10, 20, 4), gold, 0.2),
    (_rounded(66, 4, 10, 20, 4), gold, 0.2),
    (_rounded(50, 56, 26, 24, 4), gold, 0.9),
  ],
  Picture.chat: [
    (_rounded(24, 6, 74, 54, 18), rose, 0.5),
    (_pairs([10, 66, 40, 66, 12, 98]), white, -0.4),
    (_rounded(2, 32, 74, 50, 17), white, -0.4),
    for (final x in [21.0, 39.0, 57.0]) (_circle(Offset(x, 57), 6), cloth, 0.2),
  ],
  Picture.search: [
    (_pairs([58, 70, 70, 58, 98, 86, 86, 98]), gold, -0.2),
    (_circle(const Offset(40, 40), 38), white, -0.4),
    (_circle(const Offset(40, 40), 25), deep, 0.5),
    (_rounded(34, 25, 12, 30, 2), rose, 0.5),
    (_rounded(25, 34, 30, 12, 2), rose, 0.5),
  ],
  Picture.parcel: [
    (_rounded(6, 26, 88, 68, 6), gold, -0.4),
    (_rounded(2, 10, 96, 24, 6), rose, 0.5),
    (_rounded(42, 10, 16, 84, 2), white, 0.2),
  ],
  Picture.person: [
    (_rounded(10, 56, 80, 42, 21), rose, 0.5),
    (_circle(const Offset(50, 29), 25), white, -0.4),
  ],
};

/// Pictures are square, in the middle of their box.
List<Offset> _inBox(List<Offset> points, Rect box) =>
    [for (final p in points) box.center + (p - const Offset(50, 50)) * (box.shortestSide / 100)];

const _mostKnots = 7;
const _across = [-0.1, 0.1, 0.06, 0.28, 0.2, 0.72, 0.34, 0.78, 0.48, 0.5, 0.62, 0.26, 0.76, 0.46, 0.88, 0.7, 1.1, 0.3];
const _down = [0.1, -0.12, 0.3, 0.06, 0.7, 0.2, 0.72, 0.36, 0.36, 0.52, 0.3, 0.68, 0.66, 0.84, 0.95, 1.12];

typedef _QueuePlace = ({
  List<Offset> path,
  double size,
  Offset now,
  Offset you,
  List<Offset> between,
  List<Offset> after,
});

/// Where everyone in the queue sits. The thread runs across a wide box and down a narrow one.
_QueuePlace _queuePlace(Rect box, int ahead) {
  final wide = box.width > box.height * 1.4;
  final path = _spline(
    [for (final p in _pairs(wide ? _across : _down)) box.topLeft + Offset(p.dx * box.width, p.dy * box.height)],
    closed: false,
  );
  final line = Walker(path);
  final size = wide
      ? math.min(box.height * 0.26, math.min(box.width * 0.11, 96.0))
      : math.min(box.width * 0.2, math.min(box.height * 0.13, 84.0));
  final nowAt = line.length * 0.25;
  final youAt = line.length * (ahead == 0 ? 0.5 : 0.71);
  final from = nowAt + size * 0.84;
  final to = youAt - size;
  final between = (ahead - 1).clamp(0, _mostKnots);
  final tail = (line.length - youAt - size) / 5;
  return (
    path: path,
    size: size,
    now: line.at(nowAt),
    you: line.at(youAt),
    // The patients between the one being seen and you. Their numbers are not ours to show
    between: [for (var i = 1; i <= between; i++) line.at(from + (to - from) * i / (between + 1))],
    after: [for (var i = 1; i <= 3; i++) line.at(youAt + size + tail * i)],
  );
}

/// The middle of each step, down a thread that sways a little.
({List<Offset> knots, List<Offset> path, double size}) _stepsPlace(Rect box, int total) {
  final knots = [
    for (var i = 0; i < total; i++)
      Offset(box.center.dx + (i.isOdd ? 1 : -1) * box.width * 0.12, box.top + (i + 0.5) / total * box.height),
  ];
  return (
    knots: knots,
    path: total > 1 ? _spline(knots, closed: false) : knots,
    size: math.min(box.width * 0.3, box.height / total * 0.34),
  );
}

class _Needle {
  _Needle(this.scene);

  final Scene scene;
  final layers = <Layer>[];
  var _random = math.Random(1);

  // A fixed start each time, so the same scene always looks the same
  void _seed(int value) => _random = math.Random(value);

  void _lay(Offset a, Offset b, int colour, double width, double shadow) {
    if (layers.lastOrNull is! Threads) layers.add(Threads());
    (layers.last as Threads)
      .._numbers.addAll([a.dx, a.dy, b.dx, b.dy, width, shadow])
      ..colours.add(colour);
  }

  /// The kantha stitch: short dashes along a path, none quite the same length.
  void _running(
    List<Offset> path, {
    required int Function(Offset at) colour,
    double length = 11,
    double gap = 6,
    double width = 2.6,
    double shadow = 0.35,
  }) {
    if (path.length < 2) return;
    final line = Walker(path);
    if (line.length < length) return;
    var at = _random.nextDouble() * (length + gap);
    while (at < line.length) {
      final size = length * (0.82 + _random.nextDouble() * 0.36);
      final a = line.at(at);
      final b = line.at(math.min(line.length, at + size));
      _lay(a, b, colour((a + b) / 2), width, shadow);
      at += size + gap * (0.8 + _random.nextDouble() * 0.4);
    }
  }

  static int Function(Offset) _one(int colour) => (_) => colour;

  /// The filling stitch: covers any shape with close parallel threads.
  void _satin(
    Shape shape, {
    required int colour,
    double angle = -0.35,
    double gap = 2.3,
    double longest = 34,
    double vary = 0.12,
  }) {
    final along = Offset.fromDirection(angle);
    final across = Offset(-along.dy, along.dx);
    // Turned so that every thread is a level line
    final turned = [
      for (final outline in shape)
        [for (final p in outline) Offset(p.dx * along.dx + p.dy * along.dy, p.dx * across.dx + p.dy * across.dy)],
    ];
    final bounds = boundsOf(turned);
    var row = 0;
    for (var n = bounds.top + gap / 2; n < bounds.bottom; n += gap, row++) {
      final most = longest + (row * 13) % 17;
      for (final (left, right) in spans(turned, n)) {
        for (var start = left; start < right; start += most) {
          final end = math.min(right, start + most);
          if (end - start < 1.2) continue;
          final shade = mix(colour, _random.nextBool() ? white : _night, _random.nextDouble() * vary);
          final from = along * (start + 0.5) + across * n;
          final to = along * math.max(start + 0.6, end - 0.6) + across * n;
          _lay(from, to, shade, gap, 0.3);
        }
      }
    }
  }

  void _disc(Offset centre, double r, int colour) => layers.add(Cut(_circle(centre, r), colour, blur: 10, drop: 5));

  /// The lotus at the heart of most kanthas.
  void _lotus(Offset centre, double r, {int count = petals, int? done, int outer = rose}) {
    final sewn = done ?? count;
    // A small flower needs finer thread
    final fine = (r / 90).clamp(0.5, 1.0);
    List<Offset> petal(double angle, double from, double to, double wide) {
      final side = [
        for (var i = 0; i <= 40; i++)
          Offset(from + (to - from) * i / 40, 4.36 * math.pow(i / 40, 0.7) * math.pow(1 - i / 40, 1.5) * wide),
      ];
      final (c, s) = (math.cos(angle), math.sin(angle));
      return [
        for (final p in [...side, for (final p in side.reversed) Offset(p.dx, -p.dy)])
          centre + Offset(p.dx * c - p.dy * s, p.dx * s + p.dy * c),
      ];
    }

    void fill(List<Offset> shape, double angle, int colour) =>
        _satin([shape], colour: colour, angle: angle + math.pi / 2 + 0.25, gap: 2.3 * fine, longest: 60);

    for (var k = 0; k < count; k++) {
      final angle = -math.pi / 2 + k * 2 * math.pi / count;
      final shape = petal(angle, r * 0.36, r, r * math.min(0.27, 2.1 / count));
      if (k < sewn) fill(shape, angle, outer);
      _running([...shape, shape.first],
          length: r * 0.05 + 2,
          gap: r * 0.03 + 2,
          width: 1.9 * fine,
          colour: _one(k < sewn ? 0xFFFFD9E6 : _thread),
          shadow: 0.15);
    }
    for (var k = 0; k < count; k++) {
      final angle = -math.pi / 2 + (k + 0.5) * 2 * math.pi / count;
      final shape = petal(angle, r * 0.16, r * 0.58, r * 0.13);
      if (k < sewn) {
        fill(shape, angle, gold);
      } else {
        _running([...shape, shape.first], length: 4, gap: 4, width: 1.6 * fine, colour: _one(_thread), shadow: 0.1);
      }
    }
    if (sewn > 0) _satin([_circle(centre, r * 0.15)], colour: white, angle: 0.25, gap: 2.3 * fine);
  }

  void _numeral(int number, Rect box, int colour) {
    final shape = _digits(number, box);
    final size = boundsOf(shape).height * 1.4;
    _satin(shape,
        colour: colour,
        gap: (size * 0.022).clamp(1.4, 3.8),
        angle: -0.5,
        longest: math.max(12, size * 0.3),
        vary: 0.14);
  }

  void _sewFace(Rect box) {
    final (:scale, :outline, :centre, :bloom) = _facePlace(box);
    layers.add(Cut(outline, deep, blur: 20, drop: 10));
    final head = Mask(scene.width, scene.height)..fill([outline]);
    // Rounds that start as the face and end as the circle of the flower
    final rounds = head.distance(toEdge: true);
    for (var i = 0; i < rounds.length; i++) {
      if (head.cells[i] == 0) {
        rounds[i] = -5;
        continue;
      }
      final edge = rounds[i];
      final at = Offset((i % head.w) * cell, (i ~/ head.w) * cell);
      final toFlower = math.max(0.0, (at - centre).distance - bloom) / cell;
      final close = math.max(0.0, 1 - (edge - toFlower).abs() / 14);
      rounds[i] = math.min(edge, toFlower) - close * close * 3.5;
    }
    final field = soften(rounds, head.w, head.h, 3);
    final step = 9.5 * scale.clamp(0.7, 1.0);
    _seed(9);
    var round = 0;
    for (var level = 5.0; level < 320; level += step, round++) {
      final colour = _faceRounds[math.min(_faceRounds.length - 1, round)];
      for (final path in contours(field, head.w, head.h, level / cell)) {
        _running(path, length: 10, gap: 5.5, width: scale < 0.7 ? 2 : 2.5, colour: _one(colour));
      }
    }
    _seed(33);
    _lotus(centre, bloom * 0.97, count: 10);
  }

  void _sewQueue(Rect box, Queue queue) {
    final (:path, :size, :now, :you, :between, :after) = _queuePlace(box, queue.ahead);
    final reached = queue.ahead == 0 ? you : now;
    var here = 0;
    for (var i = 1; i < path.length; i++) {
      if ((path[i] - reached).distance < (path[here] - reached).distance) here = i;
    }
    _seed(2);
    // The gold thread has been pulled through as far as the serial being seen
    _running(path.sublist(0, here + 1), length: 22, gap: 9, width: 6, colour: _one(gold), shadow: 0.45);
    _running(path.sublist(here), length: 12, gap: 12, width: 3, colour: _one(_thread));

    final knot = math.max(6.0, size * 0.22);
    for (final point in between) {
      _disc(point, knot, white);
    }
    for (final point in after) {
      _disc(point, knot * 0.8, 0xFF4A54D0);
    }
    Rect around(Offset centre, double r) => Rect.fromCircle(center: centre, radius: r);
    if (queue.ahead > 0) {
      _seed(12);
      _lotus(now, size * 0.84, count: 10, outer: white);
      _disc(now, size * 0.42, deep);
      _numeral(queue.now, around(now, size * 0.24), white);
    }
    _disc(you, size, rose);
    _seed(4);
    _running(_circle(you, size * 0.9), length: 8, gap: 5, width: 2.2, colour: _one(white));
    _numeral(queue.you, around(you, size * 0.52), deep);
  }

  void _sewSteps(Rect box, Steps steps) {
    final (:knots, :path, :size) = _stepsPlace(box, steps.total);
    final reached = knots[math.max(0, steps.done - 1)];
    final here = steps.done == 0 ? 0 : path.indexWhere((p) => p.dy >= reached.dy - 0.5);
    _seed(6);
    _running(path.sublist(here), length: 8, gap: 8, colour: _one(_thread));
    if (here > 0) _running(path.sublist(0, here + 1), length: 14, width: 4.5, colour: _one(gold), shadow: 0.4);
    for (final (i, knot) in knots.indexed) {
      if (i < steps.done - 1) {
        _disc(knot, size * 0.6, gold);
      } else if (i == steps.done - 1) {
        _lotus(knot, size * 1.25);
      } else {
        _disc(knot, size * 0.62, cloth);
        _running(_circle(knot, size * 0.62), length: 4, gap: 3.5, width: 2, colour: _one(_thread), shadow: 0.1);
      }
    }
  }

  void _sewPiece(Piece piece) {
    final (box, art) = piece;
    switch (art) {
      case Quiet():
        break;
      case Face():
        _sewFace(box);
      case Lotus(:final done):
        _seed(8);
        _lotus(box.center, box.shortestSide / 2, done: math.min(petals, done));
      case Numeral(:final number):
        _seed(11);
        _numeral(number, box, gold);
      case Queue():
        _sewQueue(box, art);
      case Steps():
        _sewSteps(box, art);
      case Sewn(:final picture):
        _seed(17);
        for (final (shape, colour, angle) in _pictures[picture]!) {
          _satin([_inBox(shape, box)],
              colour: colour,
              angle: angle,
              gap: (box.shortestSide / 60).clamp(1.5, 2.4),
              longest: box.shortestSide * 0.3);
        }
    }
  }

  /// Marks what the rounds echo around.
  void _outline(Mask mask, Piece piece) {
    final (box, art) = piece;
    switch (art) {
      case Quiet():
        final room = Rect.fromLTRB(box.left - 14, box.top - 10, box.right + 14, box.bottom + 10);
        mask.fill([_rounded(room.left, room.top, room.width, room.height, math.min(28, room.shortestSide / 2))]);
      case Face():
        mask.fill([_facePlace(box).outline]);
      case Lotus():
        mask.fill([_circle(box.center, box.shortestSide / 2 + 6)]);
      case Numeral(:final number):
        mask.fill(_digits(number, box));
      case Queue(:final ahead):
        final place = _queuePlace(box, ahead);
        mask
          ..stroke(place.path, place.size)
          ..fill([_circle(place.you, place.size * 1.16)]);
        if (ahead > 0) mask.fill([_circle(place.now, place.size * 0.96)]);
      case Steps(:final total):
        final place = _stepsPlace(box, total);
        mask.stroke(place.path, place.size * 2.6);
      case Sewn(:final picture):
        for (final (shape, _, _) in _pictures[picture]!) {
          mask.fill([_inBox(shape, box)]);
        }
    }
  }

  /// The rounds that echo out from everything the cloth holds, until they fill it.
  void _quilt() {
    final all = Mask(scene.width, scene.height);
    final art = Mask(scene.width, scene.height);
    for (final piece in scene.pieces) {
      _outline(all, piece);
      if (piece.$2 is! Quiet) _outline(art, piece);
    }
    if (all.isEmpty) return;
    final hasArt = !art.isEmpty;
    final toArt = (hasArt ? art : all).distance();
    final field = soften(all.distance(), all.w, all.h, 4);

    int colour(Offset at) {
      final i = (at.dx / cell).round().clamp(0, all.w - 1);
      final j = (at.dy / cell).round().clamp(0, all.h - 1);
      final away = toArt[j * all.w + i] * cell;
      // The rounds nearest the art are brightest, and the rest sink into the cloth
      return hasArt && away < 22 ? 0xFFDFE2FF : mix(_thread, _farThread, math.sqrt(math.min(1, away / 240)));
    }

    final furthest = field.reduce(math.max) * cell;
    _seed(21);
    for (var level = 9.0; level < furthest; level += 10) {
      for (final path in contours(field, all.w, all.h, level / cell)) {
        _running(path, length: 10, width: 2, shadow: 0.2, colour: colour);
      }
    }
  }

  void sewAll() {
    _quilt();
    scene.pieces.forEach(_sewPiece);
  }
}
