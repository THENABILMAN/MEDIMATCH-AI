import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../stitch/sew.dart';
import '../theme.dart';

export '../stitch/sew.dart' show Art, Face, Lotus, Numeral, Picture, Queue, Sewn, Steps, petals;

/// Finished pieces, newest last, so a tab opened again shows its cloth at once.
final _finished = <String, ui.Image>{};
const _mostKept = 12;

/// An indigo panel, quilted around whatever its [Motif]s hold. The stitching is worked out away from the
/// screen and fades in. Until then the panel is plain indigo with the same words.
class Cloth extends StatefulWidget {
  const Cloth({super.key, required this.child, this.radius = 20, this.padding = const EdgeInsets.all(20)});

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// How many pieces are being sewn. Screenshots wait for zero.
  @visibleForTesting
  static int sewing = 0;

  @override
  State<Cloth> createState() => _ClothState();
}

class _ClothState extends State<Cloth> {
  final _motifs = <_MotifState>{};
  ui.Image? _image;
  String? _wanted;
  bool _measuring = false;

  /// Looks at where everything landed, once this frame is laid out.
  void _measure() {
    if (_measuring) return;
    _measuring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measuring = false;
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || box.size.isEmpty) return;
      final pieces = <Piece>[];
      for (final motif in _motifs) {
        final part = motif.context.findRenderObject() as RenderBox?;
        if (part == null || !part.hasSize || part.size.isEmpty) continue;
        pieces.add((part.localToGlobal(Offset.zero, ancestor: box) & part.size, motif.widget.art));
      }
      unawaited(_sew((width: box.size.width, height: box.size.height, pieces: pieces)));
    });
  }

  Future<void> _sew(Scene scene) async {
    final scale = math.min(3.0, MediaQuery.devicePixelRatioOf(context));
    final key = [
      scale,
      scene.width.round(),
      scene.height.round(),
      for (final (box, art) in scene.pieces)
        '${art.key}@${box.left.round()},${box.top.round()},${box.width.round()},${box.height.round()}',
    ].join(' ');
    if (key == _wanted) return;
    _wanted = key;
    final ready = _finished.remove(key);
    if (ready != null) {
      _finished[key] = ready;
      _show(ready);
      return;
    }
    Cloth.sewing++;
    try {
      final layers = await compute(sew, scene);
      // Something newer may have been asked for meanwhile
      if (!mounted || key != _wanted) return;
      final image = await _draw(scene, layers, scale);
      _finished.remove(key)?.dispose();
      _finished[key] = image;
      if (_finished.length > _mostKept) _finished.remove(_finished.keys.first)!.dispose();
      if (mounted && key == _wanted) _show(image);
    } finally {
      Cloth.sewing--;
    }
  }

  void _show(ui.Image image) {
    final old = _image;
    setState(() => _image = image.clone());
    old?.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measure();
  }

  @override
  void didUpdateWidget(Cloth old) {
    super.didUpdateWidget(old);
    _measure();
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: ColoredBox(
        color: Palette.primary,
        child: NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            _measure();
            return true;
          },
          child: Stack(fit: StackFit.passthrough, children: [
            Positioned.fill(
              child: ExcludeSemantics(
                child: AnimatedOpacity(
                  opacity: _image == null ? 0 : 1,
                  duration: still ? Duration.zero : const Duration(milliseconds: 400),
                  curve: Curves.easeOutCubic,
                  child: RawImage(image: _image, fit: BoxFit.fill),
                ),
              ),
            ),
            SizeChangedLayoutNotifier(
              child: _ClothScope(
                cloth: this,
                child: Padding(
                  padding: widget.padding,
                  child: IconTheme.merge(
                    data: const IconThemeData(color: Colors.white),
                    child: DefaultTextStyle.merge(style: const TextStyle(color: Colors.white), child: widget.child),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _ClothScope extends InheritedWidget {
  const _ClothScope({required this.cloth, required super.child});

  final _ClothState cloth;

  @override
  bool updateShouldNotify(_ClothScope old) => false;
}

/// Says what is sewn where this widget is, on the [Cloth] around it.
class Motif extends StatefulWidget {
  /// Art fills whatever space it is given.
  const Motif(this.art, {super.key}) : child = const SizedBox.expand();

  /// Text, which the stitches keep clear of.
  const Motif.quiet({super.key, required this.child}) : art = const Quiet();

  final Art art;
  final Widget child;

  @override
  State<Motif> createState() => _MotifState();
}

class _MotifState extends State<Motif> {
  _ClothState? _cloth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cloth?._motifs.remove(this);
    _cloth = context.dependOnInheritedWidgetOfExactType<_ClothScope>()?.cloth;
    _cloth?._motifs.add(this);
    _cloth?._measure();
  }

  @override
  void didUpdateWidget(Motif old) {
    super.didUpdateWidget(old);
    _cloth?._measure();
  }

  @override
  void dispose() {
    _cloth?._motifs.remove(this);
    _cloth?._measure();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizeChangedLayoutNotifier(child: widget.child);
}

Future<ui.Image> _draw(Scene scene, List<Layer> layers, double scale) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(scale);
  canvas.drawRect(Rect.fromLTWH(0, 0, scene.width, scene.height), Paint()..color = Palette.primary);
  // The weave
  final weft = Paint()..color = const Color(0x0DFFFFFF);
  for (var y = 0.0; y < scene.height; y += 3) {
    canvas.drawRect(Rect.fromLTWH(0, y, scene.width, 1), weft);
  }
  final warp = Paint()..color = const Color(0x0D000000);
  for (var x = 0.0; x < scene.width; x += 3) {
    canvas.drawRect(Rect.fromLTWH(x, 0, 1, scene.height), warp);
  }
  for (final layer in layers) {
    switch (layer) {
      case Cut():
        final patch = Path()..addPolygon(layer.outline, true);
        canvas
          ..drawPath(
            patch.shift(Offset(0, layer.drop)),
            Paint()
              ..color = const Color(0x8006082C)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, layer.blur / 2),
          )
          ..drawPath(patch, Paint()..color = Color(layer.colour));
      case Threads():
        _drawThreads(canvas, layer);
    }
  }
  final picture = recorder.endRecording();
  try {
    return await picture.toImage((scene.width * scale).ceil(), (scene.height * scale).ceil());
  } finally {
    picture.dispose();
  }
}

/// Each thread is its shadow on the cloth, its body, then the light along its top.
void _drawThreads(Canvas canvas, Threads threads) {
  final paint = Paint()..strokeCap = StrokeCap.round;
  const drop = Offset(0.5, 1.4);
  final lines = threads.lines;
  for (final (i, colour) in threads.colours.indexed) {
    final a = Offset(lines[i * 6], lines[i * 6 + 1]);
    final b = Offset(lines[i * 6 + 2], lines[i * 6 + 3]);
    final width = lines[i * 6 + 4];
    paint
      ..strokeWidth = width
      ..color = Color.fromRGBO(8, 10, 50, lines[i * 6 + 5]);
    canvas.drawLine(a + drop, b + drop, paint);
    paint.color = Color(colour);
    canvas.drawLine(a, b, paint);
    if (width <= 1.6) continue;
    paint
      ..strokeWidth = width * 0.28
      ..color = const Color(0x47FFFFFF);
    canvas.drawLine(a.translate(0, -width * 0.2), b.translate(0, -width * 0.2), paint);
  }
}

/// The top of a main screen: its title, its first action, and one sewn picture.
class Masthead extends StatelessWidget {
  const Masthead({super.key, required this.title, this.body, required this.art, this.child});

  final String title;
  final String? body;
  final Art art;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Cloth(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: Motif.quiet(
                  child: Semantics(
                    header: true,
                    child: Text(title, style: Headings.large.copyWith(color: Colors.white)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 20),
            SizedBox.square(dimension: 84, child: Motif(art)),
          ]),
          if (body != null || child != null) ...[
            const SizedBox(height: 16),
            Motif.quiet(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (body != null) Text(body!),
                if (body != null && child != null) const SizedBox(height: 16),
                ?child,
              ]),
            ),
          ],
        ]),
      );
}

/// A small square of cloth with one picture on it, for a screen with nothing to show yet.
class Patch extends StatelessWidget {
  const Patch(this.art, {super.key, this.size = 104});

  final Art art;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Cloth(padding: EdgeInsets.all(size * 0.2), child: Motif(art)),
      );
}

/// A running stitch just inside the edge of a panel. It marks paper: a record, a receipt, a ticket.
class StitchEdge extends StatelessWidget {
  const StitchEdge({super.key, required this.child, this.radius = 18, this.inset = 5, this.colour = Palette.thread});

  final Widget child;
  final double radius;
  final double inset;
  final Color colour;

  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter: _EdgePainter(radius: radius, inset: inset, colour: colour),
        child: child,
      );
}

class _EdgePainter extends CustomPainter {
  const _EdgePainter({required this.radius, required this.inset, required this.colour});

  final double radius;
  final double inset;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = Path()
      ..addRRect(RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(inset),
        Radius.circular(math.max(2, radius - inset)),
      ));
    final paint = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6;
    for (final line in edge.computeMetrics()) {
      // Whole stitches all the way round, so the last meets the first
      final count = math.max(1, (line.length / 11).round());
      final step = line.length / count;
      for (var i = 0; i < count; i++) {
        canvas.drawPath(line.extractPath(i * step, (i + 0.58) * step), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_EdgePainter old) => old.colour != colour || old.radius != radius || old.inset != inset;
}

/// Someone's initials on a patch, sewn round its edge. The colour follows the name, so it stays theirs.
class Initials extends StatelessWidget {
  const Initials(this.name, {super.key, this.size = 48});

  final String name;
  final double size;

  static final _title = RegExp(r'^((Asst|Assoc|Prof|Dr)\.?\s+)+', caseSensitive: false);

  static String of(String name) => name
      .replaceFirst(_title, '')
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .take(2)
      .map((word) => word.characters.first.toUpperCase())
      .join();

  @override
  Widget build(BuildContext context) {
    const colours = [Palette.action, Palette.rose, Palette.thread];
    final radius = size * 0.28;
    return ExcludeSemantics(
      child: StitchEdge(
        radius: radius,
        inset: 4,
        colour: Colors.white.withValues(alpha: 0.75),
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colours[name.codeUnits.fold(0, (sum, unit) => sum + unit) % colours.length],
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Text(
            of(name),
            textScaler: TextScaler.noScaling,
            style: Headings.medium.copyWith(fontSize: size * 0.36, color: Palette.deep),
          ),
        ),
      ),
    );
  }
}
