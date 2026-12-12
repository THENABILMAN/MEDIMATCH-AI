import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth/auth_controller.dart';
import 'auth/auth_screens.dart';
import 'config.dart';
import 'doctor/doctor_shell.dart';
import 'patient/patient_shell.dart';
import 'theme.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final sw = Stopwatch()..start();

  ErrorWidget.builder = (FlutterErrorDetails details) => Material(
        color: const Color(0xFF1E1B4B),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              '⚠️ Test Branch Widget Error:\n\n${details.exceptionAsString()}',
              style: const TextStyle(color: Colors.amberAccent, fontSize: 14),
            ),
          ),
        ),
      );
      
  if (!Config.isConfigured) {
    runApp(const _NotConfigured());
    return;
  }
  await Supabase.initialize(url: Config.supabaseUrl, publishableKey: Config.supabaseAnonKey);
  debugPrint('✅ [MediMatch] Supabase initialized in ${sw.elapsedMilliseconds}ms');

  final auth = AuthController();
  auth.addListener(() {
    debugPrint('🔐 [AuthState] loading=${auth.loading} signedIn=${auth.signedIn} role=${auth.profile?.role}');
  });

  runApp(MediMatchApp(auth: auth));
}

class MediMatchApp extends StatelessWidget {
  const MediMatchApp({super.key, required this.auth});

  final AuthController auth;

  @override
  Widget build(BuildContext context) => AuthScope(
        auth: auth,
        child: MaterialApp(
          title: 'MediMatch',
          debugShowCheckedModeBanner: true, // Show DEBUG ribbon
          debugShowMaterialGrid: true,      // Overlay pixel alignment grid
          showPerformanceOverlay: true,     // Live GPU/UI FPS graphs at top
          theme: buildTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.35), // Simulate 135% system font size
            ),
            child: child!,
          ),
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
      'admin' => const _AdminNotice(),
      _ => const PatientShell(),
    };
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LogoMark(size: 96),
              const SizedBox(height: 24),
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(
                'Connecting to MediMatch...',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
}

class _AdminNotice extends StatelessWidget {
  const _AdminNotice();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: EmptyView(
          icon: Icons.admin_panel_settings_outlined,
          title: 'Admin Mobile Sandbox',
          body: 'Full audit logs are on the web, or preview a shell below:',
          action: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PatientShell()),
                ),
                child: const Text('Preview Patient View'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: AuthScope.of(context).signOut,
                child: const Text('Sign out'),
              ),
            ],
          ),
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
            icon: Icons.settings_outlined,
            title: 'MediMatch is not configured',
            body: 'Run with --dart-define-from-file=env.json. See mobile/README.md.',
          ),
        ),
      );
}
