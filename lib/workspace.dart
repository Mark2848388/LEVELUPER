import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'logic.dart';
import 'ui.dart';

/// Cloudflare Worker (OpenAI-compatible) для ИИ-наставника.
const _aiChatUrl = 'https://throbbing-grass-315c.claudebote8.workers.dev/v1/chat/completions';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({
    super.key,
    required this.userId,
    required this.authEmail,
    required this.authName,
    required this.dark,
    required this.onTheme,
    required this.onSignOut,
  });
  final String? userId;
  final String authEmail;
  final String authName;
  final bool dark;
  final VoidCallback onTheme;
  final Future<void> Function() onSignOut;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  int tab = 0;
  bool loading = true;
  bool loadError = false;
  bool mentorBusy = false;
  String taskFilter = 'Актуальные';
  String userName = '';
  String email = '';
  String focus = 'Устойчивый ритм и ясные приоритеты';
  List<Map<String, dynamic>> habits = [];
  List<Map<String, dynamic>> goals = [];
  List<Map<String, dynamic>> tasks = [];
  List<Map<String, String>> chat = [];
  final mentorController = TextEditingController();
  final chatScroll = ScrollController();

  String get _storageKey => 'levelup_ws_${widget.userId ?? 'guest'}';
  bool get _remote => widget.userId != null && supabaseReady;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    mentorController.dispose();
    chatScroll.dispose();
    super.dispose();
  }

  // ───────────────────────── данные ─────────────────────────

  String get today => dayKey(DateTime.now());

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic>? data;
    var remoteFailed = false;

    if (_remote) {
      try {
        final row = await Supabase.instance.client
            .from('levelup_workspaces')
            .select('data')
            .eq('id', widget.userId!)
            .maybeSingle();
        if (row != null && row['data'] != null) {
          data = Map<String, dynamic>.from(row['data'] as Map);
        }
      } catch (e) {
        remoteFailed = true;
        debugPrint('Supabase load failed: $e');
      }
    }

    if (data == null) {
      final raw = prefs.getString(_storageKey);
      if (raw != null) {
        try {
          data = jsonDecode(raw) as Map<String, dynamic>;
        } catch (_) {}
      }
    }

    if (data == null && remoteFailed) {
      // Нет ни облака, ни локальной копии — не затираем возможные данные в облаке.
      if (mounted) {
        setState(() {
          loading = false;
          loadError = true;
        });
      }
      return;
    }

    if (data != null) {
      _apply(data);
    } else {
      _initNew();
      await _save();
    }
    if (mounted) setState(() => loading = false);
  }

  void _apply(Map<String, dynamic> d) {
    userName = (d['name'] as String?) ?? _defaultName();
    email = (d['email'] as String?) ?? widget.authEmail;
    focus = (d['focus'] as String?) ?? focus;
    List<Map<String, dynamic>> list(dynamic v) =>
        List<Map<String, dynamic>>.from(((v ?? []) as List).map((e) => Map<String, dynamic>.from(e as Map)));
    habits = list(d['habits']);
    goals = list(d['goals']);
    tasks = list(d['tasks']);
    chat = List<Map<String, String>>.from(
      ((d['chat'] ?? []) as List).map((e) => Map<String, String>.from(e as Map)),
    );
    if (chat.isEmpty) chat = [_greeting()];
  }

  String _defaultName() {
    if (widget.authName.isNotEmpty) return widget.authName;
    if (widget.authEmail.contains('@')) return widget.authEmail.split('@').first;
    return 'Друг';
  }

  Map<String, String> _greeting() => {
        'role': 'assistant',
        'content': 'Привет, $userName! Помогу собрать реалистичный план без перегрузки. С чего начнём?',
      };

  /// Чистое пространство: никаких чужих или тестовых данных.
  void _initNew() {
    userName = _defaultName();
    email = widget.authEmail;
    habits = [];
    goals = [];
    tasks = [];
    chat = [_greeting()];
  }

  Map<String, dynamic> _payload() => {
        'name': userName,
        'email': email,
        'focus': focus,
        'habits': habits,
        'goals': goals,
        'tasks': tasks,
        'chat': chat,
      };

  Future<void> _save() async {
    final payload = _payload();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(payload));
    if (_remote) {
      try {
        await Supabase.instance.client.from('levelup_workspaces').upsert({
          'id': widget.userId,
          'data': payload,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      } catch (e) {
        debugPrint('Supabase save failed: $e');
      }
    }
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(m),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
  }

  /// Применяет изменение, сохраняет и показывает награду/повышение уровня.
  void _change(VoidCallback fn, {String? toast}) {
    final before = level;
    fn();
    setState(() {});
    _save();
    if (level > before) {
      _toast('Новый уровень: $level 🎉');
    } else if (toast != null) {
      _toast(toast);
    }
  }

  // ───────────────────────── вычисления ─────────────────────────

  List<String> _done(Map<String, dynamic> h) => List<String>.from(h['done'] as List);
  bool _habitDoneToday(Map<String, dynamic> h) => _done(h).contains(today);

  int get habitMarks => habits.fold<int>(0, (n, h) => n + _done(h).length);
  int get tasksDoneCount => tasks.where((t) => t['done'] == true).length;
  int get stepsDoneCount =>
      goals.fold<int>(0, (n, g) => n + List<bool>.from(g['checked'] as List).where((v) => v).length);
  int get xp => xpFor(marks: habitMarks, tasksDone: tasksDoneCount, steps: stepsDoneCount);
  int get level => levelFromXp(xp);

  int get doneToday =>
      habits.where(_habitDoneToday).length + tasks.where((t) => t['date'] == today && t['done'] == true).length;
  int get totalToday => habits.length + tasks.where((t) => t['date'] == today).length;
  double get todayFraction => totalToday == 0 ? 0 : doneToday / totalToday;

  Set<String> get _activeDays {
    final s = <String>{};
    for (final h in habits) {
      s.addAll(_done(h));
    }
    for (final t in tasks) {
      final d = t['doneDate'];
      if (t['done'] == true && d is String) s.add(d);
    }
    return s;
  }

  int get overallStreak => streakFromDates(_activeDays);

  int _activityOn(DateTime d) {
    final k = dayKey(d);
    return habits.where((h) => _done(h).contains(k)).length +
        tasks.where((t) => t['done'] == true && t['doneDate'] == k).length;
  }

  String _fmt(String iso) => iso.length >= 10 ? '${iso.substring(8, 10)}.${iso.substring(5, 7)}' : iso;

  ColorScheme get _cs => Theme.of(context).colorScheme;
  Color get _muted => _cs.onSurfaceVariant;

  // ───────────────────────── каркас ─────────────────────────

  static const _labels = ['Главная', 'Привычки', 'Цели', 'Задачи', 'Развитие', 'Статистика', 'Наставник', 'Профиль'];
  static const _icons = [
    Icons.home_rounded,
    Icons.bolt_rounded,
    Icons.flag_rounded,
    Icons.checklist_rounded,
    Icons.trending_up_rounded,
    Icons.donut_large_rounded,
    Icons.auto_awesome,
    Icons.person_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (loadError) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off_rounded, size: 48, color: kPurple),
              const SizedBox(height: 14),
              const Text('Не удалось загрузить данные', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Проверь интернет и попробуй снова', style: TextStyle(color: _muted)),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: () {
                  setState(() {
                    loading = true;
                    loadError = false;
                  });
                  _load();
                },
                child: const Text('Повторить'),
              ),
              TextButton(onPressed: widget.onSignOut, child: const Text('Выйти')),
            ]),
          ),
        ),
      );
    }
    final pages = [_home(), _habits(), _goals(), _tasks(), _development(), _stats(), _mentor(), _profile()];
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth > 760;
      return Scaffold(
        body: SafeArea(
          child: Row(children: [
            if (wide)
              NavigationRail(
                selectedIndex: tab,
                onDestinationSelected: (v) => setState(() => tab = v),
                labelType: NavigationRailLabelType.all,
                leading: Padding(padding: const EdgeInsets.symmetric(vertical: 20), child: _brand()),
                destinations: List.generate(
                  _labels.length,
                  (i) => NavigationRailDestination(icon: Icon(_icons[i]), label: Text(_labels[i])),
                ),
              ),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(key: ValueKey(tab), child: pages[tab]),
              ),
            ),
          ]),
        ),
        floatingActionButton: tab <= 3
            ? FloatingActionButton(onPressed: _onFab, child: const Icon(Icons.add_rounded, size: 28))
            : null,
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: tab > 3 ? 4 : tab,
                onDestinationSelected: (v) {
                  if (v == 4) {
                    _showMore();
                  } else {
                    setState(() => tab = v);
                  }
                },
                destinations: [
                  for (var i = 0; i < 4; i++)
                    NavigationDestination(
                      icon: Icon(_icons[i], color: _muted),
                      selectedIcon: Icon(_icons[i], color: kPurple),
                      label: _labels[i],
                    ),
                  NavigationDestination(
                    icon: Icon(Icons.grid_view_rounded, color: _muted),
                    selectedIcon: const Icon(Icons.grid_view_rounded, color: kPurple),
                    label: 'Ещё',
                  ),
                ],
              ),
      );
    });
  }

  void _onFab() {
    switch (tab) {
      case 1:
        _habitSheet();
      case 2:
        _goalSheet();
      case 3:
        _taskSheet();
      default:
        _quickAdd();
    }
  }

  Future<void> _quickAdd() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _sheetTile(ctx, Icons.bolt_rounded, 'Новая привычка', 'Повторяется каждый день', _habitSheet),
          _sheetTile(ctx, Icons.checklist_rounded, 'Новая задача', 'Одно конкретное действие', _taskSheet),
          _sheetTile(ctx, Icons.flag_rounded, 'Новая цель', 'С шагами и сроком', _goalSheet),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  Widget _sheetTile(BuildContext ctx, IconData icon, String title, String sub, VoidCallback onTap) => ListTile(
        leading: _iconBox(icon),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub),
        onTap: () {
          Navigator.pop(ctx);
          onTap();
        },
      );

  Future<void> _showMore() async {
    const more = <(int, String, IconData)>[
      (4, 'Развитие', Icons.trending_up_rounded),
      (5, 'Статистика', Icons.donut_large_rounded),
      (6, 'ИИ-наставник', Icons.auto_awesome),
      (7, 'Профиль', Icons.person_rounded),
    ];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final item in more)
            ListTile(
              leading: _iconBox(item.$3),
              title: Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () {
                Navigator.pop(ctx);
                setState(() => tab = item.$1);
              },
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }

  // ───────────────────────── общие виджеты ─────────────────────────

  Widget _brand() => Row(mainAxisSize: MainAxisSize.min, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.asset('assets/levelup_icon.png', width: 34, height: 34),
        ),
        const SizedBox(width: 9),
        const Text('LEVELUP', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.4)),
      ]);

  Widget _iconBox(IconData icon, {Color color = kPurple, double size = 42}) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .13),
          borderRadius: BorderRadius.circular(size * .32),
        ),
        child: Icon(icon, color: color, size: size * .5),
      );

  Widget _scroll(List<Widget> children) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 100),
        children: children,
      );

  Widget _heading(String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.8)),
          const SizedBox(height: 4),
          Text(subtitle, style: TextStyle(color: _muted, fontSize: 14)),
        ]),
      );

  Widget _card({required Widget child, EdgeInsets padding = const EdgeInsets.all(18), VoidCallback? onTap}) => Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      );

  Widget _sectionTitle(String title, {String? action, VoidCallback? onAction}) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 6),
        child: Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action)),
        ]),
      );

  Widget _empty(IconData icon, String text, {String? button, VoidCallback? onTap}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _card(
          padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 20),
          child: Column(children: [
            _iconBox(icon, size: 52),
            const SizedBox(height: 12),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: _muted)),
            if (button != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonal(onPressed: onTap, child: Text(button)),
            ],
          ]),
        ),
      );

  Widget _check(bool done, VoidCallback onTap, {Color color = kPurple}) => GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? color : Colors.transparent,
            border: Border.all(color: done ? color : _muted.withValues(alpha: .5), width: 2),
          ),
          child: done ? const Icon(Icons.check_rounded, size: 18, color: Colors.white) : null,
        ),
      );

  Widget _menu(VoidCallback onEdit, VoidCallback onDelete) => PopupMenuButton<String>(
        icon: Icon(Icons.more_vert_rounded, color: _muted),
        onSelected: (v) {
          if (v == 'edit') {
            onEdit();
          } else {
            onDelete();
          }
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'edit', child: Text('Изменить')),
          PopupMenuItem(value: 'del', child: Text('Удалить')),
        ],
      );

  Widget _levelBadge() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: kPurple.withValues(alpha: .13),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.bolt_rounded, size: 16, color: kPurple),
          const SizedBox(width: 4),
          Text('Ур. $level', style: const TextStyle(color: kPurple, fontWeight: FontWeight.w800)),
        ]),
      );

  // ───────────────────────── главная ─────────────────────────

  String get _hello {
    final h = DateTime.now().hour;
    if (h < 5) return 'Доброй ночи';
    if (h < 12) return 'Доброе утро';
    if (h < 18) return 'Добрый день';
    return 'Добрый вечер';
  }

  Widget _home() {
    final todays = tasks.where((t) => t['date'] == today).toList();
    final brandNew = habits.isEmpty && goals.isEmpty && tasks.isEmpty;
    return _scroll([
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_hello, style: TextStyle(color: _muted, fontSize: 14)),
            Text(userName, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.8)),
          ]),
        ),
        _levelBadge(),
      ]),
      const SizedBox(height: 18),
      _hero(),
      const SizedBox(height: 18),
      if (brandNew)
        _card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Добро пожаловать! 👋', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('Пространство чистое — весь прогресс будет только твоим. Начни с малого:', style: TextStyle(color: _muted)),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ActionChip(avatar: const Icon(Icons.bolt_rounded, size: 18), label: const Text('Привычка'), onPressed: _habitSheet),
              ActionChip(avatar: const Icon(Icons.checklist_rounded, size: 18), label: const Text('Задача'), onPressed: _taskSheet),
              ActionChip(avatar: const Icon(Icons.flag_rounded, size: 18), label: const Text('Цель'), onPressed: _goalSheet),
            ]),
          ]),
        ),
      if (!brandNew) ...[
        _sectionTitle('Задачи на сегодня', action: 'Все', onAction: () => setState(() => tab = 3)),
        if (todays.isEmpty) _empty(Icons.event_available_rounded, 'На сегодня задач нет', button: 'Добавить задачу', onTap: _taskSheet),
        ...todays.take(4).map(_taskTile),
        const SizedBox(height: 10),
        _sectionTitle('Привычки', action: 'Все', onAction: () => setState(() => tab = 1)),
        if (habits.isEmpty) _empty(Icons.bolt_rounded, 'Добавь первую привычку', button: 'Создать', onTap: _habitSheet),
        ...habits.take(4).map(_habitTile),
        const SizedBox(height: 10),
        _sectionTitle('Цели', action: 'Все', onAction: () => setState(() => tab = 2)),
        if (goals.isEmpty) _empty(Icons.flag_rounded, 'Поставь цель, к которой хочешь прийти', button: 'Создать', onTap: _goalSheet),
        ...goals.take(3).map(_goalTile),
      ],
    ]);
  }

  Widget _hero() => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: kHeroGradient,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [BoxShadow(color: kPurple.withValues(alpha: .35), blurRadius: 24, offset: const Offset(0, 10))],
        ),
        child: Column(children: [
          Row(children: [
            Ring(
              fraction: todayFraction,
              size: 118,
              stroke: 13,
              colors: const [Colors.white70, Colors.white],
              track: Colors.white24,
              child: Text(
                '${(todayFraction * 100).round()}%',
                style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Прогресс дня', style: TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 2),
                Text('$doneToday из $totalToday',
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(14)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.local_fire_department_rounded, color: Color(0xFFFFC857), size: 18),
                    const SizedBox(width: 5),
                    Text('Серия: $overallStreak', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            Text('Уровень $level', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text('${xp % 100} / 100 XP', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: LinearProgressIndicator(
              value: (xp % 100) / 100,
              minHeight: 8,
              backgroundColor: Colors.white24,
              color: Colors.white,
            ),
          ),
        ]),
      );

  // ───────────────────────── привычки ─────────────────────────

  Widget _habits() => _scroll([
        _heading('Привычки', 'Маленькие повторы создают большие изменения'),
        Row(children: [
          Expanded(child: _miniStat('${habits.length}', 'Активные', Icons.bolt_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _miniStat('${habits.where(_habitDoneToday).length}', 'Сегодня', Icons.today_rounded)),
          const SizedBox(width: 10),
          Expanded(child: _miniStat('$habitMarks', 'Отметок', Icons.check_circle_rounded)),
        ]),
        const SizedBox(height: 16),
        if (habits.isEmpty) _empty(Icons.bolt_rounded, 'Привычек пока нет.\nНачни с одной — например, зарядка или чтение.', button: 'Добавить привычку', onTap: _habitSheet),
        ...habits.map(_habitTile),
      ]);

  Widget _miniStat(String value, String label, IconData icon) => _card(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: kPurple, size: 20),
          const SizedBox(height: 10),
          Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          Text(label, style: TextStyle(fontSize: 11, color: _muted)),
        ]),
      );

  Widget _habitTile(Map<String, dynamic> h) {
    final done = _habitDoneToday(h);
    final days = _done(h);
    final streak = streakFromDates(days);
    final ai = developmentAreas.indexOf(h['area'] as String? ?? '');
    final color = kAreaColors[ai < 0 ? 1 : ai];
    final now = DateTime.now();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _card(
        child: Row(children: [
          _check(done, () {
            _change(() {
              final list = List<String>.from(days);
              if (done) {
                list.remove(today);
              } else {
                list.add(today);
              }
              h['done'] = list;
            }, toast: done ? null : '+10 XP');
          }, color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(h['title'] as String,
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, decoration: done ? TextDecoration.lineThrough : null)),
              const SizedBox(height: 4),
              Row(children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Flexible(child: Text(h['area'] as String, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: _muted))),
                if (streak > 0) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.local_fire_department_rounded, size: 14, color: Color(0xFFFF9F43)),
                  Text('$streak', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                ],
              ]),
              const SizedBox(height: 8),
              Row(children: [
                for (var i = 6; i >= 0; i--)
                  Container(
                    margin: const EdgeInsets.only(right: 5),
                    width: 16,
                    height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: days.contains(dayKey(DateTime(now.year, now.month, now.day - i)))
                          ? color
                          : _muted.withValues(alpha: .2),
                    ),
                  ),
              ]),
            ]),
          ),
          _menu(() => _habitSheet(existing: h), () => _confirmDelete('привычку', () => habits.removeWhere((e) => e['id'] == h['id']))),
        ]),
      ),
    );
  }

  // ───────────────────────── цели ─────────────────────────

  Widget _goals() => _scroll([
        _heading('Цели', 'Раздели важное на понятные шаги'),
        if (goals.isEmpty) _empty(Icons.flag_rounded, 'Целей пока нет.\nПоставь первую и разбей её на шаги.', button: 'Создать цель', onTap: _goalSheet),
        ...goals.map(_goalTile),
      ]);

  Widget _goalTile(Map<String, dynamic> g) {
    final steps = List<String>.from(g['steps'] as List);
    final checked = List<bool>.from(g['checked'] as List);
    final p = progressFromSteps(checked);
    final deadline = g['deadline'] as String? ?? '';
    final nowD = DateTime.now();
    final left = deadline.isEmpty ? null : DateTime.tryParse(deadline)?.difference(DateTime(nowD.year, nowD.month, nowD.day)).inDays;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Ring(
              fraction: p / 100,
              size: 58,
              stroke: 7,
              child: Text('$p%', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(g['title'] as String, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                if ((g['description'] as String? ?? '').isNotEmpty)
                  Text(g['description'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: _muted)),
                if (deadline.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'до ${_fmt(deadline)}${left == null ? '' : left < 0 ? ' · срок прошёл' : ' · осталось $left дн.'}',
                      style: TextStyle(fontSize: 11, color: (left ?? 1) < 0 ? Colors.redAccent : _muted),
                    ),
                  ),
              ]),
            ),
            _menu(() => _goalSheet(existing: g), () => _confirmDelete('цель', () => goals.removeWhere((e) => e['id'] == g['id']))),
          ]),
          if (steps.isNotEmpty) const SizedBox(height: 8),
          ...List.generate(steps.length, (i) {
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _change(() {
                checked[i] = !checked[i];
                g['checked'] = checked;
              }, toast: checked[i] ? '+20 XP' : null),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(children: [
                  Icon(checked[i] ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      size: 22, color: checked[i] ? kPurple : _muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(steps[i],
                        style: TextStyle(fontSize: 13, color: checked[i] ? _muted : null, decoration: checked[i] ? TextDecoration.lineThrough : null)),
                  ),
                ]),
              ),
            );
          }),
        ]),
      ),
    );
  }

  // ───────────────────────── задачи ─────────────────────────

  List<Map<String, dynamic>> get _filteredTasks {
    final list = tasks.where((t) {
      switch (taskFilter) {
        case 'Сегодня':
          return t['date'] == today;
        case 'Актуальные':
          return t['done'] != true;
        case 'Выполненные':
          return t['done'] == true;
        default:
          return true;
      }
    }).toList();
    list.sort((a, b) => '${a['date']} ${a['time']}'.compareTo('${b['date']} ${b['time']}'));
    return list;
  }

  Widget _tasks() => _scroll([
        _heading('Задачи', 'Конкретные действия — и свободная голова'),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final f in const ['Актуальные', 'Сегодня', 'Выполненные', 'Все'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(f),
                  selected: taskFilter == f,
                  onSelected: (_) => setState(() => taskFilter = f),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 14),
        if (_filteredTasks.isEmpty)
          _empty(Icons.checklist_rounded, tasks.isEmpty ? 'Задач пока нет' : 'В этом списке пусто', button: 'Добавить задачу', onTap: _taskSheet),
        ..._filteredTasks.map(_taskTile),
      ]);

  Color _prioColor(String p) => p == 'Высокий' ? const Color(0xFFFF6B6B) : p == 'Средний' ? const Color(0xFFFFB84D) : const Color(0xFF2EC4B6);

  Widget _taskTile(Map<String, dynamic> t) {
    final done = t['done'] == true;
    final overdue = !done && (t['date'] as String).compareTo(today) < 0;
    final prio = t['priority'] as String? ?? 'Средний';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _card(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
        child: Row(children: [
          _check(done, () {
            _change(() {
              t['done'] = !done;
              if (done) {
                t.remove('doneDate');
              } else {
                t['doneDate'] = today;
              }
            }, toast: done ? null : '+15 XP');
          }, color: _prioColor(prio)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t['title'] as String,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: done ? _muted : null, decoration: done ? TextDecoration.lineThrough : null)),
              const SizedBox(height: 3),
              Text(
                '${_fmt(t['date'] as String)} · ${t['time']} · $prio${overdue ? ' · просрочено' : ''}',
                style: TextStyle(fontSize: 11, color: overdue ? Colors.redAccent : _muted),
              ),
            ]),
          ),
          _menu(() => _taskSheet(existing: t), () => _confirmDelete('задачу', () => tasks.removeWhere((e) => e['id'] == t['id']))),
        ]),
      ),
    );
  }

  // ───────────────────────── развитие ─────────────────────────

  Widget _legend(Color c, String title, String sub) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14))),
          Text(sub, style: TextStyle(fontSize: 12, color: _muted)),
        ]),
      );

  Widget _development() {
    final counts = List<double>.generate(developmentAreas.length, (i) => habits.where((h) => h['area'] == developmentAreas[i]).length.toDouble());
    final marks = List<double>.generate(
      developmentAreas.length,
      (i) => habits.where((h) => h['area'] == developmentAreas[i]).fold<int>(0, (n, h) => n + _done(h).length).toDouble(),
    );
    final byMarks = marks.fold<double>(0, (a, b) => a + b) > 0;
    final values = byMarks ? marks : counts;
    return _scroll([
      _heading('Развитие', 'Шесть направлений целостного роста'),
      _card(
        child: Column(children: [
          Donut(
            values: values,
            colors: kAreaColors,
            size: 190,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${habits.length}', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
              Text('привычек', style: TextStyle(color: _muted, fontSize: 12)),
            ]),
          ),
          const SizedBox(height: 14),
          if (habits.isEmpty)
            Text('Добавь привычки, чтобы увидеть баланс по направлениям', textAlign: TextAlign.center, style: TextStyle(color: _muted, fontSize: 12)),
          if (habits.isNotEmpty) Text(byMarks ? 'Доля отметок по направлениям' : 'Доля привычек по направлениям', style: TextStyle(color: _muted, fontSize: 12)),
        ]),
      ),
      const SizedBox(height: 14),
      _card(
        child: Column(children: [
          for (var i = 0; i < developmentAreas.length; i++)
            _legend(kAreaColors[i], developmentAreas[i], '${counts[i].round()} прив. · ${marks[i].round()} отм.'),
        ]),
      ),
    ]);
  }

  // ───────────────────────── статистика ─────────────────────────

  Widget _stats() {
    final now = DateTime.now();
    final week = [for (var i = 6; i >= 0; i--) DateTime(now.year, now.month, now.day - i)];
    final counts = week.map(_activityOn).toList();
    final maxC = counts.fold<int>(1, (a, b) => b > a ? b : a);
    const wd = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    final open = tasks.where((t) => t['done'] != true && (t['date'] as String).compareTo(today) >= 0).length;
    final overdue = tasks.where((t) => t['done'] != true && (t['date'] as String).compareTo(today) < 0).length;
    final tvals = [tasksDoneCount.toDouble(), open.toDouble(), overdue.toDouble()];
    const tcolors = [Color(0xFF2EC4B6), kPurple, Color(0xFFFF6B6B)];
    final top = [...habits]..sort((a, b) => _done(b).length.compareTo(_done(a).length));
    return _scroll([
      _heading('Статистика', 'Динамика, чтобы точнее настраивать ритм'),
      GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        childAspectRatio: 1.55,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: [
          _statCard('Серия дней', '$overallStreak', Icons.local_fire_department_rounded, const Color(0xFFFF9F43)),
          _statCard('Всего XP', '$xp', Icons.bolt_rounded, kPurple),
          _statCard('Задач выполнено', '$tasksDoneCount', Icons.checklist_rounded, const Color(0xFF2EC4B6)),
          _statCard('Отметок привычек', '$habitMarks', Icons.check_circle_rounded, const Color(0xFF4DA3FF)),
        ],
      ),
      const SizedBox(height: 14),
      _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Активность за 7 дней', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 16),
          SizedBox(
            height: 150,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    Text('${counts[i]}', style: TextStyle(fontSize: 11, color: _muted)),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      width: 22,
                      height: 8 + 86.0 * counts[i] / maxC,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        gradient: i == 6
                            ? const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [kIndigo, kSky])
                            : null,
                        color: i == 6 ? null : kPurple.withValues(alpha: counts[i] == 0 ? .12 : .4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(wd[week[i].weekday - 1], style: TextStyle(fontSize: 11, color: i == 6 ? kPurple : _muted, fontWeight: i == 6 ? FontWeight.w800 : null)),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 14),
      _card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Статус задач', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 16),
          Row(children: [
            Donut(
              values: tvals,
              colors: tcolors,
              size: 130,
              stroke: 18,
              child: Text('${tasks.length}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(children: [
                _legend(tcolors[0], 'Выполнено', '$tasksDoneCount'),
                _legend(tcolors[1], 'В работе', '$open'),
                _legend(tcolors[2], 'Просрочено', '$overdue'),
              ]),
            ),
          ]),
        ]),
      ),
      if (top.isNotEmpty) ...[
        const SizedBox(height: 14),
        _card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Лучшие привычки', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 10),
            for (final h in top.take(5))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(child: Text(h['title'] as String)),
                  Text('${_done(h).length} отм.', style: const TextStyle(color: kPurple, fontWeight: FontWeight.w700)),
                ]),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 14),
      OutlinedButton.icon(onPressed: _export, icon: const Icon(Icons.download_outlined), label: const Text('Экспортировать данные')),
    ]);
  }

  Widget _statCard(String title, String value, IconData icon, Color color) => _card(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _iconBox(icon, color: color, size: 34),
          const Spacer(),
          Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          Text(title, style: TextStyle(fontSize: 11, color: _muted)),
        ]),
      );

  // ───────────────────────── наставник ─────────────────────────

  Widget _mentor() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
        child: Align(alignment: Alignment.centerLeft, child: _heading('ИИ-наставник', 'Спокойный собеседник для целей и фокуса')),
      ),
      Expanded(
        child: ListView(
          controller: chatScroll,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          children: [
            for (final m in chat)
              Align(
                alignment: m['role'] == 'user' ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    gradient: m['role'] == 'user' ? kHeroGradient : null,
                    color: m['role'] == 'user' ? null : _cs.surface,
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(20),
                      topRight: const Radius.circular(20),
                      bottomLeft: Radius.circular(m['role'] == 'user' ? 20 : 5),
                      bottomRight: Radius.circular(m['role'] == 'user' ? 5 : 20),
                    ),
                  ),
                  child: Text(m['content'] ?? '', style: TextStyle(fontSize: 14, height: 1.35, color: m['role'] == 'user' ? Colors.white : null)),
                ),
              ),
            if (mentorBusy)
              Row(children: [
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Text('Наставник думает…', style: TextStyle(fontSize: 12, color: _muted)),
              ]),
          ],
        ),
      ),
      SizedBox(
        height: 42,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          children: [
            for (final s in const ['Составь план на сегодня', 'Как не перегрузить себя?', 'Что улучшить на неделе?'])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ActionChip(label: Text(s, style: const TextStyle(fontSize: 12)), onPressed: mentorBusy ? null : () => _sendMentor(s)),
              ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: mentorController,
              enabled: !mentorBusy,
              textInputAction: TextInputAction.send,
              decoration: const InputDecoration(hintText: 'Напиши, что тебя волнует…'),
              onSubmitted: mentorBusy ? null : (_) => _sendMentorFromField(),
            ),
          ),
          const SizedBox(width: 10),
          IconButton.filled(
            style: IconButton.styleFrom(backgroundColor: kPurple, minimumSize: const Size(52, 52)),
            onPressed: mentorBusy ? null : _sendMentorFromField,
            icon: const Icon(Icons.arrow_upward_rounded, color: Colors.white),
          ),
        ]),
      ),
    ]);
  }

  void _sendMentorFromField() {
    final text = mentorController.text;
    mentorController.clear();
    _sendMentor(text);
  }

  void _scrollChat() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (chatScroll.hasClients) {
        chatScroll.animateTo(chatScroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  String _mentorSystemPrompt() {
    final habitLines = habits.map((h) => '- ${h['title']} (${h['area']}, отметок: ${_done(h).length})').join('\n');
    final goalLines = goals.map((g) => '- ${g['title']} (${progressFromSteps(List<bool>.from(g['checked'] as List))}%)').join('\n');
    final taskLines = tasks.where((t) => t['done'] != true).take(8).map((t) => '- ${t['title']} (${t['date']}, ${t['priority']})').join('\n');
    return '''
Ты - спокойный ИИ-наставник приложения LEVELUP. Помогаешь с привычками, целями, фокусом и устойчивым ритмом.
Отвечай по-русски, кратко (2-6 предложений), по делу, без морализаторства.
Контекст пользователя:
Имя: $userName
Фокус: $focus
Привычки:
${habitLines.isEmpty ? '(пока нет)' : habitLines}
Цели:
${goalLines.isEmpty ? '(пока нет)' : goalLines}
Открытые задачи:
${taskLines.isEmpty ? '(пока нет)' : taskLines}
'''
        .trim();
  }

  Future<void> _sendMentor(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || mentorBusy) return;
    setState(() {
      chat.add({'role': 'user', 'content': trimmed});
      mentorBusy = true;
    });
    _scrollChat();
    await _save();

    try {
      final messages = <Map<String, String>>[
        {'role': 'system', 'content': _mentorSystemPrompt()},
        ...chat.map((m) => {'role': m['role'] ?? 'user', 'content': m['content'] ?? ''}),
      ];
      final limited = messages.length > 13 ? [messages.first, ...messages.sublist(messages.length - 12)] : messages;
      final res = await http
          .post(
            Uri.parse(_aiChatUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'model': 'openai/gpt-oss-120b', 'messages': limited, 'temperature': 0.7, 'max_tokens': 600}),
          )
          .timeout(const Duration(seconds: 45));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final choices = body['choices'] as List?;
        final content = choices != null && choices.isNotEmpty ? (choices[0]['message']?['content'] as String?)?.trim() : null;
        chat.add({'role': 'assistant', 'content': (content == null || content.isEmpty) ? 'Не удалось получить ответ. Попробуй ещё раз.' : content});
      } else {
        chat.add({'role': 'assistant', 'content': 'Сервис наставника временно недоступен (код ${res.statusCode}). Попробуй позже.'});
      }
    } catch (e) {
      chat.add({'role': 'assistant', 'content': 'Не удалось связаться с наставником. Проверь интернет и попробуй снова.'});
      debugPrint('Mentor error: $e');
    }

    if (!mounted) return;
    setState(() => mentorBusy = false);
    _scrollChat();
    await _save();
  }

  // ───────────────────────── профиль ─────────────────────────

  Widget _profile() => _scroll([
        _heading('Профиль', 'Настрой пространство под себя'),
        _card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: kHeroGradient),
                child: Text(userName.isEmpty ? '?' : userName[0].toUpperCase(),
                    style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(userName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  Text(email.isEmpty ? 'Без аккаунта · данные на устройстве' : email, style: TextStyle(fontSize: 12, color: _muted)),
                ]),
              ),
              _levelBadge(),
            ]),
            const Divider(height: 28),
            Text('Главный фокус', style: TextStyle(color: _muted, fontSize: 12)),
            const SizedBox(height: 4),
            Text(focus, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            OutlinedButton.icon(onPressed: _editProfile, icon: const Icon(Icons.edit_outlined), label: const Text('Изменить профиль')),
          ]),
        ),
        const SizedBox(height: 12),
        _card(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          child: Column(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Тёмная тема'),
              secondary: const Icon(Icons.dark_mode_outlined),
              value: widget.dark,
              onChanged: (_) => widget.onTheme(),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(_remote ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, color: _remote ? Colors.green : null),
              title: const Text('Синхронизация'),
              subtitle: Text(_remote ? 'Данные в облаке, доступны на любом устройстве' : 'Только на этом устройстве'),
            ),
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.download_outlined), title: const Text('Экспортировать данные'), onTap: _export),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.restart_alt_rounded),
              title: const Text('Начать прогресс заново'),
              onTap: () => _confirmDelete('весь прогресс', () {
                _initNew();
              }),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: _confirmSignOut,
          icon: Icon(widget.userId == null ? Icons.login_rounded : Icons.logout_rounded),
          label: Text(widget.userId == null ? 'Войти или создать аккаунт' : 'Выйти из аккаунта'),
        ),
      ]);

  Future<void> _confirmSignOut() async {
    if (widget.userId == null) {
      await widget.onSignOut();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Выйти из аккаунта?'),
        content: const Text('Данные сохранены в облаке — они снова появятся после входа.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Выйти')),
        ],
      ),
    );
    if (ok == true) await widget.onSignOut();
  }

  Future<void> _editProfile() async {
    final nameC = TextEditingController(text: userName);
    final focusC = TextEditingController(text: focus);
    await _sheet('Профиль', (ctx, setS) => [
          TextField(controller: nameC, decoration: const InputDecoration(labelText: 'Имя')),
          const SizedBox(height: 12),
          TextField(controller: focusC, decoration: const InputDecoration(labelText: 'Главный фокус')),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () {
              _change(() {
                if (nameC.text.trim().isNotEmpty) userName = nameC.text.trim();
                focus = focusC.text.trim().isEmpty ? focus : focusC.text.trim();
              });
              Navigator.pop(ctx);
            },
            child: const Text('Сохранить'),
          ),
        ]);
  }

  // ───────────────────────── формы ─────────────────────────

  Future<void> _sheet(String title, List<Widget> Function(BuildContext, StateSetter) body) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              ...body(ctx, setS),
            ]),
          ),
        ),
      ),
    );
  }

  String _newId() => DateTime.now().microsecondsSinceEpoch.toString();

  Future<void> _habitSheet({Map<String, dynamic>? existing}) async {
    final title = TextEditingController(text: existing?['title'] as String? ?? '');
    var area = existing?['area'] as String? ?? developmentAreas[0];
    await _sheet(existing == null ? 'Новая привычка' : 'Изменить привычку', (ctx, setS) => [
          TextField(controller: title, autofocus: existing == null, decoration: const InputDecoration(labelText: 'Название')),
          const SizedBox(height: 16),
          Text('Направление', style: TextStyle(color: _muted, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < developmentAreas.length; i++)
              ChoiceChip(
                label: Text(developmentAreas[i]),
                selected: area == developmentAreas[i],
                selectedColor: kAreaColors[i].withValues(alpha: .25),
                onSelected: (_) => setS(() => area = developmentAreas[i]),
              ),
          ]),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              final t = title.text.trim();
              if (t.isEmpty) return;
              _change(() {
                if (existing != null) {
                  existing['title'] = t;
                  existing['area'] = area;
                } else {
                  habits.add({'id': _newId(), 'title': t, 'description': '', 'area': area, 'done': <String>[]});
                }
              });
              Navigator.pop(ctx);
            },
            child: Text(existing == null ? 'Добавить' : 'Сохранить'),
          ),
        ]);
  }

  Future<void> _goalSheet({Map<String, dynamic>? existing}) async {
    final title = TextEditingController(text: existing?['title'] as String? ?? '');
    final desc = TextEditingController(text: existing?['description'] as String? ?? '');
    final steps = TextEditingController(text: existing == null ? '' : List<String>.from(existing['steps'] as List).join('\n'));
    var deadline = DateTime.tryParse(existing?['deadline'] as String? ?? '') ?? DateTime.now().add(const Duration(days: 30));
    await _sheet(existing == null ? 'Новая цель' : 'Изменить цель', (ctx, setS) => [
          TextField(controller: title, autofocus: existing == null, decoration: const InputDecoration(labelText: 'Название цели')),
          const SizedBox(height: 12),
          TextField(controller: desc, decoration: const InputDecoration(labelText: 'Описание (необязательно)')),
          const SizedBox(height: 12),
          TextField(
            controller: steps,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(labelText: 'Шаги', hintText: 'Каждый шаг с новой строки'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              final picked = await showDatePicker(
                context: ctx,
                firstDate: DateTime.now().subtract(const Duration(days: 365)),
                lastDate: DateTime.now().add(const Duration(days: 3650)),
                initialDate: deadline,
              );
              if (picked != null) setS(() => deadline = picked);
            },
            icon: const Icon(Icons.calendar_today_rounded, size: 18),
            label: Text('Срок: ${deadline.day.toString().padLeft(2, '0')}.${deadline.month.toString().padLeft(2, '0')}.${deadline.year}'),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              final t = title.text.trim();
              if (t.isEmpty) return;
              final parts = steps.text.split(RegExp(r'[\n;]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
              _change(() {
                if (existing != null) {
                  final old = List<bool>.from(existing['checked'] as List);
                  existing['title'] = t;
                  existing['description'] = desc.text.trim();
                  existing['steps'] = parts;
                  existing['checked'] = List<bool>.generate(parts.length, (i) => i < old.length ? old[i] : false);
                  existing['deadline'] = dayKey(deadline);
                } else {
                  goals.add({
                    'id': _newId(),
                    'title': t,
                    'description': desc.text.trim(),
                    'category': 'Личное развитие',
                    'deadline': dayKey(deadline),
                    'steps': parts,
                    'checked': List<bool>.filled(parts.length, false),
                  });
                }
              });
              Navigator.pop(ctx);
            },
            child: Text(existing == null ? 'Создать' : 'Сохранить'),
          ),
        ]);
  }

  Future<void> _taskSheet({Map<String, dynamic>? existing}) async {
    final title = TextEditingController(text: existing?['title'] as String? ?? '');
    var date = DateTime.tryParse(existing?['date'] as String? ?? '') ?? DateTime.now();
    var priority = existing?['priority'] as String? ?? 'Средний';
    var time = existing?['time'] as String? ?? '09:00';
    await _sheet(existing == null ? 'Новая задача' : 'Изменить задачу', (ctx, setS) => [
          TextField(controller: title, autofocus: existing == null, decoration: const InputDecoration(labelText: 'Что нужно сделать?')),
          const SizedBox(height: 16),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'Высокий', label: Text('Высокий')),
              ButtonSegment(value: 'Средний', label: Text('Средний')),
              ButtonSegment(value: 'Низкий', label: Text('Низкий')),
            ],
            selected: {priority},
            onSelectionChanged: (s) => setS(() => priority = s.first),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    firstDate: DateTime.now().subtract(const Duration(days: 365)),
                    lastDate: DateTime.now().add(const Duration(days: 3650)),
                    initialDate: date,
                  );
                  if (picked != null) setS(() => date = picked);
                },
                icon: const Icon(Icons.calendar_today_rounded, size: 18),
                label: Text('${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final parts = time.split(':');
                  final picked = await showTimePicker(
                    context: ctx,
                    initialTime: TimeOfDay(hour: int.tryParse(parts[0]) ?? 9, minute: int.tryParse(parts[1]) ?? 0),
                  );
                  if (picked != null) {
                    setS(() => time = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
                  }
                },
                icon: const Icon(Icons.schedule_rounded, size: 18),
                label: Text(time),
              ),
            ),
          ]),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () {
              final t = title.text.trim();
              if (t.isEmpty) return;
              _change(() {
                if (existing != null) {
                  existing['title'] = t;
                  existing['date'] = dayKey(date);
                  existing['time'] = time;
                  existing['priority'] = priority;
                } else {
                  tasks.add({'id': _newId(), 'title': t, 'date': dayKey(date), 'time': time, 'priority': priority, 'done': false});
                }
              });
              Navigator.pop(ctx);
            },
            child: Text(existing == null ? 'Добавить' : 'Сохранить'),
          ),
        ]);
  }

  Future<void> _confirmDelete(String what, VoidCallback action) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить $what?'),
        content: const Text('Это действие нельзя отменить.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _change(action);
            },
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
  }

  Future<void> _export() async {
    final data = const JsonEncoder.withIndent('  ').convert(_payload());
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Экспорт данных'),
        content: SizedBox(width: 400, height: 300, child: SingleChildScrollView(child: SelectableText(data, style: const TextStyle(fontSize: 11)))),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: data));
              if (ctx.mounted) Navigator.pop(ctx);
              _toast('Скопировано в буфер обмена');
            },
            child: const Text('Копировать'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Закрыть')),
        ],
      ),
    );
  }
}
