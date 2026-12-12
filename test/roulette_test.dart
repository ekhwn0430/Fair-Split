// 정산 결과 전에 뜨는 룰렛 팝업과, 계산기가 넘겨주는 룰렛 후보를 확인한다.
import 'package:fair_split/models/settlement_models.dart';
import 'package:fair_split/screens/participant_input_screen.dart';
import 'package:fair_split/screens/settlement_result_screen.dart';
import 'package:fair_split/services/fair_settlement_calculator.dart';
import 'package:fair_split/widgets/roulette_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

SettlementItem _food(String id, int price) => SettlementItem(
      id: id,
      name: id,
      price: price,
      quantity: 1,
      category: ItemCategory.food,
    );

void main() {
  test('룰렛 후보는 낼 돈이 있는 사람만이고, 당첨자는 후보 중 한 명이다', () {
    for (var seed = 0; seed < 30; seed++) {
      final result = FairSettlementCalculator(rouletteSeed: seed).calculate(
        items: [_food('치킨', 10000)],
        participants: const [
          Participant(id: 'a', name: 'A'),
          Participant(id: 'b', name: 'B'),
          Participant(id: 'c', name: 'C'),
          Participant(id: 'd', name: 'D', ateFood: false),
        ],
      );
      expect(result.remainder, 100);
      expect(result.rouletteCandidateIds, ['a', 'b', 'c']);
      expect(result.rouletteCandidateIds, contains(result.remainderPayerId));
    }
  });

  test('남는 금액이 없으면 룰렛 후보도 없다', () {
    final result = FairSettlementCalculator().calculate(
      items: [_food('치킨', 9000)],
      participants: const [
        Participant(id: 'a', name: 'A'),
        Participant(id: 'b', name: 'B'),
        Participant(id: 'c', name: 'C'),
      ],
    );
    expect(result.remainder, 0);
    expect(result.rouletteCandidateIds, isEmpty);
    expect(result.remainderPayerId, isNull);
  });

  testWidgets('돌리기를 누르면 정해진 당첨자가 나오고, 확인하면 true를 돌려준다',
      (tester) async {
    bool? confirmed;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                confirmed = await showRouletteDialog(
                  context,
                  names: const ['기환', '지인', '상혁'],
                  winnerIndex: 1,
                  amount: 200,
                );
              },
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();

    expect(find.text('돌리기'), findsOneWidget);
    expect(find.textContaining('당첨'), findsNothing);

    await tester.tap(find.text('돌리기'));
    await tester.pump(const Duration(milliseconds: 500));
    // 도는 중에는 버튼이 막힌다.
    expect(find.text('돌아가는 중...'), findsOneWidget);
    await tester.pumpAndSettle();

    expect(find.textContaining('지인님 당첨!'), findsOneWidget);
    expect(find.textContaining('200원을 더 내요'), findsOneWidget);

    await tester.tap(find.text('정산 결과 보기'));
    await tester.pumpAndSettle();
    expect(confirmed, isTrue);
    expect(find.byType(RouletteDialog), findsNothing);
  });

  testWidgets('남는 금액이 있으면 정산 결과 전에 룰렛이 뜨고, 돌린 뒤 결과로 간다',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // 10,000원을 3명이 나누면 3,300원씩 내고 100원이 남는다.
    final workingSet = ReceiptWorkingSet(
      items: [_food('치킨', 10000)],
      totalAmount: 10000,
    );
    await tester.pumpWidget(
      MaterialApp(home: ParticipantInputScreen(workingSet: workingSet)),
    );
    await tester.pump();

    await tester.enterText(find.byType(TextField).first, '기환');
    await tester.pump();
    for (final name in ['지인', '상혁']) {
      await tester.tap(find.text('참여자 추가'));
      await tester.pump();
      await tester.enterText(find.byType(TextField).last, name);
      await tester.pump();
    }

    await tester.tap(find.text('정산 결과 확인하기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(RouletteDialog), findsOneWidget);
    expect(find.byType(SettlementResultScreen), findsNothing);

    await tester.tap(find.text('돌리기'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(find.textContaining('님 당첨!'), findsOneWidget);

    await tester.tap(find.text('정산 결과 보기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(SettlementResultScreen), findsOneWidget);
    expect(find.textContaining('룰렛 당첨자'), findsOneWidget);
  });
}
