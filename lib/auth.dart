import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'ui.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.onGuest});
  final VoidCallback onGuest;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _signUp = false;
  bool _busy = false;
  bool _obscure = true;
  String? _error;
  String? _info;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  bool _validEmail(String v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v);

  String _ru(String m) {
    final s = m.toLowerCase();
    if (s.contains('invalid login')) return 'Неверная почта или пароль';
    if (s.contains('not confirmed')) return 'Подтверди почту — мы отправили письмо со ссылкой';
    if (s.contains('already registered') || s.contains('already been registered')) {
      return 'Этот email уже зарегистрирован — попробуй войти';
    }
    if (s.contains('password should')) return 'Пароль слишком короткий (минимум 6 символов)';
    if (s.contains('rate limit') || s.contains('too many')) {
      return 'Слишком много попыток. Подожди немного и повтори';
    }
    if (s.contains('network') || s.contains('socket') || s.contains('failed host')) {
      return 'Нет соединения с интернетом';
    }
    return 'Не удалось выполнить вход: $m';
  }

  Future<void> _submit() async {
    final email = _email.text.trim();
    final pass = _pass.text;
    final name = _name.text.trim();
    setState(() {
      _error = null;
      _info = null;
    });
    if (_signUp && name.isEmpty) {
      setState(() => _error = 'Введи своё имя');
      return;
    }
    if (!_validEmail(email)) {
      setState(() => _error = 'Проверь адрес почты');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'Пароль — минимум 6 символов');
      return;
    }
    setState(() => _busy = true);
    try {
      final auth = Supabase.instance.client.auth;
      if (_signUp) {
        final res = await auth.signUp(email: email, password: pass, data: {'name': name});
        if (res.session == null && mounted) {
          setState(() {
            _signUp = false;
            _info = 'Мы отправили письмо на $email. Подтверди почту и войди.';
          });
        }
      } else {
        await auth.signInWithPassword(email: email, password: pass);
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = _ru(e.message));
    } catch (e) {
      if (mounted) setState(() => _error = _ru(e.toString()));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!_validEmail(email)) {
      setState(() {
        _info = null;
        _error = 'Введи почту, и мы пришлём ссылку для сброса пароля';
      });
      return;
    }
    setState(() => _busy = true);
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      if (mounted) {
        setState(() {
          _error = null;
          _info = 'Ссылка для сброса пароля отправлена на $email';
        });
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = _ru(e.message));
    } catch (e) {
      if (mounted) setState(() => _error = _ru(e.toString()));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: buildTheme(true),
      child: Builder(builder: (context) {
        return Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF1B1245), Color(0xFF0C0B1A)],
              ),
            ),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(24),
                          child: Image.asset('assets/levelup_icon.png', width: 88, height: 88),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'LEVELUP',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 3,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Маленькие шаги. Реальные изменения.',
                          style: TextStyle(color: Colors.white60),
                        ),
                        const SizedBox(height: 28),
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: .06),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(color: Colors.white.withValues(alpha: .08)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SegmentedButton<bool>(
                                showSelectedIcon: false,
                                segments: const [
                                  ButtonSegment(value: false, label: Text('Вход')),
                                  ButtonSegment(value: true, label: Text('Регистрация')),
                                ],
                                selected: {_signUp},
                                onSelectionChanged: (s) => setState(() {
                                  _signUp = s.first;
                                  _error = null;
                                  _info = null;
                                }),
                              ),
                              const SizedBox(height: 18),
                              if (_signUp) ...[
                                TextField(
                                  controller: _name,
                                  textCapitalization: TextCapitalization.words,
                                  decoration: const InputDecoration(
                                    hintText: 'Как тебя зовут?',
                                    prefixIcon: Icon(Icons.person_outline),
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                              TextField(
                                controller: _email,
                                keyboardType: TextInputType.emailAddress,
                                autocorrect: false,
                                decoration: const InputDecoration(
                                  hintText: 'Почта',
                                  prefixIcon: Icon(Icons.mail_outline),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _pass,
                                obscureText: _obscure,
                                onSubmitted: (_) => _busy ? null : _submit(),
                                decoration: InputDecoration(
                                  hintText: 'Пароль',
                                  prefixIcon: const Icon(Icons.lock_outline),
                                  suffixIcon: IconButton(
                                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                                    onPressed: () => setState(() => _obscure = !_obscure),
                                  ),
                                ),
                              ),
                              if (_error != null) ...[
                                const SizedBox(height: 12),
                                Text(_error!, style: const TextStyle(color: Color(0xFFFF8A8A))),
                              ],
                              if (_info != null) ...[
                                const SizedBox(height: 12),
                                Text(_info!, style: const TextStyle(color: Color(0xFF7FE0B0))),
                              ],
                              const SizedBox(height: 18),
                              FilledButton(
                                onPressed: _busy ? null : _submit,
                                child: _busy
                                    ? const SizedBox(
                                        width: 22,
                                        height: 22,
                                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                                      )
                                    : Text(_signUp ? 'Создать аккаунт' : 'Войти'),
                              ),
                              if (!_signUp)
                                TextButton(
                                  onPressed: _busy ? null : _forgot,
                                  child: const Text('Забыли пароль?'),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextButton(
                          onPressed: widget.onGuest,
                          child: const Text(
                            'Продолжить без аккаунта',
                            style: TextStyle(color: Colors.white70),
                          ),
                        ),
                        const Text(
                          'Без аккаунта данные хранятся только на этом устройстве',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white38, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
