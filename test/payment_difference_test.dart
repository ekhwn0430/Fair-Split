import 'package:fair_split/services/meeting_settlement_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('paymentDifference', () {
    test('송금 전이면 차액이 없다', () {
      expect(
        paymentDifference(isPaid: false, currentAmount: 13000, paidAmount: 12000),
        0,
      );
    });

    test('보낸 금액이 없는 예전 데이터는 차액이 없다', () {
      expect(paymentDifference(isPaid: true, currentAmount: 13000), 0);
    });

    test('정산 금액이 늘면 더 보낼 금액이 양수로 나온다', () {
      expect(
        paymentDifference(isPaid: true, currentAmount: 13000, paidAmount: 12000),
        1000,
      );
    });

    test('정산 금액이 줄면 돌려받을 금액이 음수로 나온다', () {
      expect(
        paymentDifference(isPaid: true, currentAmount: 11000, paidAmount: 12000),
        -1000,
      );
    });

    test('금액이 같으면 차액이 없다', () {
      expect(
        paymentDifference(isPaid: true, currentAmount: 12000, paidAmount: 12000),
        0,
      );
    });
  });
}
