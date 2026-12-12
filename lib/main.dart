import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth.dart';
import 'logic.dart';
import 'notifications.dart';
import 'ui.dart';
import 'workspace.dart';

export 'logic.dart';

/// Значения по умолчанию (можно переопределить через --dart-define).
const _defaultSupabaseUrl = 'https://scktvxvlkestkikpuejq.supabase.co';
const _defaultSupabasePublishableKey = 'sb_publishable_R75fFYId-6U4uwbvNJaB2Q_PJBO-dXa';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL', defaultValue: _defaultSupabaseUrl);
  const key = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: String.fromEnvironment(
      'SUPABASE_ANON_KEY',
      defaultValue: _defaultSupabasePublishableKey,
    ),
  );
  if (url.isNotEmpty && key.isNotEmpty) {
    try {
      await Supabase.initialize(url: url, anonKey: key);
      supabaseReady = true;
    } catch (e) {
      debugPrint('Supabase init failed: $e');
    }
  }
  await initLocalNotifications();
  final prefs = await SharedPreferences.getInstance();
  runApp(LevelUpApp(initialDark: prefs.getBool('levelup_dark') ?? false));
}

class LevelUpApp extends StatefulWidget {
  const LevelUpApp({super.key, this.initialDark = false});
  final bool initialDark;

  @override
  State<LevelUpApp> createState() => _LevelUpAppState();
}

class _LevelUpAppState extends State<LevelUpApp> {
  late bool dark = widget.initialDark;

  Future<void> _toggleTheme() async {
    setState(() => dark = !dark);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('levelup_dark', dark);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'LEVELUP',
      theme: buildTheme(dark),
      home: RootGate(dark: dark, onTheme: _toggleTheme),
    );
  }
}

/// Решает, что показать: вход, гостевой режим или приложение.
class RootGate extends StatefulWidget {
  const RootGate({super.key, required this.dark, required this.onTheme});
  final bool dark;
  final VoidCallback onTheme;

  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> {
  static const _guestKey = 'levelup_guest';
  User? user;
  bool guest = false;
  bool ready = false;
  StreamSubscription<AuthState>? _sub;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    guest = prefs.getBool(_guestKey) ?? false;
    if (supabaseReady) {
      final auth = Supabase.instance.client.auth;
      user = auth.currentUser;
      _sub = auth.onAuthStateChange.listen((s) {
        if (mounted) setState(() => user = s.session?.user);
      });
    }
    if (mounted) setState(() => ready = true);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _setGuest(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_guestKey, v);
    if (mounted) setState(() => guest = v);
  }

  Future<void> _signOut() async {
    await _setGuest(false);
    if (supabaseReady && user != null) {
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (e) {
        debugPrint('Sign out failed: $e');
      }
      if (mounted) setState(() => user = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final u = user;
    if (u != null) {
      return WorkspaceScreen(
        key: ValueKey(u.id),
        userId: u.id,
        authEmail: u.email ?? '',
        authName: (u.userMetadata?['name'] as String?) ?? '',
        dark: widget.dark,
        onTheme: widget.onTheme,
        onSignOut: _signOut,
      );
    }
    if (guest) {
      return WorkspaceScreen(
        key: const ValueKey('guest'),
        userId: null,
        authEmail: '',
        authName: '',
        dark: widget.dark,
        onTheme: widget.onTheme,
        onSignOut: _signOut,
      );
    }
    return AuthScreen(onGuest: () => _setGuest(true));
  }
}
