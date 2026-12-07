/// Устанавливается в main() после инициализации Supabase.
bool supabaseReady = false;

const developmentAreas = <String>[
  'Физическое здоровье',
  'Интеллект и обучение',
  'Дисциплина и продуктивность',
  'Финансовая грамотность',
  'Социальные навыки',
  'Творчество',
];

int progressFromSteps(List<bool> steps) => steps.isEmpty
    ? 0
    : (steps.where((v) => v).length / steps.length * 100).round();

String dayKey(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

/// Серия подряд идущих дней. Если сегодня ещё нет отметки,
/// серия не обрывается — считаем от вчерашнего дня.
int streakFromDates(Iterable<String> dates, {DateTime? now}) {
  final set = dates.toSet();
  final base = now ?? DateTime.now();
  var d = DateTime(base.year, base.month, base.day);
  if (!set.contains(dayKey(d))) d = DateTime(d.year, d.month, d.day - 1);
  var count = 0;
  while (set.contains(dayKey(d))) {
    count++;
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return count;
}

int xpFor({required int marks, required int tasksDone, required int steps}) =>
    marks * 10 + tasksDone * 15 + steps * 20;

int levelFromXp(int xp) => xp ~/ 100 + 1;
