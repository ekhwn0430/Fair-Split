// 송금 완료 상태 저장소([PaymentStatusStore]·[InMemoryPaymentStatusStore])와
// 정산 id 계산([settlementIdFor])을 검증하는 순수 단위 테스트. 위젯이나
// Gemini 호출 없이, 메모리 저장소 자체의 동작만 확인한다.
import 'package:fair_split/models/settlement_models.dart';
import 'package:fair_split/services/payment_status_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('settlementIdFor', () {
    test('품목·참여자 구성이 같으면(순서가 달라도) 항상 같은 id를 돌려준다', () {
      final items = [
        SettlementItem(id: 'i1', name: '음식', price: 1000, quantity: 1, category: ItemCategory.food),
        SettlementItem(id: 'i2', name: '술', price: 2000, quantity: 1, category: ItemCategory.regularAlcohol),
      ];
      final participants = [
        const Participant(id: 'p1', name: 'A'),
        const Participant(id: 'p2', name: 'B'),
      ];

      final idInOriginalOrder = settlementIdFor(items, participants);
      final idWithReversedOrder = settlementIdFor(
        items.reversed.toList(),
        participants.reversed.toList(),
      );

      expect(idInOriginalOrder, idWithReversedOrder);
    });

    test('품목이나 참여자 구성이 다르면 다른 id를 돌려준다', () {
      final participants = [const Participant(id: 'p1', name: 'A')];
      final items1 = [
        SettlementItem(id: 'i1', name: '음식', price: 1000, quantity: 1, category: ItemCategory.food),
      ];
      final items2 = [
        SettlementItem(id: 'i2', name: '음식2', price: 2000, quantity: 1, category: ItemCategory.food),
      ];

      expect(
        settlementIdFor(items1, participants),
        isNot(settlementIdFor(items2, participants)),
      );
    });
  });

  group('InMemoryPaymentStatusStore', () {
    test('처음에는 모든 참여자가 미완료 상태다', () {
      final store = InMemoryPaymentStatusStore();

      expect(store.isCompleted('settlement-1', 'p1'), isFalse);
    });

    test('완료로 표시하면 isCompleted가 true가 되고, 취소하면 다시 false가 된다', () {
      final store = InMemoryPaymentStatusStore();

      store.setCompleted('settlement-1', 'p1', true);
      expect(store.isCompleted('settlement-1', 'p1'), isTrue);

      store.setCompleted('settlement-1', 'p1', false);
      expect(store.isCompleted('settlement-1', 'p1'), isFalse);
    });

    test('참여자 고유 id 기준으로만 상태를 관리한다(다른 참여자에게 영향을 주지 않는다)', () {
      final store = InMemoryPaymentStatusStore();

      store.setCompleted('settlement-1', 'p1', true);

      expect(store.isCompleted('settlement-1', 'p1'), isTrue);
      expect(store.isCompleted('settlement-1', 'p2'), isFalse);
    });

    test('서로 다른 정산(settlementId)의 송금 상태는 섞이지 않는다', () {
      final store = InMemoryPaymentStatusStore();

      store.setCompleted('settlement-A', 'p1', true);

      expect(store.isCompleted('settlement-A', 'p1'), isTrue);
      expect(store.isCompleted('settlement-B', 'p1'), isFalse);
    });

    test('같은 저장소 인스턴스를 다시 참조해도(화면 재진입을 흉내) 상태가 유지된다', () {
      final store = InMemoryPaymentStatusStore();
      store.setCompleted('settlement-1', 'p1', true);

      // 화면을 벗어났다가 다시 들어오는 상황을 흉내 내어, 같은 store를
      // 참조하는 새 조회를 수행한다.
      final sameStoreReference = store;
      expect(sameStoreReference.isCompleted('settlement-1', 'p1'), isTrue);
    });
  });
}
