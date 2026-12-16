import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'assistant/assistant_shell.dart';
import 'auth/auth_controller.dart';
import 'auth/auth_screens.dart';
import 'config.dart';
import 'doctor/doctor_shell.dart';
import 'patient/patient_shell.dart';
import 'pharmacy/pharmacy_shell.dart';
import 'theme.dart';
import 'widgets/cloth.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!Config.isConfigured) {
    runApp(const _NotConfigured());
    return;
  }
  await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseAnonKey);
  runApp(ChikitsyncApp(auth: AuthController()));
}

class ChikitsyncApp extends StatelessWidget {
  const ChikitsyncApp({super.key, required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) => AuthScope(
        auth: auth,
        child: MaterialApp(
          title: 'Chikitsync',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: const _Home(),
        ),
      );
}

/// Makes the signed-in user available to every screen.
class AuthScope extends InheritedNotifier<AuthController> {
  const AuthScope({super.key, required AuthController auth, required super.child}) : super(notifier: auth);

  static AuthController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>()!.notifier!;
}

/// Shows the right app for whoever is signed in.
class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    if (auth.loading) return const _Splash();
    if (!auth.signedIn) return const WelcomeScreen();
    final profile = auth.profile;
    final notice = auth.takeNotice();
    if (notice != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(notice), duration: const Duration(seconds: 10), showCloseIcon: true),
        );
      });
    }
    if (profile == null) {
      return Scaffold(
        body: ErrorView(message: auth.error ?? 'Could not load your account.', onRetry: auth.refresh),
        bottomNavigationBar: SafeArea(
          child: TextButton(onPressed: auth.signOut, child: const Text('Sign out')),
        ),
      );
    }
    return switch (profile.role) {
      'doctor' => const DoctorShell(),
      'assistant' => const AssistantShell(),
      'pharmacy' => const PharmacyShell(),
      'admin' => const _AdminNotice(),
      _ => const PatientShell(),
    };
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(backgroundColor: Palette.primary, body: Center(child: LogoMark(size: 88, onCloth: true)));
}

class _AdminNotice extends StatelessWidget {
  const _AdminNotice();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: EmptyView(
          art: const Sewn(Picture.person),
          title: 'Admin tools are on the web',
          body: 'Verifying doctors, specialties and audit logs are in the Chikitsync website.',
          action: OutlinedButton(onPressed: AuthScope.of(context).signOut, child: const Text('Sign out')),
        ),
      );
}

class _NotConfigured extends StatelessWidget {
  const _NotConfigured();

  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: buildTheme(),
        home: const Scaffold(
          body: EmptyView(
            art: Sewn(Picture.record),
            title: 'Chikitsync is not configured',
            body: 'Run with --dart-define-from-file=env.json. See mobile/README.md.',
          ),
        ),
      );
}
