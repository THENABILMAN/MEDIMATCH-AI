import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: Palette.surface,
          // Fills the screen, and scrolls only when large text does not fit a small phone
          body: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(
                      child: Cloth(
                        radius: 0,
                        padding: EdgeInsets.fromLTRB(24, 16 + MediaQuery.paddingOf(context).top, 24, 0),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Motif.quiet(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Wordmark(size: 24, onCloth: true),
                              const SizedBox(height: 20),
                              Text('Say how you feel.\nFind who can help.', style: Headings.hero.copyWith(color: Colors.white)),
                              const SizedBox(height: 8),
                              const Text('Tell Medi, our AI assistant, in Bangla, English or Banglish. '
                                  'It asks until it has a good idea, then shows doctors who can help.'),
                            ]),
                          ),
                          const SizedBox(height: 28),
                          // The face stands on the edge of the cloth
                          const Expanded(
                            child: Stack(children: [
                              SizedBox(height: 120),
                              Positioned.fill(child: Center(child: AspectRatio(aspectRatio: 0.8, child: Motif(Face())))),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          FilledButton(
                            onPressed: () =>
                                Navigator.push(context, MaterialPageRoute(builder: (_) => const RegisterScreen())),
                            child: const Text('Create an account'),
                          ),
                          const SizedBox(height: 10),
                          const GoogleButton(),
                          const SizedBox(height: 2),
                          TextButton(
                            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SignInScreen())),
                            child: const Text('I have an account, sign in'),
                          ),
                          const Text(
                            'In an emergency, call 999.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Palette.muted, fontSize: 14),
                          ),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
}

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await AuthScope.of(context).signIn(_email.text, _password.text);
      if (mounted) Navigator.popUntil(context, (route) => route.isFirst);
    } catch (error) {
      if (mounted) showMessage(context, error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Sign in')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: const InputDecoration(labelText: 'Email'),
              validator: _validEmail,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Password'),
              validator: (value) => (value ?? '').isEmpty ? 'Enter your password' : null,
              onFieldSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Signing in…' : 'Sign in')),
            const SizedBox(height: 24),
            const _OrDivider(),
            const SizedBox(height: 24),
            const GoogleButton(),
          ]),
        ),
      );
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _asDoctor = false;
  bool _busy = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await AuthScope.of(context).register(
        asDoctor: _asDoctor,
        email: _email.text,
        password: _password.text,
        fullName: _name.text,
        phone: _phone.text,
      );
      if (mounted) Navigator.popUntil(context, (route) => route.isFirst);
    } catch (error) {
      if (mounted) showMessage(context, error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Create an account')),
        body: Form(
          key: _form,
          child: ListView(padding: const EdgeInsets.all(24), children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text("I'm a patient"), icon: Icon(Icons.person_outline)),
                ButtonSegment(value: true, label: Text("I'm a doctor"), icon: Icon(Icons.medical_services_outlined)),
              ],
              selected: {_asDoctor},
              onSelectionChanged: (choice) => setState(() => _asDoctor = choice.first),
            ),
            if (_asDoctor) ...[
              const SizedBox(height: 12),
              const Text(
                'An admin checks your details and BMDC registration before patients can see you.',
                style: TextStyle(color: Palette.muted),
              ),
            ],
            const SizedBox(height: 20),
            GoogleButton(key: ValueKey(_asDoctor), asDoctor: _asDoctor),
            const SizedBox(height: 20),
            const _OrDivider(),
            const SizedBox(height: 20),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name'),
              validator: (value) => (value ?? '').trim().length < 2 ? 'Enter your name' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
              validator: _validEmail,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone (optional)'),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password', helperText: 'At least 8 characters'),
              validator: (value) => (value ?? '').length < 8 ? 'Use at least 8 characters' : null,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? 'Creating your account…' : 'Create account'),
            ),
          ]),
        ),
      );
}

/// Continue with Google. With [asDoctor], a brand-new account becomes a doctor account for review.
class GoogleButton extends StatefulWidget {
  const GoogleButton({super.key, this.asDoctor = false});

  final bool asDoctor;

  @override
  State<GoogleButton> createState() => _GoogleButtonState();
}

class _GoogleButtonState extends State<GoogleButton> {
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    try {
      await AuthScope.of(context).signInWithGoogle(asDoctor: widget.asDoctor);
    } catch (error) {
      if (mounted) showMessage(context, error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(backgroundColor: Palette.surface),
        onPressed: _busy ? null : _start,
        icon: const _GoogleMark(),
        label: const Text('Continue with Google'),
      );
}

/// Google's "G" in its four colours, drawn so the app needs no image file.
class _GoogleMark extends StatelessWidget {
  const _GoogleMark();

  @override
  Widget build(BuildContext context) => const SizedBox.square(dimension: 20, child: CustomPaint(painter: _GPainter()));
}

class _GPainter extends CustomPainter {
  const _GPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.2;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    Paint arc(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const quarter = 3.14159 / 2;
    canvas.drawArc(rect, -quarter * 0.35, -quarter * 1.3, false, arc(const Color(0xFFEA4335)));
    canvas.drawArc(rect, -quarter * 1.65, -quarter * 1.1, false, arc(const Color(0xFFFBBC05)));
    canvas.drawArc(rect, quarter * 1.25, -quarter * 1.1, false, arc(const Color(0xFF34A853)));
    canvas.drawArc(rect, quarter * 0.15, quarter, false, arc(const Color(0xFF4285F4)));
    canvas.drawRect(
      Rect.fromLTWH(size.width / 2, size.height / 2 - stroke / 2, size.width / 2, stroke),
      Paint()..color = const Color(0xFF4285F4),
    );
  }

  @override
  bool shouldRepaint(_GPainter oldDelegate) => false;
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) => const Row(children: [
        Expanded(child: Divider(color: Palette.border)),
        Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('or', style: TextStyle(color: Palette.muted))),
        Expanded(child: Divider(color: Palette.border)),
      ]);
}

String? _validEmail(String? value) {
  final email = (value ?? '').trim();
  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email) ? null : 'Enter a valid email';
}
