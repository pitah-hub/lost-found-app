import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:find_it/app/providers.dart';
import 'package:find_it/core/theme/app_theme.dart';
import 'package:find_it/features/presentation/pages/home_page.dart';
import 'package:find_it/features/presentation/pages/login_page.dart';
import 'package:permission_handler/permission_handler.dart';

class LostFoundApp extends ConsumerStatefulWidget {
  const LostFoundApp({super.key, required this.firebaseReady});

  final bool firebaseReady;

  @override
  ConsumerState<LostFoundApp> createState() => _LostFoundAppState();
}

class _LostFoundAppState extends ConsumerState<LostFoundApp> {
  bool _startupInitialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startupInitialized || !widget.firebaseReady) return;
    _startupInitialized = true;
    _initializeRealtimeNotifications();
    _requestSensitivePermissions();
  }

  Future<void> _initializeRealtimeNotifications() async {
    final service = ref.read(notificationServiceProvider);
    await service.initialize();
  }

  Future<void> _requestSensitivePermissions() async {
    await Permission.notification.request();
    await Permission.locationWhenInUse.request();
    await Permission.camera.request();
    await Permission.photos.request();
    await Permission.storage.request();
  }

  void _syncNotificationBinding({
    required String? userId,
    required String role,
  }) {
    final service = ref.read(notificationServiceProvider);
    if (userId == null || userId.trim().isEmpty) {
      service.unbind();
      return;
    }
    service.bindUserContext(userId: userId, role: role);
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);
    if (!widget.firebaseReady) {
      return MaterialApp(
        title: 'Found it',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        home: const _AuthErrorScreen(),
      );
    }

    final authState = ref.watch(authStateProvider);
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    final role = ((profile?['role'] ?? 'user').toString()).trim().toLowerCase();

    authState.whenData((user) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _syncNotificationBinding(userId: user?.uid, role: role.isEmpty ? 'user' : role);
      });
    });

    return MaterialApp(
      title: 'Found it',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      home: authState.when(
        data: (user) => user == null ? const LoginPage() : const HomePage(),
        loading: () => const _LoadingScreen(),
        error: (error, stackTrace) => const _AuthErrorScreen(),
      ),
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

class _AuthErrorScreen extends StatelessWidget {
  const _AuthErrorScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(20),
          child: Text('Authentication setup error. Check Firebase configuration files.'),
        ),
      ),
    );
  }
}
