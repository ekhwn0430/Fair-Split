// 표시 관련 작은 수정들: 직접 입력 오류 표시 시점, 게스트 이름 중복.
import 'package:fair_split/screens/receipt_manual_entry_screen.dart';
import 'package:fair_split/services/meeting_settlement_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('직접 입력: 처음엔 오류가 없고, 칸을 건드린 뒤에만 보인다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(home: ReceiptManualEntryScreen()),
    );
    await tester.pump();

    expect(find.text('메뉴명을 입력하세요'), findsNothing);
    expect(find.text('단가를 입력하세요'), findsNothing);

    // 메뉴명 칸에 들어갔다가 단가 칸으로 넘어가면 메뉴명 오류만 보인다.
    final fields = find.byType(TextField);
    await tester.tap(fields.at(0));
    await tester.pump();
    await tester.tap(fields.at(1));
    await tester.pump();
    expect(find.text('메뉴명을 입력하세요'), findsOneWidget);
    expect(find.text('단가를 입력하세요'), findsNothing);

    // 메뉴명을 입력하면 메뉴명 오류는 사라지고, 들어갔다 나온 단가 칸에는
    // 오류가 보인다.
    await tester.enterText(fields.at(0), '콜라');
    await tester.pump();
    expect(find.text('메뉴명을 입력하세요'), findsNothing);
    expect(find.text('단가를 입력하세요'), findsOneWidget);

    // 단가를 입력하면 사라진다.
    await tester.enterText(fields.at(1), '2000');
    await tester.pump();
    expect(find.text('단가를 입력하세요'), findsNothing);
  });

  test('게스트 배지가 있는 화면에서는 이름 끝의 (게스트)를 뗀다', () {
    expect(memberDisplayName({'name': '박민수 (게스트)', 'isGuest': true}), '박민수');
    expect(memberDisplayName({'name': '김기환', 'isGuest': false}), '김기환');
    expect(memberDisplayName({'name': '이름 (게스트)'}), '이름 (게스트)');
  });
}
