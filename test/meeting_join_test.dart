import 'package:fair_split/services/meeting_settlement_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('대기 중·진행 중 모임에는 참여할 수 있다', () {
    expect(isMeetingClosedToJoin('waiting'), isFalse);
    expect(isMeetingClosedToJoin('started'), isFalse);
    expect(isMeetingClosedToJoin(null), isFalse);
  });

  test('정산 중·정산 완료 모임에는 새로 참여할 수 없다', () {
    expect(isMeetingClosedToJoin('settling'), isTrue);
    expect(isMeetingClosedToJoin('settled'), isTrue);
  });
}
