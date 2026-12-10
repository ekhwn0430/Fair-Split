import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// 모임 참여 코드 상자와 '코드 복사'·'공유' 버튼.
///
/// 모임 생성 완료 창과 모임방 오른쪽 위 '참여 코드' 버튼에서 같이 쓴다.
class MeetingCodePanel extends StatelessWidget {
  const MeetingCodePanel({super.key, required this.code});

  final String code;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 20),
          decoration: BoxDecoration(
            color: const Color(0xFFF0FAF6),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFF1D9E75).withValues(alpha: 0.3),
            ),
          ),
          child: Column(
            children: [
              Text(
                code,
                style: const TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF1D9E75),
                  letterSpacing: 10,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '6자리 참여 코드',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('코드가 복사됐어요!'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('코드 복사'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                // 휴대폰의 공유 창을 띄워 카카오톡·문자 등 원하는 앱으로 보낸다.
                // 받은 사람이 메시지를 그대로 복사해 붙여넣을 수 있도록
                // 제목 없이 코드만 보낸다.
                onPressed: () => SharePlus.instance.share(
                  ShareParams(text: code),
                ),
                icon: const Icon(Icons.share_rounded, size: 16),
                label: const Text('공유'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 모임방에서 참여 코드를 다시 보여주는 창.
Future<void> showMeetingCodeDialog(BuildContext context, String code) {
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '참여 코드',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1B1B1B),
              ),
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
              onPressed: () => Navigator.pop(context),
              child: const Text('닫기'),
            ),
          ],
        ),
      ),
    ),
  );
}
