import 'package:flutter_test/flutter_test.dart';
import 'package:meetnote/utils/format.dart';

void main() {
  test('formatDuration pads hours minutes seconds', () {
    expect(formatDuration(const Duration(seconds: 0)), '00:00:00');
    expect(formatDuration(const Duration(minutes: 12, seconds: 36)), '00:12:36');
    expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)), '01:02:03');
  });
}
