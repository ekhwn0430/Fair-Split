import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/error_messages.dart';

/// 모임 만들기·참여처럼 인증된 계정만 쓸 수 있는 기능 앞에서 부른다.
/// 이메일 인증을 마쳤으면 true. 아니면 인증 안내 창을 띄우고, 그 창에서
/// 인증을 확인하면 true, 닫으면 false.
Future<bool> ensureEmailVerified(BuildContext context) async {
  final auth = FirebaseAuth.instance;
  final user = auth.currentUser;
  if (user == null) return false;
  try {
    // 메일 링크를 누른 뒤 앱으로 돌아온 경우를 위해 최신 상태를 받아온다.
    await user.reload();
  } catch (_) {
    // 네트워크가 안 되면 마지막으로 알던 상태로 판단한다.
  }
  if (auth.currentUser?.emailVerified ?? false) {
    await _refreshToken();
    return true;
  }
  if (!context.mounted) return false;
  final verified = await showDialog<bool>(
    context: context,
    builder: (_) => _EmailVerificationDialog(email: user.email ?? ''),
  );
  return verified ?? false;
}

/// 서버(Firestore 보안 규칙)는 로그인 토큰에 담긴 인증 여부를 본다. 메일
/// 링크로 인증해도 토큰은 최대 1시간 동안 예전 값이라, 인증을 확인하면 토큰을
/// 새로 받아 서버도 바로 인증된 계정으로 알게 한다.
Future<void> _refreshToken() async {
  try {
    await FirebaseAuth.instance.currentUser?.getIdToken(true);
  } catch (_) {
    // 토큰을 못 받아도 다음 갱신 때 반영된다.
  }
}

/// 이메일 인증 메일을 보낸다. 실패하면 안내 문구, 성공하면 null.
Future<String?> sendVerificationEmail() async {
  final auth = FirebaseAuth.instance;
  final user = auth.currentUser;
  if (user == null) return '로그인이 필요합니다.';
  try {
    await auth.setLanguageCode('ko');
    await user.sendEmailVerification();
    return null;
  } catch (e) {
    return friendlyErrorMessage(e);
  }
}

class _EmailVerificationDialog extends StatefulWidget {
  const _EmailVerificationDialog({required this.email});

  final String email;

  @override
  State<_EmailVerificationDialog> createState() =>
      _EmailVerificationDialogState();
}

class _EmailVerificationDialogState extends State<_EmailVerificationDialog> {
  bool _busy = false;
  String? _message;

  Future<void> _resend() async {
    setState(() => _busy = true);
    final error = await sendVerificationEmail();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = error ?? '인증 메일을 다시 보냈어요. 메일함(스팸함 포함)을 확인해 주세요.';
    });
  }

  Future<void> _check() async {
    setState(() => _busy = true);
    final auth = FirebaseAuth.instance;
    try {
      await auth.currentUser?.reload();
    } catch (_) {}
    if (!mounted) return;
    if (auth.currentUser?.emailVerified ?? false) {
      await _refreshToken();
      if (!mounted) return;
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _busy = false;
      _message = '아직 인증되지 않았어요. 메일의 링크를 누른 뒤 다시 확인해 주세요.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('이메일 인증이 필요해요'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '모임을 만들거나 참여하려면 이메일 인증을 마쳐야 해요. '
            '${widget.email}로 보낸 메일의 링크를 누른 뒤 [인증 확인]을 눌러주세요.',
          ),
          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(
              _message!,
              style: const TextStyle(fontSize: 13, color: Color(0xFF1D9E75)),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : _resend,
          child: const Text('메일 다시 보내기'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('나중에'),
        ),
        FilledButton(
          onPressed: _busy ? null : _check,
          child: const Text('인증 확인'),
        ),
      ],
    );
  }
}
