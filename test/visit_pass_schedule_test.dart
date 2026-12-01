import 'package:flutter_test/flutter_test.dart';
import 'package:passport_mdac_app/visit_pass_schedule_dialog.dart';

void main() {
  test('formatScheduleDateTime and formatScheduleShort format cleanly', () {
    final dt = DateTime(2026, 12, 2, 7, 5);
    expect(formatScheduleDateTime(dt), '2026-12-02 07:05');
    expect(formatScheduleShort(dt), '12-02 07:05');
  });

  test('defaultTomorrowMorning targets tomorrow at requested hour', () {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
    final target = defaultTomorrowMorning(hour: 7, minute: 30);
    expect(target.year, tomorrow.year);
    expect(target.month, tomorrow.month);
    expect(target.day, tomorrow.day);
    expect(target.hour, 7);
    expect(target.minute, 30);
  });

  test('formatScheduleCountdown handles near and future intervals', () {
    final soon = DateTime.now().add(const Duration(seconds: 10));
    expect(formatScheduleCountdown(soon), '即将触发执行');
    final inTwoHours = DateTime.now().add(const Duration(hours: 2, minutes: 5));
    expect(formatScheduleCountdown(inTwoHours), contains('小时'));
  });
}
