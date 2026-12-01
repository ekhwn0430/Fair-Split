import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/settlement_models.dart';
import 'payment_status_store.dart';

/// 모임방에서 정산 화면들(영수증 업로드 → … → 정산 결과)을 열 때 첫 화면에
/// 붙이는 이름. 정산 완료 후 이 화면까지 한 번에 닫고 모임방으로 돌아간다.
const settlementFlowRouteName = '/meeting-settlement';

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
/// 금액 구성이 이전 정산과 달라졌으면 이전 송금 완료 표시는 의미가 없으므로
/// 모두 초기화한다.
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

  final snapshot = await ref.get();
  final data = snapshot.data() ?? const <String, dynamic>{};
  final previous = (data['settlement'] as Map<String, dynamic>?)?['amounts'];
  final changed = !mapEquals(
    previous is Map ? Map<String, Object?>.from(previous) : null,
    Map<String, Object?>.from(amounts),
  );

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
  if (changed) {
    final members = data['members'] as Map<String, dynamic>? ?? const {};
    for (final id in members.keys) {
      update['members.$id.isPaid'] = false;
      update['members.$id.paidAt'] = FieldValue.delete();
    }
  }
  await ref.update(update);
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
/// 정산 결과와 송금 완료 표시를 지운다. 참여자 정보가 다시 바뀔 수 있으므로
/// 참여자 입력 화면의 임시 저장값도 지운다(영수증 항목 임시 저장은 남긴다).
Future<void> cancelMeetingSettlement(
  String meetingId, {
  FirebaseFirestore? firestore,
}) async {
  final db = firestore ?? FirebaseFirestore.instance;
  final ref = db.collection('meetings').doc(meetingId);
  final snapshot = await ref.get();
  final members =
      snapshot.data()?['members'] as Map<String, dynamic>? ?? const {};
  await ref.update({
    'status': 'started',
    'settlingAt': FieldValue.delete(),
    'settlement': FieldValue.delete(),
    'draft.participantInput': FieldValue.delete(),
    for (final id in members.keys) ...{
      'members.$id.isPaid': false,
      'members.$id.paidAt': FieldValue.delete(),
    },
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
      final members =
          snapshot.data()?['members'] as Map<String, dynamic>? ?? const {};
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
    _ref.update({
      'members.$participantId.isPaid': completed,
      'members.$participantId.paidAt':
          completed ? FieldValue.serverTimestamp() : FieldValue.delete(),
    });
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
