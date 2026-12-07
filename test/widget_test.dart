import 'package:flutter_test/flutter_test.dart';
import 'package:levelup/main.dart';

void main() {
  test('default development areas contain six directions', () {
    expect(developmentAreas, hasLength(6));
  });

  test('goal progress is calculated from completed steps', () {
    expect(progressFromSteps([true, false, true]), 67);
    expect(progressFromSteps([]), 0);
  });

  test('streak counts consecutive days and ignores a missing today', () {
    final now = DateTime(2026, 12, 7);
    expect(streakFromDates(['2026-12-07', '2026-12-06', '2026-12-05'], now: now), 3);
    expect(streakFromDates(['2026-12-06', '2026-12-05'], now: now), 2);
    expect(streakFromDates(['2026-12-01'], now: now), 0);
    expect(streakFromDates([], now: now), 0);
  });

  test('new user starts from zero xp and level 1', () {
    final xp = xpFor(marks: 0, tasksDone: 0, steps: 0);
    expect(xp, 0);
    expect(levelFromXp(xp), 1);
    expect(levelFromXp(250), 3);
  });
}
