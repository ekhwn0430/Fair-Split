import 'package:fair_split/models/settlement_models.dart';
import 'package:fair_split/screens/participant_input_screen.dart';
import 'package:fair_split/services/fair_settlement_calculator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 23:00 ~ 다음 날 01:00 술자리.
  final start = DateTime(2026, 12, 4, 23, 0);
  final end = DateTime(2026, 12, 5, 1, 0);

  group('sessionPositionOf', () {
    test('자정을 넘긴 술자리 안의 시각은 inside', () {
      expect(
        sessionPositionOf(const TimeOfDay(hour: 23, minute: 30), start, end),
        SessionPosition.inside,
      );
      expect(
        sessionPositionOf(const TimeOfDay(hour: 0, minute: 30), start, end),
        SessionPosition.inside,
      );
    });

    test('시작·종료 정각은 inside', () {
      expect(
        sessionPositionOf(const TimeOfDay(hour: 23, minute: 0), start, end),
        SessionPosition.inside,
      );
      expect(
        sessionPositionOf(const TimeOfDay(hour: 1, minute: 0), start, end),
        SessionPosition.inside,
      );
    });

    test('종료 뒤 새벽 시각은 afterEnd (2차 테스트의 04:22 퇴장)', () {
      expect(
        sessionPositionOf(const TimeOfDay(hour: 4, minute: 22), start, end),
        SessionPosition.afterEnd,
      );
    });

    test('시작 직전 시각은 beforeStart (모임 생성 때 기록된 총무 도착)', () {
      expect(
        sessionPositionOf(const TimeOfDay(hour: 22, minute: 58), start, end),
        SessionPosition.beforeStart,
      );
    });
  });

  group('resolveTimeOfDayAfter', () {
    test('시작보다 이른 시각은 다음 날로 본다', () {
      expect(
        resolveTimeOfDayAfter(const TimeOfDay(hour: 1, minute: 30), start),
        DateTime(2026, 12, 5, 1, 30),
      );
    });

    test('시작보다 늦은 시각은 같은 날로 본다', () {
      expect(
        resolveTimeOfDayAfter(const TimeOfDay(hour: 23, minute: 40), start),
        DateTime(2026, 12, 4, 23, 40),
      );
    });
  });

  test('minutesFromSessionStart는 자정을 넘겨도 이어서 센다', () {
    expect(
      minutesFromSessionStart(const TimeOfDay(hour: 0, minute: 30), start),
      90,
    );
  });

  group('carryOverAssignments', () {
    const assignment = PersonalOrderAssignment(participantId: 'a', quantity: 1);

    test('같은 이름·금액·수량·분류 항목에 배정을 이어 붙인다', () {
      final previous = [
        SettlementItem(
          id: 'old',
          name: '하이볼',
          price: 7000,
          quantity: 1,
          category: ItemCategory.personalOrder,
          assignments: [assignment],
        ),
      ];
      final current = [
        SettlementItem(
          id: 'new',
          name: '하이볼',
          price: 7000,
          quantity: 1,
          category: ItemCategory.personalOrder,
        ),
      ];
      final merged = carryOverAssignments(current, previous);
      expect(merged.single.id, 'new');
      expect(merged.single.assignments, [assignment]);
    });

    test('금액이 바뀐 항목은 배정을 이어 붙이지 않는다', () {
      final previous = [
        SettlementItem(
          id: 'old',
          name: '하이볼',
          price: 7000,
          quantity: 1,
          category: ItemCategory.personalOrder,
          assignments: [assignment],
        ),
      ];
      final current = [
        SettlementItem(
          id: 'new',
          name: '하이볼',
          price: 8000,
          quantity: 1,
          category: ItemCategory.personalOrder,
        ),
      ];
      expect(carryOverAssignments(current, previous).single.assignments, isEmpty);
    });
  });
}
