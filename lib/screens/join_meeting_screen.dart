import 'package:flutter/material.dart';
import 'package:fair_split/services/meeting_settlement_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fair_split/services/auth_service.dart';
import 'meeting_room_screen.dart';
import 'package:fair_split/services/error_messages.dart';
import 'package:fair_split/widgets/profile_required.dart';

class JoinMeetingScreen extends StatefulWidget {
  const JoinMeetingScreen({super.key});

  @override
  State<JoinMeetingScreen> createState() => _JoinMeetingScreenState();
}

class _JoinMeetingScreenState extends State<JoinMeetingScreen> {
  final _codeController = TextEditingController();
  final _authService = AuthService();
  final _db = FirebaseFirestore.instance;
  bool _isLoading = false;

  Future<void> _joinMeeting() async {
    if (_codeController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('참여 코드를 입력해주세요')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final user = _authService.currentUser;
      final profile = await _authService.getUserProfile();
      if (profile == null || isProfileMissing(profile)) {
        if (mounted) {
          setState(() => _isLoading = false);
          await promptProfileSetup(context);
        }
        return;
      }
      final code = _codeController.text.trim().toUpperCase();

      final query = await _db
          .collection('meetings')
          .where('code', isEqualTo: code)
          // 보안 규칙이 코드 조회를 한 건으로만 허용한다(모임 목록 전체를
          // 내려받지 못하게).
          .limit(1)
          .get();

      if (query.docs.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('존재하지 않는 코드입니다')),
          );
        }
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final meetingDoc = query.docs.first;
      final existingMembers =
          meetingDoc.data()['members'] as Map<String, dynamic>? ?? const {};

      final alreadyMember = existingMembers.containsKey(user!.uid);

      // 정산이 시작됐거나 끝난 모임에는 새로 들어올 수 없다. 들어오면 정산에
      // 빠진 사람이 참여자 명단에 생긴다. 이미 참여한 사람은 그대로 들어간다.
      if (!alreadyMember && isMeetingClosedToJoin(meetingDoc.data()['status'])) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text(meetingClosedToJoinMessage)),
          );
          setState(() => _isLoading = false);
        }
        return;
      }

      // 이미 참여한 모임에 코드를 다시 입력한 경우, 기존 기록(도착 시각·
      // 체크 항목·송금 표시)을 지우지 않고 모임방으로만 들어간다.
      if (!alreadyMember) {
        await _db.collection('meetings').doc(meetingDoc.id).update({
          'memberIds': FieldValue.arrayUnion([user.uid]),
          'members.${user.uid}': {
            'name': profile['name'],
            'joinedAt': FieldValue.serverTimestamp(),
            // 도착 시각은 모임방의 '도착했어요!' 버튼을 누를 때 기록한다.
            // 코드로 미리 들어온 사람의 참석 시간이 길게 잡히지 않게 한다.
            'arrivedAt': null,
            'drinkAlcohol': false,
            'eatFood': true,
            // 총무가 이 참여자를 결제자로 고르면 쓸 계좌.
            if (profile['accountNumber'] is String)
              'account': profile['accountNumber'],
          }
        });
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${meetingDoc['name']} 모임에 참여했습니다!')),
        );
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => MeetingRoomScreen(
              meetingId: meetingDoc.id,
              meetingName: meetingDoc['name'],
              isHost: false,
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('참여하지 못했습니다. ${friendlyErrorMessage(e)}')),
        );
      }
    }

    if (mounted) setState(() => _isLoading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('모임 참여'),
        backgroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            const Text(
              '참여 코드',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFF444444),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _codeController,
              decoration: const InputDecoration(
                hintText: '6자리 코드 입력 (예: ABC123)',
                prefixIcon: Icon(Icons.vpn_key_outlined, size: 20),
              ),
              textCapitalization: TextCapitalization.characters,
              maxLength: 6,
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _joinMeeting,
                child: _isLoading
                    ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
                    : const Text('참여하기'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}