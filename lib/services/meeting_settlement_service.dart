import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/settlement_models.dart';
import 'payment_status_store.dart';

/// 모임방에서 정산 화면들(영수증 업로드 → … → 정산 결과)을 열 때 첫 화면에
/// 붙이는 이름. 정산 완료 후 이 화면까지 한 번에 닫고 모임방으로 돌아간다.
const settlementFlowRouteName = '/meeting-settlement';

/// 정산이 시작됐거나(settling) 끝난(settled) 모임인지. 이런 모임에는 코드로
/// 새로 참여할 수 없다. 참여하면 정산에 빠진 사람이 명단에 생긴다.
bool isMeetingClosedToJoin(Object? status) =>
    status == 'settling' || status == 'settled';

/// 게스트로 참여할 때와 게스트가 로그아웃할 때 보여주는 안내.
const guestLogoutWarning = '로그아웃 시 모든 정보가 삭제됩니다.';

/// 게스트 배지를 따로 보여주는 화면에서 쓰는 이름. 저장된 이름 끝의
/// ' (게스트)'를 떼어 배지와 겹치지 않게 한다.
String memberDisplayName(Map<String, dynamic> member) {
  final name = (member['name'] ?? '').toString();
  const suffix = ' (게스트)';
  if (member['isGuest'] == true && name.endsWith(suffix)) {
    return name.substring(0, name.length - suffix.length);
  }
  return name;
}

const meetingClosedToJoinMessage =
    '이미 정산이 시작된 모임이라 새로 참여할 수 없어요. 총무에게 말해 주세요.';

/// 회원가입 때 users/{uid}.accountNumber에 "은행|예금주|계좌번호" 형식으로
/// 저장한 계좌를 [BankAccount]로 바꾼다. 형식이 맞지 않으면 null.
BankAccount? parseStoredAccount(Object? stored) {
  if (stored is! String) return null;
  final parts = stored.split('|');
  if (parts.length != 3) return null;
  final account = BankAccount(
    bankName: parts[0].trim(),
    accountHolder: parts[1].trim(),
    accountNumber: parts[2].trim(),
  );
  return account.isComplete ? account : null;
}

/// 모임 정산 결과를 meetings/{meetingId}.settlement에 저장한다.
///
/// 참여자 폰의 송금 화면은 이 값을 읽어 "누구에게 얼마를 보낼지"를 보여준다.
/// 다시 정산해서 금액이 바뀌어도 송금 완료 표시는 지우지 않는다. 송금할 때
/// 보낸 금액(paidAmount)을 따로 저장해 두므로, 송금 화면이 차액을 보여준다.
Future<void> saveMeetingSettlement({
  required String meetingId,
  required SettlementResult result,
  required List<Participant> participants,
  FirebaseFirestore? firestore,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  final ref = db.collection('meetings').doc(meetingId);

  Participant? payer;
  for (final p in participants) {
    if (p.isPayer) payer = p;
  }
  final amounts = {
    for (final b in result.breakdowns) b.participantId: b.total,
  };
  final names = {
    for (final b in result.breakdowns) b.participantId: b.participantName,
  };

  final update = <String, Object?>{
    'settlement': {
      'total': result.payableTotal,
      'amounts': amounts,
      'names': names,
      'payerId': payer?.id,
      'payerName': payer?.name,
      'bankName': payer?.bankAccount?.bankName,
      'accountHolder': payer?.bankAccount?.accountHolder,
      'accountNumber': payer?.bankAccount?.accountNumber,
      'roundingUnit': result.roundingUnit,
      'remainder': result.remainder,
      'remainderPayerId': result.remainderPayerId,
      'createdAt': FieldValue.serverTimestamp(),
    },
  };
  await ref.update(update);
}

/// 송금 완료 표시를 저장한다. [paidAmount]는 송금 완료를 누를 때의 정산
/// 금액이다. 나중에 정산이 바뀌면 이 값과 비교해 차액을 안내한다.
Map<String, Object?> paymentStatusUpdate(
  String memberId, {
  required bool paid,
  int? paidAmount,
}) => {
  'members.$memberId.isPaid': paid,
  'members.$memberId.paidAt':
      paid ? FieldValue.serverTimestamp() : FieldValue.delete(),
  'members.$memberId.paidAmount':
      paid && paidAmount != null ? paidAmount : FieldValue.delete(),
};

/// 송금 완료한 사람이 정산 변경 후 더 보내야 하는 금액(양수) 또는 돌려받을
/// 금액(음수). 송금 완료 전이거나 예전 데이터라 보낸 금액이 없으면 0.
int paymentDifference({
  required bool isPaid,
  required int currentAmount,
  int? paidAmount,
}) {
  if (!isPaid || paidAmount == null) return 0;
  return currentAmount - paidAmount;
}

/// 총무가 정산 완료를 눌렀을 때: 모임을 '정산 완료'로 바꾸고, 정산 중에만
/// 필요한 임시 저장값을 지운다. 참여자 폰의 모임방도 바로 '정산 완료'가 된다.
Future<void> completeMeetingSettlement(
  String meetingId, {
  FirebaseFirestore? firestore,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  await db.collection('meetings').doc(meetingId).update({
    'status': 'settled',
    'settledAt': FieldValue.serverTimestamp(),
    'draft': FieldValue.delete(),
  });
}

/// 총무가 정산을 취소했을 때: 모임을 '술자리 진행 중'으로 되돌리고, 계산해 둔
/// 정산 결과를 지운다. 영수증 항목과 참여자 입력 화면의 임시 저장값은 남긴다.
/// 다시 정산할 때 총무가 고친 칸은 그대로 두고, 나머지는 모임방의 최신
/// 기록으로 채운다(mergeRoomIntoDraft).
///
/// 송금 완료 표시는 지우지 않는다. 이미 돈을 보낸 사람이 있을 수 있어서,
/// 표시를 지우면 누가 보냈는지 알 수 없게 된다.
Future<void> cancelMeetingSettlement(
  String meetingId, {
  FirebaseFirestore? firestore,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  await db.collection('meetings').doc(meetingId).update({
    'status': 'started',
    'settlingAt': FieldValue.delete(),
    'settlement': FieldValue.delete(),
  });
}

/// 송금 완료 표시를 meetings/{meetingId}.members.{id}.isPaid에 저장하는
/// 저장소. 모임방의 송금 현황 화면과 같은 필드를 쓰므로, 한쪽에서 체크하면
/// 다른 폰에도 바로 반영된다.
class FirestorePaymentStatusStore extends ChangeNotifier
    implements PaymentStatusStore {
  FirestorePaymentStatusStore(this.meetingId, {FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance {
    _subscription = _ref.snapshots().listen((snapshot) {
      final data = snapshot.data();
      final amounts =
          (data?['settlement'] as Map<String, dynamic>?)?['amounts'] as Map?;
      _amounts
        ..clear()
        ..addAll({
          if (amounts != null)
            for (final entry in amounts.entries)
              entry.key.toString(): (entry.value as num?)?.toInt() ?? 0,
        });
      final members = data?['members'] as Map<String, dynamic>? ?? const {};
      _paid
        ..clear()
        ..addAll({
          for (final entry in members.entries)
            if ((entry.value as Map<String, dynamic>)['isPaid'] == true)
              entry.key,
        });
      notifyListeners();
    });
  }

  final String meetingId;
  final FirebaseFirestore _db;
  final Set<String> _paid = {};
  final Map<String, int> _amounts = {};
  late final StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>
  _subscription;

  DocumentReference<Map<String, dynamic>> get _ref =>
      _db.collection('meetings').doc(meetingId);

  @override
  bool isCompleted(String settlementId, String participantId) =>
      _paid.contains(participantId);

  @override
  void setCompleted(String settlementId, String participantId, bool completed) {
    // 화면은 즉시 바꾸고, 저장은 뒤에서 한다. 실패하면 다음 스냅샷이 원래
    // 값으로 되돌린다.
    completed ? _paid.add(participantId) : _paid.remove(participantId);
    notifyListeners();
    _ref.update(
      paymentStatusUpdate(
        participantId,
        paid: completed,
        paidAmount: _amounts[participantId],
      ),
    );
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
