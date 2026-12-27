import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/infrastructure/notifications/notification_service.dart';

void main() {
  test('buildBorrowReminderPlans creates 3d/1d/0d 09:00 plans in [93000, 94999] capped at 8', () {
    final now = DateTime(2026, 12, 20, 8, 0);
    final borrows = [
      const BorrowRecord(
        title: '运动生理学',
        dueDate: '2026-12-25',
        isReturned: false,
      ),
      const BorrowRecord(
        title: '已归还的书',
        dueDate: '2026-12-24',
        isReturned: true,
      ),
      const BorrowRecord(
        title: '哲学健身馆',
        dueDate: '2026-12-21',
        isReturned: false,
      ),
    ];

    final plans = NotificationService.buildBorrowReminderPlans(
      borrows,
      now: now,
    );

    // 哲学健身馆(12-21): 提前3天(12-18 过去跳过)、提前1天(12-20 09:00 有效)、当天(12-21 09:00 有效) -> 2 条
    // 运动生理学(12-25): 12-22 09:00、12-24 09:00、12-25 09:00 -> 3 条
    // 已归还的书: 跳过
    expect(plans.length, 5);
    expect(plans.first.scheduledAt, DateTime(2026, 12, 20, 9, 0));
    expect(plans.first.title, '明日还书提醒');
    expect(plans.first.body, contains('哲学健身馆'));

    for (final plan in plans) {
      expect(plan.id, greaterThanOrEqualTo(93000));
      expect(plan.id, lessThan(95000));
    }
    // 校验严格按时间升序
    for (var i = 1; i < plans.length; i++) {
      expect(
        plans[i].scheduledAt.isAfter(plans[i - 1].scheduledAt) ||
            plans[i].scheduledAt.isAtSameMomentAs(plans[i - 1].scheduledAt),
        isTrue,
      );
    }
  });

  test('buildBorrowReminderPlans respects maxCount=8 cap for iOS 64-notification budget', () {
    final now = DateTime(2026, 12, 1, 8, 0);
    final borrows = [
      for (var i = 1; i <= 5; i++)
        BorrowRecord(
          title: '馆藏图书$i',
          dueDate: '2026-12-${10 + i}',
          isReturned: false,
        ),
    ];

    final plans = NotificationService.buildBorrowReminderPlans(
      borrows,
      now: now,
      maxCount: 8,
    );
    expect(plans.length, 8);
  });
}
