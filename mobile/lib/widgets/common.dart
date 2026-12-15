import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../config.dart';
import '../theme.dart';

/// The MediMatch mark: two rings, the patient and the doctor, with a cross where they meet.
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 32, this.color = Palette.ink, this.cross = Palette.surface});

  final double size;
  final Color color;
  final Color cross;

  // A list stretches its children to full width, so the mark keeps its own size and sits at the start
  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: 1,
        heightFactor: 1,
        child: SizedBox.square(dimension: size, child: CustomPaint(painter: _LogoPainter(color, cross))),
      );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.color, this.cross);

  final Color color;
  final Color cross;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.shortestSide / 40);
    final ring = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawCircle(const Offset(15, 20), 11, ring);
    canvas.drawCircle(const Offset(25, 20), 11, ring);
    final lens = Path()
      ..moveTo(20, 10.2)
      ..arcToPoint(const Offset(20, 29.8), radius: const Radius.circular(11))
      ..arcToPoint(const Offset(20, 10.2), radius: const Radius.circular(11));
    canvas.drawPath(lens, Paint()..color = color);
    final plus = Paint()..color = cross;
    canvas.drawRect(const Rect.fromLTWH(18.75, 16.5, 2.5, 7), plus);
    canvas.drawRect(const Rect.fromLTWH(16.5, 18.75, 7, 2.5), plus);
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.color != color || old.cross != cross;
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22});

  final double size;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleLarge?.copyWith(
          fontSize: size,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      LogoMark(size: size * 1.35),
      const SizedBox(width: 8),
      Text.rich(TextSpan(style: style, children: const [
        TextSpan(text: 'Medi'),
        TextSpan(text: 'Match', style: TextStyle(color: Palette.muted)),
      ])),
    ]);
  }
}

/// Loads a value, and shows loading, error and retry for it.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T value, Future<void> Function() reload) builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  late Future<T> _future = widget.load();

  Future<void> _reload() async {
    final next = widget.load();
    setState(() {
      _future = next;
    });
    await next.then((_) {}, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return ErrorView(message: snapshot.error.toString(), onRetry: _reload);
          }
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          return widget.builder(context, snapshot.data as T, _reload);
        },
      );
}

/// Loads a value and asks again every few seconds, for something another person is changing.
/// A failed refresh keeps showing the last value.
class Live<T> extends StatefulWidget {
  const Live({super.key, required this.load, required this.builder, this.every = const Duration(seconds: 10)});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T value, Future<void> Function() reload) builder;
  final Duration every;

  @override
  State<Live<T>> createState() => _LiveState<T>();
}

class _LiveState<T> extends State<Live<T>> {
  T? _value;
  String? _error;
  int _asked = 0;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _reload();
    _timer = Timer.periodic(widget.every, (_) {
      // Nothing to refresh while another screen covers this one
      if (ModalRoute.of(context)?.isCurrent ?? true) _reload();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    final asked = ++_asked;
    try {
      final value = await widget.load();
      // A slow answer must not replace a newer one
      if (!mounted || asked != _asked) return;
      setState(() {
        _value = value;
        _error = null;
      });
    } on ApiError catch (error) {
      if (mounted && asked == _asked) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = _value;
    if (value != null) return widget.builder(context, value, _reload);
    if (_error != null) return ErrorView(message: _error!, onRetry: _reload);
    return const Center(child: CircularProgressIndicator());
  }
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off_outlined, size: 40, color: Palette.muted),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ]),
        ),
      );
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.icon, required this.title, this.body, this.action});

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 44, color: Palette.muted),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (body != null) ...[
              const SizedBox(height: 6),
              Text(body!, textAlign: TextAlign.center, style: const TextStyle(color: Palette.muted)),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ]),
        ),
      );
}

/// A small coloured label, such as "Not yet verified".
class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.color = Palette.muted, this.background = Palette.primaryTint, this.icon});

  final String label;
  final Color color;
  final Color background;
  final IconData? icon;

  factory Tag.verification(String status) => switch (status) {
        'approved' => const Tag('Verified', color: Palette.success, background: Palette.successTint, icon: Icons.verified_outlined),
        'pending' => const Tag('Awaiting review', color: Palette.warning, background: Palette.warningTint, icon: Icons.schedule),
        'rejected' => const Tag('Not approved', color: Palette.danger, background: Palette.dangerTint, icon: Icons.block),
        'suspended' => const Tag('Suspended', color: Palette.danger, background: Palette.dangerTint, icon: Icons.pause_circle_outline),
        _ => Tag(status),
      };

  factory Tag.appointment(String status) => switch (status) {
        'pending_payment' => const Tag('Waiting for deposit', color: Palette.warning, background: Palette.warningTint),
        'booked' => const Tag('Booked', color: Palette.success, background: Palette.successTint),
        'completed' => const Tag('Seen'),
        'cancelled' => const Tag('Cancelled', color: Palette.danger, background: Palette.dangerTint),
        'no_show' => const Tag('Did not come', color: Palette.danger, background: Palette.dangerTint),
        _ => Tag(status),
      };

  factory Tag.order(String status) => switch (status) {
        'placed' => const Tag('Waiting for the pharmacy', color: Palette.warning, background: Palette.warningTint),
        'accepted' => const Tag('Accepted'),
        'packed' => const Tag('Packed'),
        'on_the_way' => const Tag('On the way'),
        'delivered' => const Tag('Delivered', color: Palette.success, background: Palette.successTint),
        'rejected' => const Tag('Turned down', color: Palette.danger, background: Palette.dangerTint),
        'cancelled' => const Tag('Cancelled'),
        _ => Tag(status),
      };

  static const notVerified =
      Tag('Not yet verified', color: Palette.warning, background: Palette.warningTint, icon: Icons.info_outline);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: color), const SizedBox(width: 4)],
          Flexible(child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700))),
        ]),
      );
}

final _dateTime = DateFormat('EEE d MMM, h:mm a');
final _day = DateFormat('EEE d MMM');
final _time = DateFormat('h:mm a');
final _number = NumberFormat.decimalPattern();
final _paisa = NumberFormat('#,##0.00');

final _mobileNumber = RegExp(r'^(\+?88)?01[3-9]\d{8}$');

/// An 11 digit Bangladeshi mobile number, with or without +88, spaces and dashes.
bool isMobileNumber(String? value) => _mobileNumber.hasMatch((value ?? '').replaceAll(RegExp(r'[\s-]'), ''));

String formatDateTime(DateTime value) => _dateTime.format(value);
String formatDay(DateTime value) => _day.format(value);
String formatTime(DateTime value) => _time.format(value);

String formatCount(int count) => _number.format(count);

/// A price that may carry paisa, such as ৳1.20.
String formatPrice(num price) =>
    '৳${price == price.roundToDouble() ? _number.format(price) : _paisa.format(price)}';
String formatFee(double? fee) => fee == null ? 'Fee not listed' : '৳${_number.format(fee.round())}';

Future<void> callEmergency() => launchUrl(Uri(scheme: 'tel', path: Config.emergencyNumber));

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirm(BuildContext context, {required String title, required String body, required String action, bool danger = false}) async {
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: Palette.danger) : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return answer ?? false;
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
      );
}

/// A titled card, the building block of the order screens.
class Panel extends StatelessWidget {
  const Panel({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (title != null) ...[
                Text(title!, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
              ],
              ...children,
            ]),
          ),
        ),
      );
}

/// Something the person needs to act on.
class WarningBox extends StatelessWidget {
  const WarningBox(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Palette.warningTint, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: const TextStyle(color: Palette.warning)),
      );
}
