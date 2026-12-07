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
}
