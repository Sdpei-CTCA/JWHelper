import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/app/coordinators/home_navigation_coordinator.dart';
import 'package:JWHelper/app/domain/upcoming_exam_selector.dart';
import 'package:JWHelper/features/exam/domain/exam.dart';
import 'package:JWHelper/infrastructure/notifications/notification_service.dart';

Exam _makeExam({
  required String name,
  required String time,
  String location = '济-教学1号楼1101',
}) {
  return Exam(
    courseName: name,
    courseNo: 'EX01',
    time: time,
    location: location,
    classNo: '01',
    type: '期末考试',
    applyStatus: '',
  );
}

void main() {
  group('上课提醒通知', () {
    test('正文保留课程信息并带上点击跳转提示', () {
      final body = NotificationService.buildClassReminderBody(
        courseName: '视唱与节奏训练',
        classroom: '济-教学2号楼2506',
      );

      expect(body, contains('视唱与节奏训练'));
      expect(body, contains('济-教学2号楼2506'));
      expect(body, contains('还有10分钟'));
      expect(body, contains('点击可进入考勤签到'));

      final noRoomBody = NotificationService.buildClassReminderBody(
        courseName: '体育保健学',
        classroom: '   ',
      );
      expect(noRoomBody, isNot(contains('在  上课')));
      expect(noRoomBody, contains('体育保健学'));
      expect(noRoomBody, contains('还有10分钟'));
    });

    test('新通知摘要正文正确处理单条、多条与空白标题', () {
      expect(
        NotificationService.buildNoticeSummaryBody(
          count: 1,
          latestTitle: '  关于期末考试安排的通知  ',
        ),
        '关于期末考试安排的通知，点击查看',
      );
      expect(
        NotificationService.buildNoticeSummaryBody(
          count: 3,
          latestTitle: '关于期末考试安排的通知',
        ),
        '关于期末考试安排的通知 等 3 条，点击查看',
      );
      expect(
        NotificationService.buildNoticeSummaryBody(
          count: 2,
          latestTitle: '   ',
        ),
        '学校发布了 2 条新通知，点击查看',
      );
    });

    test('payload 常量可被导航层识别为考勤页', () {
      expect(NotificationService.attendancePayload, 'attendance');
    });

    test('computeReminderId 落在安全区间且自动避让碰撞', () {
      final used = <int>{};
      final t = DateTime(2026, 12, 24, 7, 50);
      final id1 = NotificationService.computeReminderId(t, used);
      final id2 = NotificationService.computeReminderId(t, used);

      expect(id1, inInclusiveRange(10000, 88999));
      expect(id2, inInclusiveRange(10000, 88999));
      expect(id2, isNot(equals(id1)));
    });
  });

  group('考试提醒通知', () {
    test('payload 常量可被导航层识别为考试页', () {
      expect(NotificationService.examPayload, 'exam');
      expect(
        HomeNavigationCoordinator.tabIndexFromToken(
          NotificationService.examPayload,
        ),
        HomeNavigationCoordinator.examTab,
      );
    });

    test('computeExamReminderId 落在独立安全区间 [89000, 90999] 且自动避让', () {
      final used = <int>{};
      final t = DateTime(2026, 6, 20, 8, 0);
      final id1 = NotificationService.computeExamReminderId(t, used);
      final id2 = NotificationService.computeExamReminderId(t, used);

      expect(id1, inInclusiveRange(89000, 90999));
      expect(id2, inInclusiveRange(89000, 90999));
      expect(id2, isNot(equals(id1)));
    });

    test('正文包含考前一天与开考前30分钟的关键信息', () {
      final exam = _makeExam(
        name: '运动生理学',
        time: '2026-06-20 08:30-10:30',
        location: '济-教学2号楼2301',
      );

      final preDay = NotificationService.buildExamReminderBody(
        exam: exam,
        isPreDay: true,
      );
      expect(preDay, contains('运动生理学'));
      expect(preDay, contains('济-教学2号楼2301'));
      expect(preDay, contains('明天开考'));

      final preExam = NotificationService.buildExamReminderBody(
        exam: exam,
        isPreDay: false,
      );
      expect(preExam, contains('运动生理学'));
      expect(preExam, contains('还有30分钟开考'));
      expect(preExam, contains('济-教学2号楼2301'));
    });

    test('parseExamStartTime 支持单数字月日与时间段格式', () {
      expect(
        UpcomingExamSelector.parseExamStartTime('2026/6/5 8:30-10:30'),
        DateTime(2026, 6, 5, 8, 30),
      );
      expect(
        UpcomingExamSelector.parseExamStartTime('2026-06-20 14:00~16:00'),
        DateTime(2026, 6, 20, 14, 0),
      );
      expect(UpcomingExamSelector.parseExamStartTime('待定'), isNull);
    });

    test('buildExamReminderPlans 生成考前一天与考前30分钟排程并过滤过期与重复项', () {
      final now = DateTime(2026, 6, 18, 12, 0);
      final exams = [
        _makeExam(name: '已考完', time: '2026-06-17 09:00-11:00'),
        _makeExam(name: '时间待定', time: '待定'),
        _makeExam(name: '大学英语', time: '2026-06-20 09:00-11:00'),
        _makeExam(name: '大学英语', time: '2026-06-20 09:00-11:00'),
        _makeExam(name: '运动解剖学', time: '2026-06-19 14:30-16:30'),
      ];

      final plans = NotificationService.buildExamReminderPlans(
        exams,
        now: now,
      );

      expect(plans.length, 4);
      // 升序排列：6-18 20:00 -> 6-19 14:00 -> 6-19 20:00 -> 6-20 08:30
      expect(plans[0].scheduledAt, DateTime(2026, 6, 18, 20, 0));
      expect(plans[0].isPreDay, isTrue);
      expect(plans[1].scheduledAt, DateTime(2026, 6, 19, 14, 0));
      expect(plans[1].isPreDay, isFalse);
      expect(plans[2].scheduledAt, DateTime(2026, 6, 19, 20, 0));
      expect(plans[2].isPreDay, isTrue);
      expect(plans[3].scheduledAt, DateTime(2026, 6, 20, 8, 30));
      expect(plans[3].isPreDay, isFalse);

      for (final plan in plans) {
        expect(plan.id, inInclusiveRange(89000, 90999));
      }
    });
  });
}
