import 'package:lenderly_dialer/views/main_navigation_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'dart:ui';
import 'blocs/bloc_providers.dart';
import 'blocs/auth/auth_bloc.dart';
import 'blocs/auth/auth_state.dart';
import 'blocs/tracking/tracking_bloc.dart';
import 'blocs/tracking/tracking_event.dart';
import 'commons/reusables/app_lifecycle_guard.dart';
import 'commons/reusables/connection_warning_overlay.dart';
import 'commons/services/environment_config.dart';
import 'commons/services/offline_visit_queue.dart';
import 'commons/services/shared_prefs_storage_service.dart';
import 'commons/services/api_client.dart';
import 'views/auth_wrapper.dart';
import 'views/login_view.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  String? bootError;

  // Setup comprehensive error handling for gesture and framework errors
  FlutterError.onError = (FlutterErrorDetails details) {
    // Check if this is a mouse tracker assertion error that we want to suppress
    if (details.exception.toString().contains('mouse_tracker.dart') ||
        details.exception.toString().contains('MouseTracker') ||
        details.exception.toString().contains('PointerAddedEvent') ||
        details.exception.toString().contains('PointerRemovedEvent')) {
      // Log but don't crash for gesture errors
      if (kDebugMode) {
        debugPrint('Mouse tracker error suppressed: ${details.exception}');
      }
      return;
    }

    // Log other errors but don't crash the app in release mode
    if (EnvironmentConfig.enableLogging) {
      debugPrint('Flutter Error: ${details.exception}');
      debugPrint('Stack trace: ${details.stack}');
    }

    // Only crash in debug mode for development, and not for gesture errors
    if (!kReleaseMode) {
      FlutterError.presentError(details);
    }
  };

  // Handle platform dispatcher errors (like assertion failures)
  PlatformDispatcher.instance.onError = (error, stack) {
    // Check if this is a mouse tracker assertion error
    if (error.toString().contains('mouse_tracker.dart') ||
        error.toString().contains('MouseTracker') ||
        error.toString().contains('PointerAddedEvent') ||
        error.toString().contains('PointerRemovedEvent')) {
      // Log but don't crash for gesture errors
      if (kDebugMode) {
        debugPrint('Platform gesture error suppressed: $error');
      }
      return true; // Mark as handled
    }

    if (kDebugMode) {
      debugPrint('Platform error: $error');
      debugPrint('Stack: $stack');
    }
    return true; // Don't crash the app
  };

  try {
    // Initialize environment configuration
    // Change to Environment.prod for production builds
    await EnvironmentConfig.initialize(environment: Environment.dev);

    // Initialize SharedPreferences for authentication storage
    await SharedPrefsStorageService.initialize();

    // Offline visit logs: reload what is still unsynced and retry it.
    await OfflineVisitQueue.instance.init();

    if (EnvironmentConfig.enableLogging) {}
  } catch (e) {
    bootError = e.toString();
  }

  // Lets the tracking foreground task report its status to the UI.
  FlutterForegroundTask.initCommunicationPort();
  runApp(MyApp(bootError: bootError));
}

class MyApp extends StatelessWidget {
  final String? bootError;

  const MyApp({super.key, this.bootError});

  @override
  Widget build(BuildContext context) {
    if (bootError != null) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, color: Colors.red, size: 56),
                  const SizedBox(height: 12),
                  const Text(
                    'App failed to start',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    bootError!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return BlocProviders.create(
      child: MaterialApp(
        title: 'Dialer App',
        debugShowCheckedModeBanner: false,
        navigatorKey: ApiClient.navigatorKey,
        builder: (context, child) {
          // Always-on tracking: connect the socket + foreground listener
          // whenever the user is logged in, so the admin (and the working-hours
          // scheduler) can start/locate this device without the user toggling
          // anything. Disconnect on logout. Lives here so it stays mounted
          // across route changes (AuthWrapper unmounts after login navigates).
          return BlocListener<AuthBloc, AuthState>(
            listenWhen: (prev, curr) =>
                curr is AuthAuthenticated || curr is AuthUnauthenticated,
            listener: (context, state) {
              final tracking = context.read<TrackingBloc>();
              if (state is AuthAuthenticated) {
                tracking.add(const StartTrackingRequested());
              } else if (state is AuthUnauthenticated) {
                tracking.add(const StopTrackingRequested());
              }
            },
            // Enhanced error boundary for gesture-related errors
            child: _AppLifecycleGuardWrapper(
              child: _GestureErrorWrapper(
                // Persistent "no internet" / "no server" warning over every screen.
                child: ConnectionWarningOverlay(
                  child:
                      child ??
                      const Scaffold(
                        body: Center(child: CircularProgressIndicator()),
                      ),
                ),
              ),
            ),
          );
        },
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
          useMaterial3: true,
          appBarTheme: const AppBarTheme(centerTitle: true, elevation: 2),
          elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          cardTheme: const CardThemeData(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(8)),
            ),
          ),
        ),
        initialRoute: '/',
        routes: {
          '/': (context) => const AuthWrapper(),
          '/login': (context) => const LoginView(),
          '/dashboard': (context) => const MainNavigationView(),
        },
      ),
    );
  }
}

/// Initializes the AppLifecycleGuard at the root of the widget tree.
class _AppLifecycleGuardWrapper extends StatefulWidget {
  final Widget child;

  const _AppLifecycleGuardWrapper({required this.child});

  @override
  State<_AppLifecycleGuardWrapper> createState() =>
      _AppLifecycleGuardWrapperState();
}

class _AppLifecycleGuardWrapperState extends State<_AppLifecycleGuardWrapper> {
  @override
  void initState() {
    super.initState();
    AppLifecycleGuard.instance.initialize();
  }

  @override
  void dispose() {
    AppLifecycleGuard.instance.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Enhanced wrapper widget to handle gesture-related errors gracefully
class _GestureErrorWrapper extends StatefulWidget {
  final Widget child;

  const _GestureErrorWrapper({required this.child});

  @override
  State<_GestureErrorWrapper> createState() => _GestureErrorWrapperState();
}

class _GestureErrorWrapperState extends State<_GestureErrorWrapper> {
  bool _hasError = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // Reset error state when widget is rebuilt
    _hasError = false;
    _errorMessage = null;
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return Scaffold(
        body: Container(
          color: Colors.white,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, size: 64, color: Colors.orange),
                const SizedBox(height: 16),
                const Text(
                  'Something went wrong',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                if (_errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorMessage!,
                    style: const TextStyle(fontSize: 14, color: Colors.grey),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      _hasError = false;
                      _errorMessage = null;
                    });
                  },
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Builder(
      builder: (context) {
        try {
          return widget.child;
        } catch (e) {
          // Handle gesture errors specifically
          if (e.toString().contains('mouse_tracker.dart') ||
              e.toString().contains('MouseTracker') ||
              e.toString().contains('PointerAddedEvent') ||
              e.toString().contains('PointerRemovedEvent')) {
            if (kDebugMode) {
              debugPrint('Gesture error caught and handled: $e');
            }
            // For gesture errors, try to return child without crashing
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() {
                  _hasError = false; // Don't show error for gesture issues
                });
              }
            });
            return widget.child;
          } else {
            // For other errors, show error screen
            if (kDebugMode) {
              debugPrint('Critical error caught: $e');
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                setState(() {
                  _hasError = true;
                  _errorMessage = kDebugMode ? e.toString() : null;
                });
              }
            });
            return Container(
              color: Colors.white,
              child: const Center(
                child: Text('Loading...', style: TextStyle(fontSize: 16)),
              ),
            );
          }
        }
      },
    );
  }
}
