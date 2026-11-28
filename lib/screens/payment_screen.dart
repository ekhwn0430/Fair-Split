import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fair_split/services/auth_service.dart';

class PaymentScreen extends StatefulWidget {
  final String meetingId;
  final bool isHost;

  const PaymentScreen({
    super.key,
    required this.meetingId,
    required this.isHost,
  });

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  final _db = FirebaseFirestore.instance;
  final _authService = AuthService();

  Future<void> _markAsPaid(String memberId) async {
    await _db.collection('meetings').doc(widget.meetingId).update({
      'members.$memberId.isPaid': true,
      'members.$memberId.paidAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('송금 현황'),
        backgroundColor: Colors.white,
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: _db.collection('meetings').doc(widget.meetingId).snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final data = snapshot.data!.data() as Map<String, dynamic>;
          final members = data['members'] as Map<String, dynamic>? ?? {};
          final myId = _authService.currentUser?.uid ?? '';

          final paidCount = members.values
              .where((m) => (m as Map<String, dynamic>)['isPaid'] == true)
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
                    color: const Color(0xFF1D9E75),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        '송금 현황',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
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
                  final isPaid = member['isPaid'] ?? false;
                  final isMe = memberId == myId;
                  final isGuest = member['isGuest'] ?? false;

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
                          backgroundColor: isPaid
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
                                    member['name'],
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
                                isPaid ? '송금 완료 ✓' : '송금 대기 중...',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isPaid
                                      ? const Color(0xFF1D9E75)
                                      : Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isMe && !isPaid && !widget.isHost)
                          ElevatedButton(
                            onPressed: () => _markAsPaid(memberId),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1D9E75),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              textStyle: const TextStyle(fontSize: 13),
                            ),
                            child: const Text('송금 완료'),
                          ),
                        if (isPaid)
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