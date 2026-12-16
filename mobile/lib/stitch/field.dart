/// Kantha rounds echo outwards from a shape. The distance to the shape is worked out for every cell of a
/// coarse grid, and each round is the line where that distance is the same.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

/// One or more closed outlines. One that turns the other way cuts a hole.
typedef Shape = List<List<Offset>>;

const cell = 2.0;
const _far = 1e12;

Rect boundsOf(Shape shape) {
  var (left, top, right, bottom) = (double.infinity, double.infinity, -double.infinity, -double.infinity);
  for (final p in shape.expand((outline) => outline)) {
    left = math.min(left, p.dx);
    top = math.min(top, p.dy);
    right = math.max(right, p.dx);
    bottom = math.max(bottom, p.dy);
  }
  return Rect.fromLTRB(left, top, right, bottom);
}

/// Where a level line is inside a shape, as pairs of left and right.
List<(double, double)> spans(Shape shape, double y) {
  final crossings = <(double, int)>[];
  for (final outline in shape) {
    for (var i = 0; i < outline.length; i++) {
      final a = outline[i];
      final b = outline[(i + 1) % outline.length];
      if ((a.dy <= y) == (b.dy <= y)) continue;
      crossings.add((a.dx + (y - a.dy) / (b.dy - a.dy) * (b.dx - a.dx), b.dy > a.dy ? 1 : -1));
    }
  }
  crossings.sort((a, b) => a.$1.compareTo(b.$1));
  final out = <(double, double)>[];
  var winding = 0;
  var start = 0.0;
  for (final (x, turn) in crossings) {
    if (winding == 0) start = x;
    winding += turn;
    if (winding == 0) out.add((start, x));
  }
  return out;
}

/// Walks along a path by distance.
class Walker {
  Walker(this.path) {
    for (var i = 1; i < path.length; i++) {
      _reached.add(_reached.last + (path[i] - path[i - 1]).distance);
    }
  }

  final List<Offset> path;
  final _reached = [0.0];
  int _k = 1;

  double get length => _reached.last;

  Offset at(double distance) {
    if (path.length < 2) return path.first;
    while (_k < path.length - 1 && _reached[_k] < distance) {
      _k++;
    }
    while (_k > 1 && _reached[_k - 1] > distance) {
      _k--;
    }
    final step = _reached[_k] - _reached[_k - 1];
    return Offset.lerp(path[_k - 1], path[_k], step == 0 ? 0 : (distance - _reached[_k - 1]) / step)!;
  }
}

/// Which cells of the grid a shape covers.
class Mask {
  Mask(double width, double height)
      : w = (width / cell).ceil(),
        h = (height / cell).ceil();

  final int w;
  final int h;
  late final cells = Uint8List(w * h);

  bool get isEmpty => !cells.contains(1);

  void fill(Shape shape) {
    for (var j = 0; j < h; j++) {
      for (final (left, right) in spans(shape, (j + 0.5) * cell)) {
        final last = math.min(w - 1, (right / cell - 0.5).floor());
        for (var i = math.max(0, (left / cell - 0.5).ceil()); i <= last; i++) {
          cells[j * w + i] = 1;
        }
      }
    }
  }

  void stroke(List<Offset> path, double width) {
    final line = Walker(path);
    final r = width / 2 / cell;
    for (var at = 0.0; at <= line.length; at += cell) {
      final c = line.at(at) / cell;
      for (var j = math.max(0, (c.dy - r).floor()); j <= math.min(h - 1, c.dy + r); j++) {
        for (var i = math.max(0, (c.dx - r).floor()); i <= math.min(w - 1, c.dx + r); i++) {
          if ((i - c.dx) * (i - c.dx) + (j - c.dy) * (j - c.dy) <= r * r) cells[j * w + i] = 1;
        }
      }
    }
  }

  /// How many cells each cell is from the shape, or with [toEdge], how far inside it each cell is.
  Float32List distance({bool toEdge = false}) {
    final target = toEdge ? 0 : 1;
    final f = Float64List(w * h);
    for (var i = 0; i < f.length; i++) {
      f[i] = cells[i] == target ? 0 : _far;
    }
    final column = Float64List(h);
    for (var i = 0; i < w; i++) {
      for (var j = 0; j < h; j++) {
        column[j] = f[j * w + i];
      }
      final done = _distanceLine(column);
      for (var j = 0; j < h; j++) {
        f[j * w + i] = done[j];
      }
    }
    final out = Float32List(w * h);
    for (var j = 0; j < h; j++) {
      final done = _distanceLine(Float64List.sublistView(f, j * w, j * w + w));
      for (var i = 0; i < w; i++) {
        out[j * w + i] = math.sqrt(done[i]);
      }
    }
    return out;
  }
}

/// Squared distances along one line of cells (Felzenszwalb and Huttenlocher).
Float64List _distanceLine(Float64List f) {
  final n = f.length;
  final out = Float64List(n);
  final v = Int32List(n);
  final z = Float64List(n + 1);
  var k = 0;
  z[0] = -_far;
  z[1] = _far;
  for (var q = 1; q < n; q++) {
    double meet() => (f[q] + q * q - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
    var s = meet();
    while (k > 0 && s <= z[k]) {
      k--;
      s = meet();
    }
    k++;
    v[k] = q;
    z[k] = s;
    z[k + 1] = _far;
  }
  k = 0;
  for (var q = 0; q < n; q++) {
    while (z[k + 1] < q) {
      k++;
    }
    out[q] = (q - v[k]) * (q - v[k]) + f[v[k]];
  }
  return out;
}

/// Averages every line of cells over a window of [r] either side.
Float32List _average(Float32List from, int n, int lines, int step, int next, int r) {
  final out = Float32List(from.length);
  for (var line = 0; line < lines; line++) {
    final start = line * next;
    var sum = 0.0;
    var count = 0;
    for (var i = 0; i < math.min(r, n); i++) {
      sum += from[start + i * step];
      count++;
    }
    for (var i = 0; i < n; i++) {
      if (i + r < n) {
        sum += from[start + (i + r) * step];
        count++;
      }
      if (i - r - 1 >= 0) {
        sum -= from[start + (i - r - 1) * step];
        count--;
      }
      out[start + i * step] = sum / count;
    }
  }
  return out;
}

/// Softens corners, so the rounds bend the way thread does.
Float32List soften(Float32List field, int w, int h, int r) {
  var out = field;
  for (var k = 0; k < 2; k++) {
    out = _average(_average(out, w, h, 1, w, r), h, w, w, 1, r);
  }
  return out;
}

/// The lines where the field crosses a level, as paths in screen units.
List<List<Offset>> contours(Float32List field, int w, int h, double level) {
  final links = <int, List<int>>{};
  final points = <int, Offset>{};

  void link(int a, int b) {
    (links[a] ??= []).add(b);
    (links[b] ??= []).add(a);
  }

  // Where the line crosses the side of a cell that runs right or down from (i, j)
  int crossing(int i, int j, {required bool down}) {
    final key = (j * w + i) * 2 + (down ? 1 : 0);
    points.putIfAbsent(key, () {
      final a = field[j * w + i];
      final b = down ? field[(j + 1) * w + i] : field[j * w + i + 1];
      final t = (level - a) / (b - a);
      return down ? Offset(i * cell, (j + t) * cell) : Offset((i + t) * cell, j * cell);
    });
    return key;
  }

  for (var j = 0; j < h - 1; j++) {
    for (var i = 0; i < w - 1; i++) {
      final a = field[j * w + i] > level;
      final b = field[j * w + i + 1] > level;
      final c = field[(j + 1) * w + i + 1] > level;
      final d = field[(j + 1) * w + i] > level;
      if (a == b && b == c && c == d) continue;
      final crossed = [
        if (a != b) crossing(i, j, down: false),
        if (b != c) crossing(i + 1, j, down: true),
        if (c != d) crossing(i, j + 1, down: false),
        if (d != a) crossing(i, j, down: true),
      ];
      link(crossed[0], crossed[1]);
      if (crossed.length == 4) link(crossed[2], crossed[3]);
    }
  }

  final used = <int>{};
  List<Offset> walk(int start) {
    final path = [start];
    used.add(start);
    for (var current = start;;) {
      final next = links[current]!.where((key) => !used.contains(key)).firstOrNull;
      if (next == null) {
        if (path.length > 3 && links[current]!.contains(start)) path.add(start);
        return [for (final key in path) points[key]!];
      }
      used.add(next);
      path.add(next);
      current = next;
    }
  }

  // Open lines start at their loose end, then the closed ones
  return [
    for (final MapEntry(:key, :value) in links.entries)
      if (value.length == 1 && !used.contains(key)) walk(key),
    for (final key in links.keys)
      if (!used.contains(key)) walk(key),
  ];
}
