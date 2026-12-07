import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

const developmentAreas = <String>[
  'Физическое здоровье', 'Интеллект и обучение',
  'Дисциплина и продуктивность', 'Финансовая грамотность',
  'Социальные навыки', 'Творчество',
];

int progressFromSteps(List<bool> steps) => steps.isEmpty
    ? 0
    : (steps.where((v) => v).length / steps.length * 100).round();

const _purple = Color(0xFF7657E8);
const _ink = Color(0xFF171827);

/// Cloudflare Worker (OpenAI-compatible) for AI mentor
const _aiBaseUrl = 'https://throbbing-grass-315c.claudebote8.workers.dev';
const _aiChatUrl = '$_aiBaseUrl/v1/chat/completions';

bool supabaseReady = false;
bool get supabaseEnabled => supabaseReady;

/// Defaults for this project (can still be overridden via --dart-define).
const _defaultSupabaseUrl = 'https://umipwilgvuccxssbzwwk.supabase.co';
const _defaultSupabaseAnonKey = 'sb_publishable_wgmCBFpiSHX3KhdgFXThBw_2J-rkJ7K';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const url = String.fromEnvironment('SUPABASE_URL', defaultValue: _defaultSupabaseUrl);
  const key = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: _defaultSupabaseAnonKey);
  if (url.isNotEmpty && key.isNotEmpty) {
    await Supabase.initialize(url: url, anonKey: key);
    supabaseReady = true;
  }
  runApp(const LevelUpApp());
}

class LevelUpApp extends StatefulWidget {
  const LevelUpApp({super.key});
  @override
  State<LevelUpApp> createState() => _LevelUpAppState();
}

class _LevelUpAppState extends State<LevelUpApp> {
  bool dark = false;
  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _purple,
      brightness: dark ? Brightness.dark : Brightness.light,
      surface: dark ? const Color(0xFF171824) : Colors.white,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'LEVELUP',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: dark ? const Color(0xFF10111A) : const Color(0xFFF7F7FB),
        fontFamily: 'Roboto',
        cardTheme: CardThemeData(
          elevation: 0,
          color: scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: scheme.outlineVariant.withValues(alpha: .55)),
          ),
          margin: EdgeInsets.zero,
        ),
        appBarTheme: AppBarTheme(
          backgroundColor: dark ? const Color(0xFF10111A) : const Color(0xFFF7F7FB),
          surfaceTintColor: Colors.transparent,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: scheme.surfaceContainerHighest.withValues(alpha: .45),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
        ),
      ),
      home: WorkspaceScreen(
        dark: dark,
        onTheme: () => setState(() => dark = !dark),
      ),
    );
  }
}

class WorkspaceScreen extends StatefulWidget {
  final bool dark;
  final VoidCallback onTheme;
  const WorkspaceScreen({super.key, required this.dark, required this.onTheme});
  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  int tab = 0;
  bool loading = true;
  bool mentorBusy = false;
  String workspaceId = '';
  String userName = 'Алексей';
  String email = '';
  String focus = 'Устойчивый ритм и ясные приоритеты';
  List<Map<String, dynamic>> habits = [];
  List<Map<String, dynamic>> goals = [];
  List<Map<String, dynamic>> tasks = [];
  List<Map<String, String>> chat = [];
  static const _key = 'levelup_workspace_v1';
  static const _idKey = 'levelup_workspace_id';
  final mentorController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    mentorController.dispose();
    super.dispose();
  }

  String get today => DateTime.now().toIso8601String().substring(0, 10);
  String dateAfter(int days) => DateTime.now().add(Duration(days: days)).toIso8601String().substring(0, 10);

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    workspaceId = prefs.getString(_idKey) ?? '';
    if (workspaceId.isEmpty) {
      workspaceId = const Uuid().v4();
      await prefs.setString(_idKey, workspaceId);
    }

    Map<String, dynamic>? data;

    // 1) Try Supabase if configured
    if (supabaseEnabled) {
      try {
        final row = await Supabase.instance.client
            .from('levelup_workspaces')
            .select('data')
            .eq('id', workspaceId)
            .maybeSingle();
        if (row != null && row['data'] != null) {
          data = Map<String, dynamic>.from(row['data'] as Map);
        }
      } catch (e) {
        debugPrint('Supabase load failed: $e');
      }
    }

    // 2) Fallback to local storage
    if (data == null) {
      final raw = prefs.getString(_key);
      if (raw != null) {
        data = jsonDecode(raw) as Map<String, dynamic>;
      }
    }

    if (data != null) {
      userName = data['name'] ?? userName;
      email = data['email'] ?? '';
      focus = data['focus'] ?? focus;
      habits = List<Map<String, dynamic>>.from((data['habits'] ?? []).map((e) => Map<String, dynamic>.from(e)));
      goals = List<Map<String, dynamic>>.from((data['goals'] ?? []).map((e) => Map<String, dynamic>.from(e)));
      tasks = List<Map<String, dynamic>>.from((data['tasks'] ?? []).map((e) => Map<String, dynamic>.from(e)));
      chat = List<Map<String, String>>.from((data['chat'] ?? []).map((e) => Map<String, String>.from(e)));
    } else {
      _seed();
      await _save();
    }
    if (mounted) setState(() => loading = false);
  }

  void _seed() {
    habits = [
      {'id':'h1','title':'Читать 20 минут','description':'Книга или качественная статья','area':developmentAreas[1],'done':<String>[],'streak':0},
      {'id':'h2','title':'Утренняя зарядка','description':'10 минут движения','area':developmentAreas[0],'done':<String>[],'streak':0},
      {'id':'h3','title':'Планировать день','description':'Пять минут на ясные приоритеты','area':developmentAreas[2],'done':<String>[],'streak':0},
    ];
    goals = [
      {'id':'g1','title':'Укрепить физическую форму','description':'Собрать устойчивый режим тренировок','category':'Спорт','deadline':dateAfter(45),'steps':['Выбрать график занятий','Провести 12 тренировок','Настроить питание на неделю'],'checked':[true,false,false]},
      {'id':'g2','title':'Прочитать 6 книг','description':'Развивать мышление через глубокое чтение','category':'Образование','deadline':dateAfter(90),'steps':['Составить список книг','Прочитать первую книгу','Вести заметки'],'checked':[true,true,false]},
    ];
    tasks = [
      {'id':'t1','title':'Подготовить план недели','date':today,'time':'09:30','priority':'Высокий','done':true},
      {'id':'t2','title':'Глубокая работа над проектом','date':today,'time':'11:00','priority':'Высокий','done':false},
      {'id':'t3','title':'Тренировка','date':today,'time':'18:30','priority':'Средний','done':false},
    ];
    chat = [{'role':'assistant','content':'Привет! Помогу собрать реалистичный план без перегрузки. С чего начнём?'}];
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
    await prefs.setString(_key, jsonEncode(payload));
    if (workspaceId.isNotEmpty) {
      await prefs.setString(_idKey, workspaceId);
    }

    if (supabaseEnabled && workspaceId.isNotEmpty) {
      try {
        await Supabase.instance.client.from('levelup_workspaces').upsert({
          'id': workspaceId,
          'data': payload,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      } catch (e) {
        debugPrint('Supabase save failed: $e');
      }
    }
  }

  void _refresh() { setState(() {}); _save(); }
  int get doneToday => habits.where((h) => (h['done'] as List).contains(today)).length +
      tasks.where((t) => t['date'] == today && t['done'] == true).length;
  int get totalToday => habits.length + tasks.where((t) => t['date'] == today).length;
  int get percent => totalToday == 0 ? 0 : (doneToday / totalToday * 100).round();

  @override
  Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final pages = [
      _dashboard(), _habits(), _goals(), _tasks(), _development(), _analytics(), _mentor(), _profile(),
    ];
    const labels = ['Главная','Привычки','Цели','Задачи','Развитие','Статистика','Наставник','Профиль'];
    const icons = [Icons.home_rounded,Icons.check_circle_outline,Icons.flag_outlined,Icons.checklist_rounded,Icons.trending_up,Icons.bar_chart_rounded,Icons.auto_awesome,Icons.person_outline];
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth > 760;
      return Scaffold(
        body: SafeArea(child: Row(children: [
          if (wide) NavigationRail(
            selectedIndex: tab, onDestinationSelected: (v) => setState(() => tab = v),
            labelType: NavigationRailLabelType.all,
            leading: Padding(padding: const EdgeInsets.symmetric(vertical: 22), child: _brand()),
            destinations: List.generate(labels.length, (i) => NavigationRailDestination(
              icon: Icon(icons[i]), selectedIcon: Icon(icons[i], color: _purple), label: Text(labels[i]),
            )),
          ),
          Expanded(child: Column(children: [
            _topBar(),
            Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: KeyedSubtree(key: ValueKey(tab), child: pages[tab]))),
          ])),
        ])),
        bottomNavigationBar: wide ? null : NavigationBar(
          selectedIndex: tab > 4 ? 0 : tab,
          onDestinationSelected: (v) { if (v == 4) { _showMore(); } else { setState(() => tab = v); } },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Главная'),
            NavigationDestination(icon: Icon(Icons.check_circle_outline), label: 'Привычки'),
            NavigationDestination(icon: Icon(Icons.flag_outlined), label: 'Цели'),
            NavigationDestination(icon: Icon(Icons.checklist), label: 'Задачи'),
            NavigationDestination(icon: Icon(Icons.more_horiz), label: 'Ещё'),
          ],
        ),
      );
    });
  }

  Future<void> _showMore() async {
    const more = <(int, String, IconData)>[
      (4, 'Развитие', Icons.trending_up),
      (5, 'Статистика', Icons.bar_chart_rounded),
      (6, 'ИИ-наставник', Icons.auto_awesome),
      (7, 'Профиль', Icons.person_outline),
    ];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: more.map((item) => ListTile(
            leading: Icon(item.$3, color: _purple),
            title: Text(item.$2),
            onTap: () {
              Navigator.pop(ctx);
              setState(() => tab = item.$1);
            },
          )).toList(),
        ),
      ),
    );
  }

  Widget _brand() => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 34,height: 34,decoration: BoxDecoration(gradient: const LinearGradient(colors:[Color(0xFF7855EA),Color(0xFF47B8E9)]),borderRadius: BorderRadius.circular(11)),child: const Icon(Icons.stacked_line_chart,color:Colors.white,size:21)),
    const SizedBox(width:9), const Text('LEVELUP',style:TextStyle(fontWeight:FontWeight.w900,letterSpacing:1.2)),
  ]);

  Widget _topBar() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
    child: Row(children: [
      if (MediaQuery.sizeOf(context).width <= 760) _brand(),
      const Spacer(),
      IconButton(onPressed: widget.onTheme, icon: Icon(widget.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined)),
      CircleAvatar(radius:17,backgroundColor:_purple.withValues(alpha:.12),child:Text(userName.isEmpty?'А':userName[0].toUpperCase(),style:const TextStyle(color:_purple,fontWeight:FontWeight.bold))),
    ]),
  );

  Widget _scroll(List<Widget> children) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
    children: children,
  );
  Widget _heading(String title, String subtitle, {IconData icon = Icons.auto_awesome}) => Padding(
    padding: const EdgeInsets.only(bottom:18),
    child: Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(width:42,height:42,decoration:BoxDecoration(color:_purple.withValues(alpha:.11),borderRadius:BorderRadius.circular(13)),child:Icon(icon,color:_purple)),
      const SizedBox(width:13),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w800,letterSpacing:-.6)),
        const SizedBox(height:4),Text(subtitle,style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:13)),
      ])),
    ]),
  );
  Widget _card({required Widget child, EdgeInsets padding = const EdgeInsets.all(18)}) => Card(child:Padding(padding:padding,child:child));
  Widget _progress(double value, {double height=7}) => ClipRRect(borderRadius:BorderRadius.circular(20),child:LinearProgressIndicator(value:value.clamp(0,1),minHeight:height,backgroundColor:Theme.of(context).colorScheme.surfaceContainerHighest,color:_purple));

  Widget _dashboard() {
    final todayTasks = tasks.where((t)=>t['date']==today).toList();
    final activeGoals = goals.length;
    return _scroll([
      Text('ТВОЁ ПРОСТРАНСТВО',style:TextStyle(fontSize:10,letterSpacing:1.6,fontWeight:FontWeight.w800,color:_purple)),
      const SizedBox(height:8),
      Text('Добрый день, $userName',style:Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight:FontWeight.w800,letterSpacing:-1)),
      const SizedBox(height:5),Text('Маленькие шаги. Осознанный ритм. Реальные изменения.',style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant)),
      const SizedBox(height:20),
      _card(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Expanded(child:Text('Твой ритм сегодня',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold))),Text('$percent%',style:const TextStyle(fontSize:25,fontWeight:FontWeight.w800,color:_purple))]),
        const SizedBox(height:13),_progress(percent/100,height:10),
        const SizedBox(height:13),Text('$doneToday из $totalToday действий выполнено',style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:12)),
        const Divider(height:25),
        Row(children:[
          _metric('$doneToday','Выполнено'),_metric('${habits.length}','Привычки'),_metric('$activeGoals','Активные цели'),
        ]),
      ])),
      const SizedBox(height:16),
      _sectionTitle('Ближайшие задачи', action: 'Добавить', onAction:()=>_taskDialog()),
      if (todayTasks.isEmpty) _empty('На сегодня задач пока нет'),
      ...todayTasks.take(4).map(_taskTile),
      const SizedBox(height:14),
      _sectionTitle('Привычки сегодня',action:'Все привычки',onAction:()=>setState(()=>tab=1)),
      ...habits.take(4).map(_habitTile),
      const SizedBox(height:14),
      _sectionTitle('Активные цели',action:'Все цели',onAction:()=>setState(()=>tab=2)),
      ...goals.take(3).map(_goalTile),
    ]);
  }

  Widget _metric(String value,String label)=>Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(value,style:const TextStyle(fontSize:21,fontWeight:FontWeight.w800)),Text(label,style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant)),
  ]));

  Widget _sectionTitle(String title,{String? action,VoidCallback? onAction})=>Padding(
    padding:const EdgeInsets.only(bottom:9),
    child:Row(children:[Expanded(child:Text(title,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:16))),if(action!=null)TextButton(onPressed:onAction,child:Text(action))]),
  );
  Widget _empty(String text)=>Padding(padding:const EdgeInsets.all(22),child:Center(child:Text(text,style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant))));

  Widget _habits()=>_scroll([
    _heading('Привычки','Небольшие повторяющиеся действия создают большие изменения.',icon:Icons.check_circle_outline),
    _card(child:Row(children:[_metric('${habits.length}','Активные'),_metric('${habits.where((h)=>(h['done'] as List).contains(today)).length}','Сегодня'),_metric('${habits.fold<int>(0,(n,h)=>n+(h['done'] as List).length)}','Всего отметок')])),
    const SizedBox(height:16),_sectionTitle('Твои привычки',action:'Добавить',onAction:()=>_habitDialog()),
    if(habits.isEmpty)_empty('Добавь первую привычку'),
    ...habits.map(_habitTile),
  ]);

  Widget _habitTile(Map<String,dynamic> h) {
    final done=(h['done'] as List).contains(today);
    return Padding(padding:const EdgeInsets.only(bottom:9),child:_card(child:Row(children:[
      Container(width:38,height:38,decoration:BoxDecoration(color:_purple.withValues(alpha:.1),borderRadius:BorderRadius.circular(12)),child:const Icon(Icons.bolt,color:_purple)),
      const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(h['title'],style:const TextStyle(fontWeight:FontWeight.w700)),Text(h['area'],style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant)),
      ])),
      IconButton(onPressed:(){final list=List<String>.from(h['done']);done?list.remove(today):list.add(today);h['done']=list;_refresh();},icon:Icon(done?Icons.check_circle:Icons.radio_button_unchecked,color:done?Colors.green:_purple)),
    ])));
  }

  Widget _goals()=>_scroll([
    _heading('Цели','Раздели важное на понятные шаги и двигайся последовательно.',icon:Icons.flag_outlined),
    _sectionTitle('Активные цели',action:'Новая цель',onAction:()=>_goalDialog()),
    if(goals.isEmpty)_empty('Добавь цель, к которой хочешь прийти'),
    ...goals.map(_goalTile),
  ]);

  Widget _goalTile(Map<String,dynamic> g) {
    final steps=List<String>.from(g['steps']); final checked=List<bool>.from(g['checked']);
    final p=progressFromSteps(checked);
    return Padding(padding:const EdgeInsets.only(bottom:11),child:_card(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[Expanded(child:Text(g['title'],style:const TextStyle(fontWeight:FontWeight.w800,fontSize:15))),Text('$p%',style:const TextStyle(color:_purple,fontWeight:FontWeight.w800))]),
      const SizedBox(height:6),Text(g['description'],style:TextStyle(fontSize:12,color:Theme.of(context).colorScheme.onSurfaceVariant)),
      const SizedBox(height:12),_progress(p/100),
      const SizedBox(height:9),...List.generate(steps.length,(i)=>CheckboxListTile(
        dense:true,contentPadding:EdgeInsets.zero,controlAffinity:ListTileControlAffinity.leading,
        title:Text(steps[i],style:TextStyle(fontSize:12,decoration:checked[i]?TextDecoration.lineThrough:null)),
        value:checked[i],onChanged:(v){checked[i]=v??false;g['checked']=checked;_refresh();},
      )),
      Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()=>_confirmDelete('цель',()=>goals.removeWhere((e)=>e['id']==g['id'])),icon:const Icon(Icons.delete_outline,size:16),label:const Text('Удалить'))),
    ])));
  }

  Widget _tasks()=>_scroll([
    _heading('Задачи','Планируй конкретные действия и освобождай внимание.',icon:Icons.checklist),
    _sectionTitle('Список задач',action:'Добавить задачу',onAction:()=>_taskDialog()),
    if(tasks.isEmpty)_empty('Задач пока нет'),
    ...tasks.map(_taskTile),
  ]);

  Widget _taskTile(Map<String,dynamic> t) {
    final done=t['done']==true;
    return Padding(padding:const EdgeInsets.only(bottom:8),child:_card(padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),child:Row(children:[
      Checkbox(value:done,onChanged:(v){t['done']=v??false;_refresh();}),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(t['title'],style:TextStyle(fontWeight:FontWeight.w600,decoration:done?TextDecoration.lineThrough:null)),
        Text('${t['date']} · ${t['time']} · ${t['priority']}',style:TextStyle(fontSize:10,color:Theme.of(context).colorScheme.onSurfaceVariant)),
      ])),
      IconButton(onPressed:()=>_confirmDelete('задачу',()=>tasks.removeWhere((e)=>e['id']==t['id'])),icon:const Icon(Icons.close,size:18)),
    ])));
  }

  Widget _development()=>_scroll([
    _heading('Развитие','Шесть направлений для спокойного, целостного прогресса.',icon:Icons.trending_up),
    _card(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Развивайся целостно',style:TextStyle(fontSize:17,fontWeight:FontWeight.w800)),
      const SizedBox(height:6),Text('Прогресс складывается из привычек, задач и шагов к целям.',style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:12)),
    ])),
    const SizedBox(height:14),
    ...List.generate(developmentAreas.length,(i)=>Padding(padding:const EdgeInsets.only(bottom:9),child:_card(child:Row(children:[
      CircleAvatar(backgroundColor:_purple.withValues(alpha:.1),child:Icon([Icons.favorite_outline,Icons.menu_book,Icons.center_focus_strong,Icons.account_balance_wallet,Icons.people_outline,Icons.palette_outlined][i],color:_purple)),
      const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(developmentAreas[i],style:const TextStyle(fontWeight:FontWeight.w700)),Text('${habits.where((h)=>h['area']==developmentAreas[i]).length} привычек в направлении',style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant)),
      ])),
      const Icon(Icons.arrow_forward_ios,size:14),
    ]))))),
  ]);

  Widget _analytics()=>_scroll([
    _heading('Статистика','Смотри на динамику, чтобы точнее настраивать свой ритм.',icon:Icons.bar_chart),
    GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,childAspectRatio:1.45,mainAxisSpacing:10,crossAxisSpacing:10,children:[
      _statCard('Задачи выполнены','${tasks.where((t)=>t['done']==true).length}',Icons.checklist),
      _statCard('Отметки привычек','${habits.fold<int>(0,(n,h)=>n+(h['done'] as List).length)}',Icons.check_circle_outline),
      _statCard('Активные цели','${goals.length}',Icons.flag_outlined),
      _statCard('Продуктивность','$percent%',Icons.trending_up),
    ]),
    const SizedBox(height:16),_sectionTitle('Твои привычки'),
    ...habits.map((h)=>Padding(padding:const EdgeInsets.only(bottom:9),child:_card(child:Row(children:[Expanded(child:Text(h['title'])),Text('${(h['done'] as List).length} отметок',style:const TextStyle(color:_purple,fontWeight:FontWeight.bold))])))),
    const SizedBox(height:10),OutlinedButton.icon(onPressed:()=>_export(),icon:const Icon(Icons.download_outlined),label:const Text('Экспортировать данные')),
  ]);

  Widget _statCard(String title,String value,IconData icon)=>_card(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Icon(icon,color:_purple),const Spacer(),Text(value,style:const TextStyle(fontSize:25,fontWeight:FontWeight.w800)),Text(title,style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant)),
  ]));

  Widget _mentor()=>_scroll([
    _heading('ИИ-наставник','Спокойный собеседник для целей, фокуса и рефлексии.',icon:Icons.auto_awesome),
    _card(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Row(children:[CircleAvatar(backgroundColor:Color(0x147657E8),child:Icon(Icons.auto_awesome,color:_purple)),SizedBox(width:10),Text('Наставник LEVELUP',style:TextStyle(fontWeight:FontWeight.w800))]),
      const SizedBox(height:14),
      ...chat.map((m)=>Align(alignment:m['role']=='user'?Alignment.centerRight:Alignment.centerLeft,child:Container(
        constraints:const BoxConstraints(maxWidth:300),margin:const EdgeInsets.only(bottom:9),padding:const EdgeInsets.all(12),
        decoration:BoxDecoration(color:m['role']=='user'?_purple.withValues(alpha:.12):Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(14)),
        child:Text(m['content']??'',style:const TextStyle(fontSize:13)),
      ))),
      if (mentorBusy) const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Row(children:[SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)),SizedBox(width:10),Text('Наставник думает…',style:TextStyle(fontSize:12))]),
      ),
      Wrap(spacing:6,children:['Составь план на сегодня','Как не перегрузить себя?','Что улучшить на неделе?'].map((s)=>ActionChip(label:Text(s,style:const TextStyle(fontSize:11)),onPressed:mentorBusy?null:()=>_sendMentor(s))).toList()),
      const SizedBox(height:12),TextField(
        controller: mentorController,
        enabled: !mentorBusy,
        decoration:InputDecoration(hintText:'Напиши, что тебя волнует…',suffixIcon:IconButton(icon:const Icon(Icons.send,color:_purple),onPressed:mentorBusy?null:()=>_sendMentorFromField())),
        onSubmitted: mentorBusy ? null : _sendMentor,
      ),
      const SizedBox(height:8),Text(
        supabaseEnabled
          ? 'Данные синхронизируются с Supabase. ИИ отвечает через Cloudflare Worker.'
          : 'Локальный режим: данные на устройстве. ИИ отвечает через Cloudflare Worker. Для синхронизации задайте SUPABASE_URL и SUPABASE_ANON_KEY.',
        style:TextStyle(fontSize:10,color:Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ])),
  ]);

  void _sendMentorFromField() {
    final text = mentorController.text;
    mentorController.clear();
    _sendMentor(text);
  }

  String _mentorSystemPrompt() {
    final habitLines = habits.map((h) {
      final done = (h['done'] as List?)?.length ?? 0;
      return '- ${h['title']} (${h['area']}, отметок: $done)';
    }).join('\n');
    final goalLines = goals.map((g) {
      final steps = List<bool>.from(g['checked'] ?? []);
      final p = progressFromSteps(steps);
      return '- ${g['title']} ($p%)';
    }).join('\n');
    final taskLines = tasks.where((t) => t['done'] != true).take(8).map((t) {
      return '- ${t['title']} (${t['date']}, ${t['priority']})';
    }).join('\n');
    return '''
Ты - спокойный ИИ-наставник приложения LEVELUP. Помогаешь с привычками, целями, фокусом и устойчивым ритмом.
Отвечай по-русски, кратко (2-6 предложений), по делу, без морализаторства.
Учитывай контекст пользователя:
Имя: $userName
Фокус: $focus
Привычки:
$habitLines
Цели:
$goalLines
Открытые задачи:
$taskLines
'''.trim();
  }

  Future<void> _sendMentor(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || mentorBusy) return;
    setState(() {
      chat.add({'role': 'user', 'content': trimmed});
      mentorBusy = true;
    });
    await _save();

    try {
      final messages = <Map<String, String>>[
        {'role': 'system', 'content': _mentorSystemPrompt()},
        ...chat.map((m) => {'role': m['role'] ?? 'user', 'content': m['content'] ?? ''}),
      ];
      final limited = messages.length > 13
          ? [messages.first, ...messages.sublist(messages.length - 12)]
          : messages;

      final res = await http.post(
        Uri.parse(_aiChatUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'model': 'openai/gpt-oss-120b',
          'messages': limited,
          'temperature': 0.7,
          'max_tokens': 600,
        }),
      ).timeout(const Duration(seconds: 45));

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final choices = body['choices'] as List?;
        final content = choices != null && choices.isNotEmpty
            ? (choices[0]['message']?['content'] as String?)?.trim()
            : null;
        chat.add({
          'role': 'assistant',
          'content': (content == null || content.isEmpty)
              ? 'Не удалось получить ответ. Попробуй ещё раз.'
              : content,
        });
      } else {
        chat.add({
          'role': 'assistant',
          'content': 'Сервис наставника временно недоступен (код ${res.statusCode}). Попробуй позже.',
        });
      }
    } catch (e) {
      chat.add({
        'role': 'assistant',
        'content': 'Не удалось связаться с наставником. Проверь интернет и попробуй снова.',
      });
      debugPrint('Mentor error: $e');
    }

    if (!mounted) return;
    setState(() => mentorBusy = false);
    await _save();
  }

  Widget _profile()=>_scroll([
    _heading('Профиль','Настрой пространство под свой ритм и приоритеты.',icon:Icons.person_outline),
    _card(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[CircleAvatar(radius:25,backgroundColor:_purple.withValues(alpha:.13),child:Text(userName.isEmpty?'А':userName[0].toUpperCase(),style:const TextStyle(color:_purple,fontSize:20,fontWeight:FontWeight.bold))),const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(userName,style:const TextStyle(fontWeight:FontWeight.w800,fontSize:17)),Text(email.isEmpty?'Личное пространство':email,style:TextStyle(fontSize:11,color:Theme.of(context).colorScheme.onSurfaceVariant))]))]),
      const Divider(height:25),Text('Главный фокус',style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:11)),const SizedBox(height:4),Text(focus,style:const TextStyle(fontWeight:FontWeight.w600)),
      const SizedBox(height:14),OutlinedButton.icon(onPressed:_editProfile,icon:const Icon(Icons.edit_outlined),label:const Text('Изменить профиль')),
    ])),
    const SizedBox(height:12),
    _card(child:Column(children:[
      SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Тёмная тема'),value:widget.dark,onChanged:(_)=>widget.onTheme()),
      const Divider(height:1),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Синхронизация'),
        subtitle: Text(supabaseEnabled ? 'Supabase подключён · id ${workspaceId.substring(0, 8)}…' : 'Только локально (задайте SUPABASE_URL / ANON_KEY)'),
        leading: Icon(supabaseEnabled ? Icons.cloud_done_outlined : Icons.cloud_off_outlined, color: supabaseEnabled ? Colors.green : null),
      ),
      const Divider(height:1),
      ListTile(contentPadding:EdgeInsets.zero,title:const Text('Экспортировать данные'),leading:const Icon(Icons.download_outlined),onTap:_export),
      ListTile(contentPadding:EdgeInsets.zero,title:const Text('Сбросить тестовые данные'),leading:const Icon(Icons.restart_alt),onTap:()=>_confirmDelete('все данные',(){_seed();_refresh();})),
    ])),
  ]);

  Future<void> _editProfile() async {
    final nameC=TextEditingController(text:userName), focusC=TextEditingController(text:focus);
    await showDialog(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Профиль'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[TextField(controller:nameC,decoration:const InputDecoration(labelText:'Имя')),const SizedBox(height:10),TextField(controller:focusC,decoration:const InputDecoration(labelText:'Главный фокус'))]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),FilledButton(onPressed:(){userName=nameC.text.trim().isEmpty?'Алексей':nameC.text.trim();focus=focusC.text;_refresh();Navigator.pop(ctx);},child:const Text('Сохранить'))],
    ));
  }

  Future<void> _habitDialog() async {
    final title=TextEditingController(); String area=developmentAreas[0];
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setD)=>AlertDialog(
      title:const Text('Новая привычка'),content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:title,decoration:const InputDecoration(labelText:'Название')),
        const SizedBox(height:12),DropdownButtonFormField<String>(value:area,decoration:const InputDecoration(labelText:'Направление'),items:developmentAreas.map((a)=>DropdownMenuItem(value:a,child:Text(a,overflow:TextOverflow.ellipsis))).toList(),onChanged:(v)=>setD(()=>area=v??area)),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),FilledButton(onPressed:(){if(title.text.trim().isNotEmpty){habits.add({'id':DateTime.now().microsecondsSinceEpoch.toString(),'title':title.text.trim(),'description':'','area':area,'done':<String>[],'streak':0});_refresh();Navigator.pop(ctx);}},child:const Text('Добавить'))],
    )));
  }

  Future<void> _goalDialog() async {
    final title=TextEditingController(),desc=TextEditingController(),steps=TextEditingController();
    await showDialog(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Новая цель'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:title,decoration:const InputDecoration(labelText:'Название цели')),
        TextField(controller:desc,decoration:const InputDecoration(labelText:'Описание')),
        TextField(controller:steps,decoration:const InputDecoration(labelText:'Шаги через запятую')),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),FilledButton(onPressed:(){if(title.text.trim().isNotEmpty){final parts=steps.text.split(',').map((e)=>e.trim()).where((e)=>e.isNotEmpty).toList();goals.add({'id':DateTime.now().microsecondsSinceEpoch.toString(),'title':title.text.trim(),'description':desc.text,'category':'Личное развитие','deadline':dateAfter(30),'steps':parts,'checked':List<bool>.filled(parts.length,false)});_refresh();Navigator.pop(ctx);}},child:const Text('Создать'))],
    ));
  }

  Future<void> _taskDialog() async {
    final title=TextEditingController(); DateTime date=DateTime.now(); String priority='Средний';
    await showDialog(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setD)=>AlertDialog(
      title:const Text('Новая задача'),content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:title,decoration:const InputDecoration(labelText:'Что нужно сделать?')),
        const SizedBox(height:10),DropdownButtonFormField<String>(value:priority,decoration:const InputDecoration(labelText:'Приоритет'),items:['Высокий','Средний','Низкий'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),onChanged:(v)=>setD(()=>priority=v??priority)),
        TextButton.icon(onPressed:()async{final picked=await showDatePicker(context:ctx,firstDate:DateTime.now().subtract(const Duration(days:365)),lastDate:DateTime.now().add(const Duration(days:3650)),initialDate:date);if(picked!=null)setD(()=>date=picked);},icon:const Icon(Icons.calendar_today),label:Text('${date.day}.${date.month}.${date.year}')),
      ]),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),FilledButton(onPressed:(){if(title.text.trim().isNotEmpty){tasks.add({'id':DateTime.now().microsecondsSinceEpoch.toString(),'title':title.text.trim(),'date':date.toIso8601String().substring(0,10),'time':'09:00','priority':priority,'done':false});_refresh();Navigator.pop(ctx);}},child:const Text('Добавить'))],
    )));
  }

  Future<void> _confirmDelete(String what,VoidCallback action) async {
    await showDialog(context:context,builder:(ctx)=>AlertDialog(title:Text('Удалить $what?'),content:const Text('Это действие нельзя отменить.'),actions:[
      TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
      FilledButton(onPressed:(){action();_refresh();Navigator.pop(ctx);},child:const Text('Удалить')),
    ]));
  }
  Future<void> _export() async {
    final data=jsonEncode({'name':userName,'email':email,'focus':focus,'habits':habits,'goals':goals,'tasks':tasks,'chat':chat});
    await showDialog(context:context,builder:(ctx)=>AlertDialog(title:const Text('Экспорт данных'),content:SelectableText(data),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Закрыть'))]));
  }
}
