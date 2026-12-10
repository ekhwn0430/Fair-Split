import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fair_split/services/auth_service.dart';
import 'meeting_room_screen.dart';
import 'dart:math';
import 'package:fair_split/services/error_messages.dart';
import 'package:fair_split/widgets/profile_required.dart';
import 'package:fair_split/widgets/meeting_code_panel.dart';

class CreateMeetingScreen extends StatefulWidget {
  const CreateMeetingScreen({super.key});

  @override
  State<CreateMeetingScreen> createState() => _CreateMeetingScreenState();
}

class _CreateMeetingScreenState extends State<CreateMeetingScreen> {
  final _meetingNameController = TextEditingController();
  final _authService = AuthService();
  final _db = FirebaseFirestore.instance;
  bool _isLoading = false;
  String? _createdMeetingId;

  @override
  void dispose() {
    _meetingNameController.dispose();
    super.dispose();
  }

  String _generateCode() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random();
    return List.generate(6, (index) => chars[random.nextInt(chars.length)]).join();
  }

  Future<void> _createMeeting() async {
    if (_meetingNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('모임 이름을 입력해주세요')),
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
      final code = _generateCode();

      final docRef = await _db.collection('meetings').add({
        'name': _meetingNameController.text.trim(),
        'code': code,
        'hostId': user!.uid,
        'hostName': profile['name'],
        'createdAt': FieldValue.serverTimestamp(),
        'startedAt': null,
        'status': 'waiting',
        // 모임 이력에서 "내 모임"만 서버에서 조회하기 위한 참여자 id 목록.
        'memberIds': [user.uid],
        'members': {
          user.uid: {
            'name': profile['name'],
            'joinedAt': FieldValue.serverTimestamp(),
            'arrivedAt': FieldValue.serverTimestamp(),
            // 총무는 모임방에 체크 칸이 없으므로 대부분의 경우에 맞는 값으로
            // 시작한다. 참여자 입력 화면(STEP 2)에서 바꿀 수 있다.
            'drinkAlcohol': true,
            'eatFood': true,
            // 총무를 결제자로 정산할 때 쓸 계좌(회원가입 때 등록한 값).
            if (profile['accountNumber'] is String)
              'account': profile['accountNumber'],
          }
        },
      });

      _createdMeetingId = docRef.id;

      if (mounted) {
        _showCodeDialog(code, _meetingNameController.text.trim());
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('모임을 만들지 못했습니다. ${friendlyErrorMessage(e)}')),
        );
      }
    }

    if (mounted) setState(() => _isLoading = false);
  }

  void _showCodeDialog(String code, String meetingName) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFF1D9E75).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(32),
                ),
                child: const Icon(
                  Icons.check_circle_outline_rounded,
                  color: Color(0xFF1D9E75),
                  size: 36,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '$meetingName 생성 완료!',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1B1B1B),
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                '아래 코드를 참여자들에게 공유하세요',
                style: TextStyle(fontSize: 13, color: Colors.grey),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              MeetingCodePanel(code: code),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MeetingRoomScreen(
                        meetingId: _createdMeetingId!,
                        meetingName: meetingName,
                        isHost: true,
                      ),
                    ),
                  );
                },
                child: const Text(
                  '모임 방으로 입장',
                  style: TextStyle(
                    color: Color(0xFF1D9E75),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FA),
      appBar: AppBar(
        title: const Text('모임 생성'),
        backgroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 8),
            const Text(
              '모임 이름',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Color(0xFF444444),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _meetingNameController,
              decoration: const InputDecoration(
                hintText: '예) 10월 회식, 친구들 모임',
                prefixIcon: Icon(Icons.group_outlined, size: 20),
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isLoading ? null : _createMeeting,
                child: _isLoading
                    ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
                    : const Text('모임 생성하기'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
