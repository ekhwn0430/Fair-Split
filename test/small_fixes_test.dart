// 표시 관련 작은 수정들: 직접 입력 오류 표시 시점, 게스트 이름 중복.
import 'package:fair_split/models/settlement_models.dart';
import 'package:fair_split/screens/receipt_manual_entry_screen.dart';
import 'package:fair_split/screens/receipt_upload_screen.dart';
import 'package:fair_split/services/settlement_draft_store.dart';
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

  test('직접 입력: 메뉴명으로 음료·일반주류·고가주류를 맞춘다', () {
    expect(categoryFromMenuName('콜라'), ItemCategory.beverage);
    expect(categoryFromMenuName('참이슬'), ItemCategory.regularAlcohol);
    expect(categoryFromMenuName('처음처럼'), ItemCategory.regularAlcohol);
    expect(categoryFromMenuName('소주'), ItemCategory.regularAlcohol);
    expect(categoryFromMenuName('하이볼'), ItemCategory.premiumAlcohol);
    expect(categoryFromMenuName('생맥주 500cc'), ItemCategory.premiumAlcohol);
    expect(categoryFromMenuName('삼겹살'), ItemCategory.food);
  });

  testWidgets('직접 입력: 이어서 연 빈 줄에는 오류를 바로 보여주지 않는다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1080, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      const MaterialApp(
        home: ReceiptManualEntryScreen(
          draft: ReceiptDraft(
            source: 'manual',
            rows: [
              ReceiptDraftRow(
                name: '',
                unitPrice: '',
                quantity: '1',
                category: ItemCategory.food,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('메뉴명을 입력하세요'), findsNothing);
    expect(find.text('단가를 입력하세요'), findsNothing);
  });

  test('STEP2에서 돌아갈 때 영수증 작성 값이 비어 있으면 확정했던 항목으로 채운다', () {
    final empty = ReceiptDraft(
      source: 'manual',
      rows: const [
        ReceiptDraftRow(
          name: '',
          unitPrice: '',
          quantity: '1',
          category: ItemCategory.food,
        ),
      ],
    );
    expect(hasReceiptRows(empty), isFalse);
    expect(hasReceiptRows(null), isFalse);

    final draft = receiptDraftFromWorkingSet(
      ReceiptWorkingSet(
        items: [
          SettlementItem(
            id: '1',
            name: '콜라',
            price: 6000,
            quantity: 3,
            category: ItemCategory.beverage,
          ),
        ],
        totalAmount: 6000,
      ),
      manual: true,
    );
    expect(hasReceiptRows(draft), isTrue);
    expect(draft.isManual, isTrue);
    final row = draft.rows.single;
    expect([row.name, row.unitPrice, row.quantity], ['콜라', '2000', '3']);
    expect(row.category, ItemCategory.beverage);
    expect(draft.totalText, '6000');
  });
}
