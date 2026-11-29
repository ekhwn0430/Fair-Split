import '../models/settlement_models.dart';

/// 참여자별 송금 완료 여부를 저장하는 저장소 인터페이스.
///
/// 실제 은행 송금이나 입금 확인은 하지 않는다. 참여자가 "송금했다"고 직접
/// 체크한 값을 그대로 저장할 뿐이다. 지금은 앱을 실행하는 동안만 기억하는
/// 메모리 저장소([InMemoryPaymentStatusStore])를 쓰지만, 이 인터페이스를
/// 그대로 구현하는 다른 클래스(Firebase 등)로 교체하면 UI 쪽 코드
/// 없이 저장 방식만 바꿀 수 있다.
abstract class PaymentStatusStore {
  /// [settlementId](정산 1건)·[participantId](참여자 1명) 기준으로 송금
  /// 완료 여부를 읽는다.
  bool isCompleted(String settlementId, String participantId);

  /// 송금 완료/취소 상태를 저장한다.
  void setCompleted(String settlementId, String participantId, bool completed);
}

/// 앱이 실행 중인 동안만 메모리에 보관하는 데모용 구현.
///
/// 정산 결과 화면을 벗어났다가 같은 정산(같은 품목·참여자 구성)으로 다시
/// 들어오면 [shared] 싱글턴이 그대로 남아 있어 체크 상태가 유지된다.
/// 품목이나 참여자 구성이 다른 정산은 [settlementIdFor]가 다른 id를
/// 만들어내므로 상태가 서로 섞이지 않는다.
class InMemoryPaymentStatusStore implements PaymentStatusStore {
  /// 화면 전체가 공유하는 기본 저장소. 테스트에서는 서로 영향을 주지 않는
  /// 별도 인스턴스가 필요하면 `InMemoryPaymentStatusStore()`로 새로 만들어
  /// 써도 된다.
  static final InMemoryPaymentStatusStore shared = InMemoryPaymentStatusStore();

  final Map<String, Set<String>> _completedParticipantIdsBySettlement = {};

  @override
  bool isCompleted(String settlementId, String participantId) =>
      _completedParticipantIdsBySettlement[settlementId]?.contains(participantId) ??
      false;

  @override
  void setCompleted(String settlementId, String participantId, bool completed) {
    final completedIds = _completedParticipantIdsBySettlement.putIfAbsent(
      settlementId,
      () => <String>{},
    );
    if (completed) {
      completedIds.add(participantId);
    } else {
      completedIds.remove(participantId);
    }
  }
}

/// 같은 품목·참여자 구성이면(목록 순서가 달라도) 항상 같은 id를, 구성이
/// 다르면 다른 id를 돌려준다. 정산 결과 화면이 다시 만들어졌을 때(화면
/// 이동 후 재진입) 같은 정산으로 돌아온 것인지 판단하는 기준으로 쓴다.
String settlementIdFor(
  List<SettlementItem> items,
  List<Participant> participants,
) {
  final itemIds = items.map((item) => item.id).toList()..sort();
  final participantIds = participants.map((p) => p.id).toList()..sort();
  return 'items:${itemIds.join(',')}|participants:${participantIds.join(',')}';
}
