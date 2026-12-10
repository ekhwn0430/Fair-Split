import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fair_split/models/settlement_models.dart';
import 'package:fair_split/services/auth_service.dart';
import 'package:fair_split/services/meeting_settlement_service.dart';
import 'package:fair_split/widgets/transfer_dialog.dart';

/// 모임의 송금 현황. 정산 결과(meetings/{id}.settlement)에 저장된 사람별
/// 금액을 보여주고, 참여자는 본인 금액의 송금 정보를 열어 계좌를 복사한 뒤
/// '송금 완료'를 체크한다. 체크는 members.{id}.isPaid로 모든 폰에 반영된다.
class PaymentScreen extends StatefulWidget {
  final String meetingId;
  final bool isHost;

  /// 이 화면을 연 사람의 멤버 id(로그인 uid 또는 게스트 id).
  final String? myId;

  const PaymentScreen({
    super.key,
    required this.meetingId,
    required this.isHost,
    this.myId,
  });

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  final _db = FirebaseFirestore.instance;
  final _authService = AuthService();

  /// [amount]는 지금 정산 금액. 송금 완료로 표시할 때 보낸 금액으로 함께
  /// 저장해 두고, 나중에 정산이 바뀌면 차액 안내에 쓴다.
  Future<void> _setPaid(String memberId, bool paid, {int? amount}) async {
    await _db
        .collection('meetings')
        .doc(widget.meetingId)
        .update(paymentStatusUpdate(memberId, paid: paid, paidAmount: amount));
  }

  String _won(int amount) => amount
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('정산 금액 · 송금 현황'),
        backgroundColor: Colors.white,
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: _db.collection('meetings').doc(widget.meetingId).snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final data = snapshot.data!.data() as Map<String, dynamic>?;
          if (data == null) {
            return const Center(
              child: Text(
                '모임 정보를 찾을 수 없어요.',
                style: TextStyle(color: Colors.grey, fontSize: 15),
              ),
            );
          }
          final allMembers = data['members'] as Map<String, dynamic>? ?? {};
          final myId = widget.myId ?? _authService.currentUser?.uid ?? '';

          final settlement = data['settlement'] as Map<String, dynamic>?;
          // 총무가 정산 완료를 누른 뒤에도 늦게 송금한 사람을 위해 '송금
          // 완료' 체크는 열어 둔다. 다만 이미 체크한 것을 되돌리는 '취소'는
          // 막는다(이미 보낸 사람이 실수로 미송금으로 바꾸지 않게).
          final settled = data['status'] == 'settled';
          if (settlement == null) {
            return const Center(
              child: Text(
                '아직 정산 전이에요.\n총무가 영수증으로 정산하면 금액이 표시돼요.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey, fontSize: 15),
              ),
            );
          }
          final amounts = Map<String, dynamic>.from(
            settlement['amounts'] as Map? ?? const {},
          );
          final payerId = settlement['payerId'] as String?;
          final payerName = (settlement['payerName'] ?? '총무').toString();
          final payerAccount = BankAccount(
            bankName: (settlement['bankName'] ?? '').toString(),
            accountHolder: (settlement['accountHolder'] ?? '').toString(),
            accountNumber: (settlement['accountNumber'] ?? '').toString(),
          );
          int amountOf(String id) => (amounts[id] as num?)?.toInt() ?? 0;

          // 송금 대상: 결제자 본인과 0원인 사람을 뺀 참여자.
          final members = {
            for (final entry in allMembers.entries)
              if (entry.key != payerId && amountOf(entry.key) > 0)
                entry.key: entry.value,
          };

          // 결제자에게 보내야 하는 돈의 합(결제자 본인 몫은 빼고).
          final transferTotal = members.keys.fold<int>(
            0,
            (total, id) => total + amountOf(id),
          );

          int differenceOf(String id) {
            final member = allMembers[id] as Map<String, dynamic>? ?? const {};
            return paymentDifference(
              isPaid: member['isPaid'] == true,
              currentAmount: amountOf(id),
              paidAmount: (member['paidAmount'] as num?)?.toInt(),
            );
          }

          // 송금 완료 후 정산이 바뀌어 차액이 남은 사람은 아직 완료로 세지 않는다.
          final paidCount = members.entries
              .where(
                (e) =>
                    (e.value as Map<String, dynamic>)['isPaid'] == true &&
                    differenceOf(e.key) == 0,
              )
              .length;
          final totalCount = members.length;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: settled
                        ? const Color(0xFF455A64)
                        : const Color(0xFF1D9E75),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text(
                        settled ? '정산 완료' : '송금 현황',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$payerName님에게 보낼 돈 · 총 ${_won(transferTotal)}원',
                        style: const TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '$paidCount / $totalCount',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 36,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        '명 송금 완료',
                        style: TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  '참여자 송금 현황',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1B1B1B),
                  ),
                ),
                const SizedBox(height: 12),
                ...members.entries.map((entry) {
                  final memberId = entry.key;
                  final member = entry.value as Map<String, dynamic>;
                  final isPaid = member['isPaid'] == true;
                  final isMe = memberId == myId;
                  final isGuest = member['isGuest'] ?? false;
                  final amount = amountOf(memberId);
                  final difference = differenceOf(memberId);
                  final paidAmount =
                      (member['paidAmount'] as num?)?.toInt() ?? amount;

                  final String statusText;
                  final Color statusColor;
                  if (!isPaid) {
                    statusText = '송금 대기 중...';
                    statusColor = Colors.grey;
                  } else if (difference > 0) {
                    statusText = '${_won(paidAmount)}원 송금 완료 · '
                        '정산이 바뀌어 ${_won(difference)}원 더 보내야 해요';
                    statusColor = const Color(0xFFE67E22);
                  } else if (difference < 0) {
                    statusText = '${_won(paidAmount)}원 송금 완료 · '
                        '정산이 바뀌어 ${_won(-difference)}원 돌려받아야 해요';
                    statusColor = const Color(0xFFE67E22);
                  } else {
                    statusText = '송금 완료 ✓';
                    statusColor = const Color(0xFF1D9E75);
                  }

                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade100),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: isPaid && difference == 0
                              ? const Color(0xFF1D9E75)
                              : Colors.grey.shade300,
                          radius: 20,
                          child: Text(
                            member['name'].toString().substring(0, 1),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    memberDisplayName(member),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 15,
                                    ),
                                  ),
                                  if (isGuest) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF3D7EFF)
                                            .withValues(alpha: 0.1),
                                        borderRadius:
                                        BorderRadius.circular(10),
                                      ),
                                      child: const Text(
                                        '게스트',
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF3D7EFF),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${_won(amount)}원',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1B1B1B),
                                ),
                              ),
                              Text(
                                statusText,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: statusColor,
                                ),
                              ),
                              if (difference != 0 && (isMe || widget.isHost))
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    if (isMe && difference > 0)
                                      TextButton(
                                        onPressed: () => TransferDialog.show(
                                          context,
                                          payerName: payerName,
                                          bankAccount: payerAccount.isComplete
                                              ? payerAccount
                                              : null,
                                          amount: difference,
                                        ),
                                        child: const Text('차액 송금 정보'),
                                      ),
                                    TextButton(
                                      onPressed: () => _setPaid(
                                        memberId,
                                        true,
                                        amount: amount,
                                      ),
                                      child: const Text('차액 정리 완료'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        if (isMe && !isPaid)
                          TextButton(
                            onPressed: () => TransferDialog.show(
                              context,
                              payerName: payerName,
                              bankAccount:
                                  payerAccount.isComplete ? payerAccount : null,
                              amount: amount,
                            ),
                            child: const Text('송금 정보'),
                          ),
                        // 본인은 언제든, 총무는 대신(게스트처럼 다시 들어올
                        // 수 없는 사람 포함) 송금 완료를 체크할 수 있다.
                        if (!isPaid && (isMe || widget.isHost))
                          ElevatedButton(
                            onPressed: () =>
                                _setPaid(memberId, true, amount: amount),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1D9E75),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              textStyle: const TextStyle(fontSize: 13),
                            ),
                            child: const Text('송금 완료'),
                          ),
                        if (isPaid && (isMe || widget.isHost) && !settled)
                          TextButton(
                            onPressed: () => _setPaid(memberId, false),
                            child: const Text('취소'),
                          )
                        else if (isPaid)
                          const Icon(
                            Icons.check_circle,
                            color: Color(0xFF1D9E75),
                          ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          );
        },
      ),
    );
  }
}