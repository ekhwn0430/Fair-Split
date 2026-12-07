import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fair_split/services/auth_service.dart';
import 'package:fair_split/services/error_messages.dart';
import 'meeting_room_screen.dart';

class MeetingHistoryScreen extends StatefulWidget {
  const MeetingHistoryScreen({super.key});

  @override
  State<MeetingHistoryScreen> createState() => _MeetingHistoryScreenState();
}

class _MeetingHistoryScreenState extends State<MeetingHistoryScreen> {
  final _db = FirebaseFirestore.instance;
  final _authService = AuthService();

  /// 휴지통을 눌러 지울 모임을 고르는 중인지.
  bool _selecting = false;
  final Set<String> _selected = {};

  void _stopSelecting() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  /// 고른 모임을 내 이력에서만 숨긴다. 모임 자체와 다른 참여자의 이력은
  /// 그대로 둔다. 숨긴 목록은 내 계정(users/{uid})에 저장해 폰을 바꿔도
  /// 유지된다.
  Future<void> _hideSelected(String uid) async {
    final count = _selected.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('모임 $count개를 삭제할까요?'),
        content: const Text('내 모임 이력에서만 사라지고, 다른 참여자의 이력에는 그대로 남아요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('삭제'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _db.collection('users').doc(uid).set({
        'hiddenMeetingIds': FieldValue.arrayUnion(_selected.toList()),
      }, SetOptions(merge: true));
      if (!mounted) return;
      _stopSelecting();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('모임 $count개를 이력에서 삭제했어요.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('삭제하지 못했습니다. ${friendlyErrorMessage(e)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = _authService.currentUser?.uid ?? '';

    return PopScope(
      // 고르는 중에 뒤로 가면 화면을 닫지 않고 고르기만 끝낸다.
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _stopSelecting();
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: Text(_selecting ? '삭제할 모임 선택' : '모임 이력'),
        backgroundColor: Colors.white,
        actions: [
          if (!_selecting)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: '모임 이력 삭제',
              onPressed: () => setState(() => _selecting = true),
            ),
        ],
      ),
      bottomNavigationBar: _selecting
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _stopSelecting,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: const Text('취소'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _selected.isEmpty
                            ? null
                            : () => _hideSelected(uid),
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: Text(
                          _selected.isEmpty ? '삭제' : '삭제 (${_selected.length})',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _db.collection('users').doc(uid).snapshots(),
        builder: (context, userSnapshot) {
          final hidden = {
            for (final id in userSnapshot.data?.data()?['hiddenMeetingIds']
                    as List<dynamic>? ??
                const [])
              id.toString(),
          };
          return StreamBuilder<QuerySnapshot>(
        // 내가 참여한 모임만 서버에서 조회한다. 전체 모임을 내려받아 폰에서
        // 거르면 다른 사람 모임 정보까지 내려오고, 모임이 늘수록 느려진다.
        // (orderBy를 같이 쓰면 복합 색인이 필요해 정렬은 폰에서 한다.)
        stream: _db
            .collection('meetings')
            .where('memberIds', arrayContains: uid)
            .snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          int createdMillis(QueryDocumentSnapshot doc) {
            final created = (doc.data() as Map<String, dynamic>)['createdAt'];
            return created is Timestamp ? created.millisecondsSinceEpoch : 0;
          }

          final meetings = snapshot.data!.docs
              .where((doc) => !hidden.contains(doc.id))
              .toList()
            ..sort((a, b) => createdMillis(b).compareTo(createdMillis(a)));

          if (meetings.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.history, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text(
                    '참여한 모임이 없어요',
                    style: TextStyle(color: Colors.grey, fontSize: 16),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(24),
            itemCount: meetings.length,
            itemBuilder: (context, index) {
              final doc = meetings[index];
              final data = doc.data() as Map<String, dynamic>;
              final members = data['members'] as Map<String, dynamic>? ?? {};
              final isHost = data['hostId'] == uid;
              final createdAt = data['createdAt'];
              final status = (data['status'] ?? 'waiting').toString();
              final settled = status == 'settled';
              final selected = _selected.contains(doc.id);

              String dateStr = '';
              if (createdAt != null) {
                final date = createdAt.toDate();
                dateStr =
                '${date.year}.${date.month.toString().padLeft(2, '0')}.${date.day.toString().padLeft(2, '0')}';
              }

              return GestureDetector(
                onTap: () {
                  if (_selecting) {
                    if (!settled) {
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(
                            content: Text(
                              '정산이 끝난 모임만 삭제할 수 있어요. 진행 중인 모임은 '
                              '총무가 모임방에서 취소할 수 있어요.',
                            ),
                          ),
                        );
                      return;
                    }
                    setState(() {
                      selected
                          ? _selected.remove(doc.id)
                          : _selected.add(doc.id);
                    });
                    return;
                  }
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MeetingRoomScreen(
                        meetingId: doc.id,
                        meetingName: data['name'],
                        isHost: isHost,
                      ),
                    ),
                  );
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.grey.shade100),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1D9E75).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.groups_rounded,
                          color: Color(0xFF1D9E75),
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data['name'] ?? '모임',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1B1B1B),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(
                                  dateStr,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '·',
                                  style: TextStyle(color: Colors.grey.shade400),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${members.length}명',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _statusLabel(status),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: settled
                                        ? Colors.grey.shade500
                                        : const Color(0xFF1D9E75),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (isHost)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1D9E75)
                                          .withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      '총무',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF1D9E75),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      if (!_selecting)
                        Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.grey.shade400,
                        )
                      else if (settled)
                        Checkbox(
                          value: selected,
                          activeColor: Colors.red,
                          onChanged: (value) => setState(() {
                            value == true
                                ? _selected.add(doc.id)
                                : _selected.remove(doc.id);
                          }),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Icon(
                            Icons.lock_outline,
                            size: 20,
                            color: Colors.grey.shade400,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
          );
        },
      ),
      ),
    );
  }

  static String _statusLabel(String status) => switch (status) {
        'started' => '진행 중',
        'settling' => '정산 중',
        'settled' => '정산 완료',
        _ => '대기 중',
      };
}