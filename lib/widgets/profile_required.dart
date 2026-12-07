import 'package:flutter/material.dart';
import 'package:fair_split/screens/my_page_screen.dart';

/// 프로필이 없을 때 보여줄 안내 문구.
const profileRequiredMessage = '마이페이지에서 이름과 계좌를 먼저 저장해 주세요';

/// users/{uid} 문서가 없거나 이름이 비어 있으면 프로필이 없는 것으로 본다.
/// (예: Firestore 규칙이 막혀 있던 기간에 가입해 Auth 계정만 만들어진 경우)
bool isProfileMissing(Map<String, dynamic>? profile) =>
    (profile?['name'] ?? '').toString().trim().isEmpty;

/// 프로필이 없다는 안내를 띄우고 마이페이지로 보낸다.
/// 마이페이지에서 돌아오면 끝난다.
Future<void> promptProfileSetup(BuildContext context) async {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text(profileRequiredMessage)),
  );
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const MyPageScreen()),
  );
}
