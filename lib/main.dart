import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import 'firebase_options.dart';
import 'api/api_client.dart';
import 'services/app_flags.dart';
import 'screens/sm_ui.dart';
import 'screens/login_screen.dart';
import 'screens/student_home.dart';
import 'screens/admin_home.dart';
import 'screens/onboarding_screen.dart';
import 'screens/push_notification_service.dart';

const Color _brandNavy = Color(0xFF0A1929);
const Color _brandBlue = Color(0xFF12A9E0);
const Color _brandOrange = Color(0xFFFF8925);

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Start Flutter immediately. Firebase is deliberately initialized separately
  // so a Firebase/push-notification problem cannot hold the app on Android's
  // native launch screen.
  runApp(const SchoolsMirrorBootstrap());
  unawaited(_initializeFirebaseInBackground());
}

Future<void> _initializeFirebaseInBackground() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    ).timeout(const Duration(seconds: 20));

    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    debugPrint('SchoolsMirror: Firebase initialized.');
  } catch (error, stackTrace) {
    // The app remains usable without push notifications. Log the issue for
    // diagnosis rather than preventing runApp() or the login screen from loading.
    debugPrint('SchoolsMirror Firebase initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

class _StartupData {
  final bool hasSeenOnboarding;
  const _StartupData({required this.hasSeenOnboarding});
}

class SchoolsMirrorBootstrap extends StatefulWidget {
  const SchoolsMirrorBootstrap({super.key});

  @override
  State<SchoolsMirrorBootstrap> createState() => _SchoolsMirrorBootstrapState();
}

class _SchoolsMirrorBootstrapState extends State<SchoolsMirrorBootstrap> {
  late final Future<_StartupData> _startup = _prepareStartup();

  Future<void> _runSafely(String taskName, Future<void> Function() task) async {
    try {
      await task().timeout(const Duration(seconds: 10));
    } catch (error, stackTrace) {
      debugPrint('SchoolsMirror startup task "$taskName" failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  Future<_StartupData> _prepareStartup() async {
    // These local tasks may run together. Each has its own timeout and error
    // handling, so one unavailable plugin cannot prevent the app from opening.
    await Future.wait<void>([
      _runSafely('theme', () => AppTheme.load()),
      _runSafely('saved login token', () => ApiClient.loadToken()),
    ]);

    // Default to Login if preferences cannot be read. This avoids trapping an
    // existing user on the welcome screen if local storage is temporarily bad.
    var hasSeenOnboarding = true;
    try {
      hasSeenOnboarding = await AppFlags.hasSeenOnboarding()
          .timeout(const Duration(seconds: 8));
    } catch (error, stackTrace) {
      debugPrint('SchoolsMirror onboarding preference failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    return _StartupData(hasSeenOnboarding: hasSeenOnboarding);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_StartupData>(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _WelcomeSplashApp();
        }

        // A final safety fallback: startup should still reach Login even if an
        // unexpected error escapes the guarded initialization tasks.
        final hasSeenOnboarding = snapshot.data?.hasSeenOnboarding ?? true;
        return SchoolsMirrorApp(hasSeenOnboarding: hasSeenOnboarding);
      },
    );
  }
}

class _WelcomeSplashApp extends StatelessWidget {
  const _WelcomeSplashApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SchoolsMirror',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: _brandNavy,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _brandBlue,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const _WelcomeSplashScreen(),
    );
  }
}

class _WelcomeSplashScreen extends StatelessWidget {
  const _WelcomeSplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF102B43), _brandNavy, Color(0xFF06111D)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.78, end: 1),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutBack,
                    builder: (context, scale, child) => Transform.scale(
                      scale: scale,
                      child: child,
                    ),
                    child: Image.asset(
                      'assets/images/splash_logo.png',
                      width: 230,
                      height: 230,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) => const Icon(
                        Icons.school_rounded,
                        size: 120,
                        color: _brandBlue,
                      ),
                    ),
                  ),
                  const SizedBox(height: 30),
                  const Text(
                    'Welcome to',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 17,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'Schoolsmirror',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 29,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Your Learning Companion',
                    style: TextStyle(
                      color: Color(0xFFB8C9D8),
                      fontSize: 13,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 38),
                  const SizedBox(
                    width: 25,
                    height: 25,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      valueColor: AlwaysStoppedAnimation<Color>(_brandOrange),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SchoolsMirrorApp extends StatelessWidget {
  final bool hasSeenOnboarding;

  const SchoolsMirrorApp({super.key, required this.hasSeenOnboarding});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SchoolsMirror',
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          SmThemeShell(child: child ?? const SizedBox.shrink()),
      scrollBehavior: kIsWeb
          ? const MaterialScrollBehavior().copyWith(scrollbars: true)
          : null,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF3A57A5),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: _brandNavy,
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      initialRoute: hasSeenOnboarding ? '/' : '/onboarding',
      routes: {
        '/onboarding': (context) => const OnboardingScreen(),
        '/': (context) => const LoginScreen(),
        '/student': (context) => const StudentHome(),
        '/admin': (context) => const AdminHome(),
      },
      onUnknownRoute: (settings) => MaterialPageRoute(
        builder: (_) => const LoginScreen(),
      ),
    );
  }
}
